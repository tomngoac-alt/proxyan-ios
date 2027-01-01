import Combine
import Foundation
import NetworkExtension
#if canImport(WidgetKit)
import WidgetKit
#endif

/// High-frequency telemetry isolated from VPNManager so SwiftUI only re-renders
/// lightweight stats/hero views (2s tick) instead of the entire screen tree on iPhone 7 Plus.
final class TelemetryModel: ObservableObject {
    @Published var speedUp: UInt64 = 0
    @Published var speedDown: UInt64 = 0
    @Published var sessionUp: UInt64 = 0
    @Published var sessionDown: UInt64 = 0
    @Published var lifetimeUp: UInt64 = SharedStore.lifetimeUp
    @Published var lifetimeDown: UInt64 = SharedStore.lifetimeDown
    @Published var connectedSeconds: Int = 0
    @Published var appRamMB: Double = SharedStore.currentRamMB()
    @Published var tunnelRamMB: Double = 0
    @Published var statsSupported: Bool = true
    @Published var activePingMs: Int?
}

final class VPNManager: ObservableObject {
    @Published var status: NEVPNStatus = .disconnected
    /// Snapshot of the exact config running inside the active tunnel (detects unapplied rule edits)
    @Published var activeTunnelConfig: ProxyConfigModel?

    let telemetry = TelemetryModel()

    @Published var isPinging: Bool = false
    @Published var profilePings: [UUID: Int] = [:] // -1 = timeout/fail, >0 = ms
    @Published var isPingingAll: Bool = false

    @Published var publicIp: PublicIpInfo?
    @Published var isCheckingIp: Bool = false
    @Published var ipCheckError: String?
    @Published var autoCheckIpOnConnect: Bool = true

    // User-triggered Mini Speedtest & Service Unlock state
    @Published var isRunningSpeedtest: Bool = false
    @Published var speedtestMbps: Double?
    @Published var speedtestBytesPerSec: UInt64 = 0
    @Published var speedtestProgress: Double = 0
    @Published var speedtestError: String?

    @Published var isCheckingServices: Bool = false
    @Published var serviceResults: [ServiceCheckItem] = []

    @Published var isCheckingDnsUdp: Bool = false
    @Published var dnsUdpSummary: DnsUdpCheckSummary?

    @Published var isScanningBugHosts: Bool = false
    @Published var bugHostResults: [ScanCandidateItem] = []
    @Published var isScanningCleanIps: Bool = false
    @Published var cleanIpResults: [ScanCandidateItem] = []

    @Published var errorMessage: String?
    @Published var infoBanner: String?
    @Published var lastDisconnectReason: String = "Không có"
    @Published var logText: String = SharedStore.readLogs(maxLines: 16)

    var onExternalConfigUpdated: ((ProxyConfigModel) -> Void)?

    private var isForeground: Bool = true
    private var tickCounter: Int = 0
    private var isPollingStats: Bool = false

    private var manager: NETunnelProviderManager?
    private var statusObserver: NSObjectProtocol?
    private var statsTimer: Timer?
    private var prevUp: UInt64 = 0
    private var prevDown: UInt64 = 0
    private var prevSampleDate: Date = Date()
    private var localConnectStart: Date?

    private var pendingReconnectConfig: ProxyConfigModel?
    private var reconnectFallbackWork: DispatchWorkItem?
    private var ipRetryWork: DispatchWorkItem?
    private let speedTester = DownloadSpeedTester()

    init() {
        loadManager()
        statusObserver = NotificationCenter.default.addObserver(
            forName: .NEVPNStatusDidChange,
            object: nil,
            queue: .main
        ) { [weak self] notif in
            guard let self = self,
                  let conn = notif.object as? NEVPNConnection else { return }
            let oldStatus = self.status
            let newStatus = conn.status
            self.status = newStatus
            self.refreshLogs()
            self.refreshLifetime()

            if newStatus == .connected {
                self.errorMessage = nil
                if self.activeTunnelConfig == nil {
                    self.activeTunnelConfig = SharedStore.loadConfig()
                }
                if self.localConnectStart == nil {
                    self.localConnectStart = Date()
                }
                SharedStore.syncWidgetState(isConnected: true, config: self.activeTunnelConfig)
                Self.reloadWidgets()
                self.startStatsPolling()
                if oldStatus != .connected && self.autoCheckIpOnConnect {
                    self.ipRetryWork?.cancel()
                    let work = DispatchWorkItem { [weak self] in
                        self?.checkPublicIp(autoRetriesLeft: 2)
                    }
                    self.ipRetryWork = work
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
                }
            } else if newStatus == .disconnected || newStatus == .invalid {
                self.localConnectStart = nil
                self.activeTunnelConfig = nil
                self.telemetry.connectedSeconds = 0
                self.telemetry.speedUp = 0
                self.telemetry.speedDown = 0
                self.telemetry.sessionUp = 0
                self.telemetry.sessionDown = 0
                self.telemetry.tunnelRamMB = 0
                self.telemetry.statsSupported = true
                self.prevUp = 0
                self.prevDown = 0
                self.stopStatsPolling()
                SharedStore.syncWidgetState(isConnected: false)
                Self.reloadWidgets()

                if oldStatus == .connecting || oldStatus == .connected || oldStatus == .reasserting {
                    self.inspectLastDisconnectError(conn)
                }

                if newStatus == .disconnected, let pending = self.pendingReconnectConfig {
                    self.pendingReconnectConfig = nil
                    self.reconnectFallbackWork?.cancel()
                    self.reconnectFallbackWork = nil
                    self.connect(config: pending)
                }
            } else if newStatus == .connecting {
                self.errorMessage = nil
            }
        }
    }

    deinit {
        if let obs = statusObserver {
            NotificationCenter.default.removeObserver(obs)
        }
        reconnectFallbackWork?.cancel()
        ipRetryWork?.cancel()
        speedTester.cancel()
        stopStatsPolling()
    }

    private func inspectLastDisconnectError(_ conn: NEVPNConnection) {
        if #available(iOS 16.0, *) {
            conn.fetchLastDisconnectError { [weak self] err in
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    if let err = err {
                        let desc = err.localizedDescription
                        self.lastDisconnectReason = desc
                        if !desc.isEmpty {
                            self.errorMessage = "Tunnel ngắt kết nối: \(desc)"
                            SharedStore.appendLog("LỖI Tunnel: \(desc)")
                            self.refreshLogs()
                        }
                    }
                }
            }
        }
    }

    func loadManager() {
        NETunnelProviderManager.loadAllFromPreferences { [weak self] managers, error in
            DispatchQueue.main.async {
                guard let self = self else { return }
                if let error = error {
                    self.errorMessage = error.localizedDescription
                    return
                }
                let existing = managers?.first(where: {
                    ($0.protocolConfiguration as? NETunnelProviderProtocol)?.providerBundleIdentifier == SharedStore.tunnelBundleId
                })
                self.manager = existing
                self.status = existing?.connection.status ?? .disconnected
                if self.status == .connected {
                    if self.activeTunnelConfig == nil {
                        self.activeTunnelConfig = SharedStore.loadConfig()
                    }
                    if self.localConnectStart == nil {
                        self.localConnectStart = Date()
                    }
                    self.startStatsPolling()
                }
            }
        }
    }

    func toggle(config: ProxyConfigModel) {
        errorMessage = nil
        infoBanner = nil
        if status == .connected || status == .connecting || status == .reasserting {
            disconnect()
        } else {
            connect(config: config)
        }
    }

    func switchAndReconnect(config: ProxyConfigModel) {
        SharedStore.saveConfig(config)
        if status == .connected || status == .connecting || status == .reasserting {
            pendingReconnectConfig = config
            reconnectFallbackWork?.cancel()
            let work = DispatchWorkItem { [weak self] in
                guard let self = self, let pending = self.pendingReconnectConfig else { return }
                self.pendingReconnectConfig = nil
                self.connect(config: pending)
            }
            reconnectFallbackWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: work)
            disconnect(keepPendingReconnect: true)
        }
    }

    func connect(config: ProxyConfigModel) {
        SharedStore.saveConfig(config)
        let targetManager = manager ?? NETunnelProviderManager()
        let proto = NETunnelProviderProtocol()
        proto.providerBundleIdentifier = SharedStore.tunnelBundleId
        proto.serverAddress = "\(config.host):\(config.port)"
        proto.disconnectOnSleep = false
        if let jsonData = try? JSONEncoder().encode(config),
           let jsonStr = String(data: jsonData, encoding: .utf8) {
            proto.providerConfiguration = ["config_json": jsonStr]
        }

        targetManager.protocolConfiguration = proto
        targetManager.localizedDescription = "Proxyan"
        targetManager.isEnabled = true

        switch config.smartAutoVpnMode {
        case .cellularOnly:
            let wifiOff = NEOnDemandRuleDisconnect()
            wifiOff.interfaceTypeMatch = .wiFi
            let cellOn = NEOnDemandRuleConnect()
            cellOn.interfaceTypeMatch = .cellular
            targetManager.onDemandRules = [wifiOff, cellOn]
            targetManager.isOnDemandEnabled = true
        case .exceptTrustedWifi:
            let ssids = config.trustedWifiSsids
                .components(separatedBy: CharacterSet(charactersIn: ",;\n"))
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            let anyOn = NEOnDemandRuleConnect()
            anyOn.interfaceTypeMatch = .any
            if !ssids.isEmpty {
                let trustedOff = NEOnDemandRuleDisconnect()
                trustedOff.interfaceTypeMatch = .wiFi
                trustedOff.ssidMatch = ssids
                targetManager.onDemandRules = [trustedOff, anyOn]
            } else {
                targetManager.onDemandRules = [anyOn]
            }
            targetManager.isOnDemandEnabled = true
        case .off:
            if config.onDemandKeepAlive {
                let rule = NEOnDemandRuleConnect()
                rule.interfaceTypeMatch = .any
                targetManager.onDemandRules = [rule]
                targetManager.isOnDemandEnabled = true
            } else {
                targetManager.onDemandRules = []
                targetManager.isOnDemandEnabled = false
            }
        }

        targetManager.saveToPreferences { [weak self] saveErr in
            DispatchQueue.main.async {
                guard let self = self else { return }
                if let saveErr = saveErr {
                    self.errorMessage = "Lưu cấu hình VPN thất bại: \(saveErr.localizedDescription)"
                    SharedStore.appendLog("LỖI lưu VPN: \(saveErr.localizedDescription)")
                    self.refreshLogs()
                    return
                }
                targetManager.loadFromPreferences { loadErr in
                    DispatchQueue.main.async {
                        if let loadErr = loadErr {
                            self.errorMessage = loadErr.localizedDescription
                            return
                        }
                        self.manager = targetManager
                        do {
                            self.prevUp = 0
                            self.prevDown = 0
                            self.telemetry.sessionUp = 0
                            self.telemetry.sessionDown = 0
                            self.telemetry.speedUp = 0
                            self.telemetry.speedDown = 0
                            self.telemetry.connectedSeconds = 0
                            self.localConnectStart = Date()
                            self.prevSampleDate = Date()
                            self.activeTunnelConfig = config
                            try targetManager.connection.startVPNTunnel()
                            SharedStore.appendLog("Đang khởi chạy Tunnel [\(config.protocolType.badge)] → \(config.host):\(config.port)...")
                            self.refreshLogs()
                        } catch {
                            self.activeTunnelConfig = nil
                            self.errorMessage = "Không thể bật VPN: \(error.localizedDescription)"
                            SharedStore.appendLog("LỖI bật VPN: \(error.localizedDescription)")
                            self.refreshLogs()
                        }
                    }
                }
            }
        }
    }

    func disconnect(keepPendingReconnect: Bool = false) {
        if !keepPendingReconnect {
            pendingReconnectConfig = nil
            reconnectFallbackWork?.cancel()
            reconnectFallbackWork = nil
        }
        ipRetryWork?.cancel()
        ipRetryWork = nil
        errorMessage = nil
        infoBanner = nil

        guard let mgr = manager else { return }
        if mgr.isOnDemandEnabled {
            mgr.isOnDemandEnabled = false
            mgr.saveToPreferences { _ in
                mgr.connection.stopVPNTunnel()
            }
        } else {
            mgr.connection.stopVPNTunnel()
        }
        stopStatsPolling()
    }

    func resetConnections() {
        guard let session = manager?.connection as? NETunnelProviderSession,
              status == .connected,
              let msg = "reset_connections".data(using: .utf8) else {
            infoBanner = "Chưa kết nối VPN để reset kết nối"
            return
        }
        try? session.sendProviderMessage(msg) { [weak self] _ in
            DispatchQueue.main.async {
                self?.infoBanner = "✓ Đã xóa toàn bộ kết nối & cache DNS"
                self?.refreshLogs()
            }
        }
    }

    // MARK: - Mini Speedtest & Service Unlock Checks

    func toggleSpeedtest() {
        if isRunningSpeedtest {
            speedTester.cancel()
            isRunningSpeedtest = false
            return
        }
        isRunningSpeedtest = true
        speedtestError = nil
        speedtestMbps = 0
        speedtestBytesPerSec = 0
        speedtestProgress = 0.05

        speedTester.start(
            onProgress: { [weak self] mbps, bps, prog in
                guard let self = self, self.isRunningSpeedtest else { return }
                self.speedtestMbps = mbps
                self.speedtestBytesPerSec = bps
                self.speedtestProgress = prog
            },
            onCompletion: { [weak self] result in
                guard let self = self else { return }
                self.isRunningSpeedtest = false
                switch result {
                case .success(let res):
                    self.speedtestMbps = res.mbps
                    self.speedtestBytesPerSec = res.bytesPerSec
                    self.speedtestProgress = 1.0
                case .failure(let err):
                    self.speedtestError = err.localizedDescription
                }
            }
        )
    }

    func runServiceUnlockCheck() {
        guard !isCheckingServices else { return }
        isCheckingServices = true
        NetworkChecker.checkPopularServices { [weak self] items in
            guard let self = self else { return }
            self.isCheckingServices = false
            self.serviceResults = items
        }
    }

    func runDnsAndUdpCheck(routingMode: RoutingMode) {
        guard !isCheckingDnsUdp else { return }
        isCheckingDnsUdp = true
        let connectedNow = (status == .connected)
        NetworkChecker.checkDnsLeakAndUdp(isVpnConnected: connectedNow, routingMode: routingMode) { [weak self] summary in
            guard let self = self else { return }
            self.isCheckingDnsUdp = false
            self.dnsUdpSummary = summary
        }
    }

    func runBugHostScan() {
        guard !isScanningBugHosts else { return }
        isScanningBugHosts = true
        bugHostResults = []
        NetworkChecker.scanBugHosts { [weak self] items in
            guard let self = self else { return }
            self.isScanningBugHosts = false
            self.bugHostResults = items
            if items.isEmpty {
                self.errorMessage = "Không tìm thấy Bug Host nào phản hồi TLS :443 trên mạng hiện tại."
            } else {
                self.infoBanner = "🔍 Quét xong: \(items.count) Bug Host thông TLS :443 (nhanh nhất: \(items[0].target) • \(items[0].latencyMs) ms)"
            }
        }
    }

    func runCleanIpScan() {
        guard !isScanningCleanIps else { return }
        isScanningCleanIps = true
        cleanIpResults = []
        NetworkChecker.scanCloudflareCleanIps { [weak self] items in
            guard let self = self else { return }
            self.isScanningCleanIps = false
            self.cleanIpResults = items
            if items.isEmpty {
                self.errorMessage = "Không quét được IP Cloudflare nào mở cổng 443."
            } else {
                self.infoBanner = "⚡ Quét xong: \(items.count) IP sạch Cloudflare (nhanh nhất: \(items[0].target) [\(items[0].tag)] • \(items[0].latencyMs) ms)"
            }
        }
    }

    // MARK: - Ping & Auto-Select Best Node (Applies active Spoof SNI & TLS Fragment + Real HTTP 204 Ping for SOCKS5/HTTP!)

    private static func reloadWidgets() {
        #if canImport(WidgetKit)
        if #available(iOS 14.0, *) {
            WidgetCenter.shared.reloadAllTimelines()
        }
        #endif
    }

    func runPing(host: String, port: Int) {
        guard !isPinging else { return }
        isPinging = true
        telemetry.activePingMs = nil
        let curCfg = SharedStore.loadConfig()
        if !curCfg.protocolType.usesXrayCore && curCfg.host == host && curCfg.port == port {
            NetworkChecker.measureRealProxyPing(config: curCfg) { [weak self] ms in
                guard let self = self else { return }
                self.isPinging = false
                self.telemetry.activePingMs = ms
                if ms == nil {
                    self.errorMessage = "Proxy \(host):\(port) không ra được Internet (HTTP 204 lỗi/timeout)"
                } else {
                    self.errorMessage = nil
                }
            }
            return
        }
        NetworkChecker.measureTcpPing(host: host, port: port) { [weak self] ms in
            guard let self = self else { return }
            self.isPinging = false
            self.telemetry.activePingMs = ms
            if ms == nil {
                self.errorMessage = "Không phản hồi TCP tại \(host):\(port)"
            } else {
                self.errorMessage = nil
            }
        }
    }

    func pingProfile(_ profile: SavedProxyProfile) {
        guard !isPinging else { return }
        isPinging = true
        telemetry.activePingMs = nil
        let isXray = profile.config.protocolType.usesXrayCore && !profile.config.rawUri.isEmpty
        let globalCfg = SharedStore.loadConfig()

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            if isXray {
                let ms = XrayBridge.pingRealDelay(
                    shareLink: profile.config.rawUri,
                    nodeSpoofSni: profile.config.nodeSpoofSni,
                    timeoutSec: 4,
                    globalConfig: globalCfg
                )
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    self.isPinging = false
                    self.telemetry.activePingMs = ms
                    self.profilePings[profile.id] = ms ?? -1
                    if ms == nil {
                        self.errorMessage = "Không kết nối được \(profile.name) (HTTP 204 timeout/sai cấu hình)."
                    } else {
                        self.errorMessage = nil
                    }
                }
            } else {
                NetworkChecker.measureRealProxyPing(config: profile.config, timeoutMs: 3500) { [weak self] ms in
                    guard let self = self else { return }
                    self.isPinging = false
                    self.telemetry.activePingMs = ms
                    self.profilePings[profile.id] = ms ?? -1
                    if ms == nil {
                        self.errorMessage = "Proxy \(profile.config.host):\(profile.config.port) không thông ra Internet (kiểm tra Proxyan Hotspot/mật khẩu)."
                    } else {
                        self.errorMessage = nil
                    }
                }
            }
        }
    }

    func pingAll(profiles: [SavedProxyProfile], completion: (() -> Void)? = nil) {
        guard !isPingingAll, !profiles.isEmpty else {
            completion?()
            return
        }
        isPingingAll = true
        for p in profiles {
            profilePings.removeValue(forKey: p.id)
        }

        let globalCfg = SharedStore.loadConfig()
        let xrayItems = profiles.filter { $0.config.protocolType.usesXrayCore && !$0.config.rawUri.isEmpty }
        let directProxyItems = profiles.filter { !($0.config.protocolType.usesXrayCore && !$0.config.rawUri.isEmpty) }

        let group = DispatchGroup()

        if !directProxyItems.isEmpty {
            group.enter()
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                let sem = DispatchSemaphore(value: 6)
                let proxyGroup = DispatchGroup()
                for item in directProxyItems {
                    proxyGroup.enter()
                    sem.wait()
                    NetworkChecker.measureRealProxyPing(config: item.config, timeoutMs: 3000) { ms in
                        self?.profilePings[item.id] = ms ?? -1
                        sem.signal()
                        proxyGroup.leave()
                    }
                }
                proxyGroup.notify(queue: .global(qos: .userInitiated)) {
                    group.leave()
                }
            }
        }

        if !xrayItems.isEmpty {
            group.enter()
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                var offset = 0
                let batchSize = XrayBridge.maxPingBatchConfigs
                while offset < xrayItems.count {
                    let end = min(offset + batchSize, xrayItems.count)
                    let slice = Array(xrayItems[offset..<end])
                    let links = slice.map { $0.config.rawUri }
                    let nodeSnis = slice.map { $0.config.nodeSpoofSni }
                    let results = XrayBridge.pingBatch(
                        shareLinks: links,
                        nodeSpoofSnis: nodeSnis,
                        timeoutSec: 4,
                        globalConfig: globalCfg
                    )
                    DispatchQueue.main.async {
                        guard let self = self else { return }
                        for (i, item) in slice.enumerated() {
                            let ms = i < results.count ? results[i] : nil
                            self.profilePings[item.id] = ms ?? -1
                        }
                    }
                    offset = end
                }
                group.leave()
            }
        }

        group.notify(queue: .main) { [weak self] in
            guard let self = self else { return }
            self.isPingingAll = false
            let okCount = profiles.filter { (self.profilePings[$0.id] ?? -1) > 0 }.count
            self.infoBanner = "⚡ Real Ping HTTP 204 xong: \(okCount)/\(profiles.count) máy chủ thông mạng"
            completion?()
        }
    }

    func autoSelectBestNode(
        from profiles: [SavedProxyProfile],
        onSelected: @escaping (SavedProxyProfile, Int) -> Void
    ) {
        guard !profiles.isEmpty else { return }

        func pickFastest() -> (SavedProxyProfile, Int)? {
            var best: (SavedProxyProfile, Int)? = nil
            for item in profiles {
                if let ms = profilePings[item.id], ms > 0 {
                    if best == nil || ms < best!.1 {
                        best = (item, ms)
                    }
                }
            }
            return best
        }

        if !isPingingAll, let (best, ms) = pickFastest() {
            errorMessage = nil
            onSelected(best, ms)
            return
        }

        guard !isPingingAll else { return }
        errorMessage = nil
        infoBanner = "⚡ Đang đo ping để tự chọn máy chủ nhanh nhất..."
        pingAll(profiles: profiles) { [weak self] in
            guard let self = self else { return }
            if let (best, ms) = pickFastest() {
                onSelected(best, ms)
            } else {
                self.errorMessage = "Không tìm thấy máy chủ nào phản hồi khi đo Ping."
            }
        }
    }

    func checkPublicIp(autoRetriesLeft: Int = 0) {
        guard !isCheckingIp else { return }
        isCheckingIp = true
        ipCheckError = nil
        NetworkChecker.fetchPublicIp { [weak self] result in
            guard let self = self else { return }
            self.isCheckingIp = false
            switch result {
            case .success(let info):
                self.publicIp = info
                self.ipCheckError = nil
                SharedStore.syncWidgetState(
                    isConnected: self.status == .connected,
                    publicIp: info.ip,
                    country: info.country
                )
                Self.reloadWidgets()
            case .failure:
                if autoRetriesLeft > 0 && self.status == .connected {
                    let work = DispatchWorkItem { [weak self] in
                        self?.checkPublicIp(autoRetriesLeft: autoRetriesLeft - 1)
                    }
                    self.ipRetryWork = work
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2.0, execute: work)
                } else {
                    self.ipCheckError = "Không tra được IP: lỗi mạng hoặc proxy chưa thông"
                }
            }
        }
    }

    func resetLifetime() {
        SharedStore.resetLifetimeTraffic()
        SharedStore.appendLog("Đã đặt lại tổng dung lượng về 0")
        refreshLifetime()
        refreshLogs()
    }

    func refreshLogs() {
        logText = SharedStore.readLogs(maxLines: 16)
    }

    func clearLogs() {
        SharedStore.clearLogs()
        refreshLogs()
    }

    func refreshLifetime() {
        telemetry.lifetimeUp = SharedStore.lifetimeUp
        telemetry.lifetimeDown = SharedStore.lifetimeDown
    }

    func setForeground(_ active: Bool) {
        isForeground = active
        if active {
            telemetry.appRamMB = SharedStore.currentRamMB()
            refreshLogs()
            if status == .connected {
                startStatsPolling()
            }
        } else {
            stopStatsPolling()
        }
    }

    private func startStatsPolling() {
        stopStatsPolling()
        guard isForeground else { return }
        prevSampleDate = Date()
        tickCounter = 0
        isPollingStats = false
        statsTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            self?.tickSecond()
        }
    }

    private func stopStatsPolling() {
        statsTimer?.invalidate()
        statsTimer = nil
        isPollingStats = false
    }

    private func tickSecond() {
        guard isForeground else { return }
        tickCounter += 1
        if let start = localConnectStart, status == .connected {
            let secs = max(0, Int(Date().timeIntervalSince(start)))
            if telemetry.connectedSeconds != secs {
                telemetry.connectedSeconds = secs
            }
        }
        if tickCounter % 3 == 0 {
            telemetry.appRamMB = SharedStore.currentRamMB()
        }
        if tickCounter % 6 == 0 {
            refreshLifetime()
        }
        pollExtensionStats()
    }

    private func pollExtensionStats() {
        guard !isPollingStats,
              let session = manager?.connection as? NETunnelProviderSession,
              status == .connected,
              let msg = "stats".data(using: .utf8) else {
            return
        }
        isPollingStats = true
        try? session.sendProviderMessage(msg) { [weak self] responseData in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.isPollingStats = false
                guard let data = responseData,
                      let payload = try? JSONDecoder().decode(TunnelStatsPayload.self, from: data) else {
                    return
                }
                let now = Date()
                let elapsed = max(0.2, now.timeIntervalSince(self.prevSampleDate))
                let dUp = payload.bytesUp >= self.prevUp ? (payload.bytesUp - self.prevUp) : 0
                let dDown = payload.bytesDown >= self.prevDown ? (payload.bytesDown - self.prevDown) : 0

                self.telemetry.speedUp = UInt64(Double(dUp) / elapsed)
                self.telemetry.speedDown = UInt64(Double(dDown) / elapsed)
                self.telemetry.sessionUp = payload.bytesUp
                self.telemetry.sessionDown = payload.bytesDown
                self.telemetry.statsSupported = payload.statsSupported
                if payload.tunnelRamMB > 0 {
                    self.telemetry.tunnelRamMB = payload.tunnelRamMB
                }
                self.prevUp = payload.bytesUp
                self.prevDown = payload.bytesDown
                self.prevSampleDate = now
                if payload.connectedAtEpoch > 0 {
                    let secs = max(0, Int(now.timeIntervalSince1970 - payload.connectedAtEpoch))
                    if self.telemetry.connectedSeconds != secs {
                        self.telemetry.connectedSeconds = secs
                    }
                }
                if let banner = payload.failoverBanner, !banner.isEmpty {
                    self.infoBanner = banner
                    self.refreshLogs()
                    let latestCfg = SharedStore.loadConfig()
                    self.activeTunnelConfig = latestCfg
                    self.onExternalConfigUpdated?(latestCfg)
                    if self.autoCheckIpOnConnect {
                        self.checkPublicIp(autoRetriesLeft: 1)
                    }
                } else if let h = payload.activeHost, let p = payload.activePort,
                          let cur = self.activeTunnelConfig,
                          (cur.host != h || cur.port != p) {
                    let latestCfg = SharedStore.loadConfig()
                    self.activeTunnelConfig = latestCfg
                    self.onExternalConfigUpdated?(latestCfg)
                }
            }
        }
    }
}

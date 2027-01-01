import Combine
import Foundation
import NetworkExtension

final class VPNManager: ObservableObject {
    @Published var status: NEVPNStatus = .disconnected
    @Published var speedUp: UInt64 = 0
    @Published var speedDown: UInt64 = 0
    @Published var sessionUp: UInt64 = 0
    @Published var sessionDown: UInt64 = 0
    @Published var lifetimeUp: UInt64 = SharedStore.lifetimeUp
    @Published var lifetimeDown: UInt64 = SharedStore.lifetimeDown
    @Published var connectedSeconds: Int = 0

    @Published var pingMs: Int?
    @Published var isPinging: Bool = false
    @Published var profilePings: [UUID: Int] = [:] // -1 = timeout/fail, >0 = ms
    @Published var isPingingAll: Bool = false

    @Published var publicIp: PublicIpInfo?
    @Published var isCheckingIp: Bool = false
    @Published var ipCheckError: String?
    @Published var autoCheckIpOnConnect: Bool = true

    @Published var errorMessage: String?
    @Published var infoBanner: String?
    @Published var lastDisconnectReason: String = "Không có"
    @Published var logText: String = SharedStore.readLogs()
    @Published var appRamMB: Double = SharedStore.currentRamMB()

    private var isForeground: Bool = true
    private var tickCounter: Int = 0

    private var manager: NETunnelProviderManager?
    private var statusObserver: NSObjectProtocol?
    private var statsTimer: Timer?
    private var prevUp: UInt64 = 0
    private var prevDown: UInt64 = 0
    private var prevSampleDate: Date = Date()
    private var localConnectStart: Date?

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
            self.status = conn.status
            self.refreshLogs()
            self.refreshLifetime()

            if conn.status == .connected {
                self.errorMessage = nil
                if self.localConnectStart == nil {
                    self.localConnectStart = Date()
                }
                self.startStatsPolling()
                if oldStatus != .connected && self.autoCheckIpOnConnect {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
                        self?.checkPublicIp()
                    }
                }
            } else if conn.status == .disconnected || conn.status == .invalid {
                self.localConnectStart = nil
                self.connectedSeconds = 0
                self.stopStatsPolling()

                if oldStatus == .connecting || oldStatus == .connected || oldStatus == .reasserting {
                    self.inspectLastDisconnectError(conn)
                }
            }
        }
    }

    deinit {
        if let obs = statusObserver {
            NotificationCenter.default.removeObserver(obs)
        }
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
        if status == .connected || status == .connecting {
            disconnect()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                self?.connect(config: config)
            }
        } else {
            SharedStore.saveConfig(config)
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

        if config.onDemandKeepAlive {
            let rule = NEOnDemandRuleConnect()
            rule.interfaceTypeMatch = .any
            targetManager.onDemandRules = [rule]
            targetManager.isOnDemandEnabled = true
        } else {
            targetManager.onDemandRules = []
            targetManager.isOnDemandEnabled = false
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
                            self.sessionUp = 0
                            self.sessionDown = 0
                            self.connectedSeconds = 0
                            self.localConnectStart = Date()
                            self.prevSampleDate = Date()
                            try targetManager.connection.startVPNTunnel()
                            SharedStore.appendLog("Đang khởi chạy Tunnel → \(config.host):\(config.port)...")
                            self.refreshLogs()
                        } catch {
                            self.errorMessage = "Không thể bật VPN: \(error.localizedDescription)"
                            SharedStore.appendLog("LỖI bật VPN: \(error.localizedDescription)")
                            self.refreshLogs()
                        }
                    }
                }
            }
        }
    }

    func disconnect() {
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

    func runPing(host: String, port: Int) {
        guard !isPinging else { return }
        isPinging = true
        pingMs = nil
        NetworkChecker.measureTcpPing(host: host, port: port) { [weak self] ms in
            guard let self = self else { return }
            self.isPinging = false
            self.pingMs = ms
            if ms == nil {
                self.errorMessage = "Không phản hồi TCP tại \(host):\(port) — kiểm tra Proxyan trên Android đã bật chưa."
            } else {
                self.errorMessage = nil
            }
        }
    }

    func pingAll(profiles: [SavedProxyProfile]) {
        guard !isPingingAll, !profiles.isEmpty else { return }
        isPingingAll = true
        profilePings = [:]

        let queue = DispatchQueue(label: "com.proxyan.client.pingall", attributes: .concurrent)
        let semaphore = DispatchSemaphore(value: 4)
        let group = DispatchGroup()

        for item in profiles {
            group.enter()
            queue.async {
                semaphore.wait()
                if item.config.protocolType.usesXrayCore, !item.config.rawUri.isEmpty {
                    let realMs = XrayBridge.pingRealDelay(shareLink: item.config.rawUri, timeoutSec: 4)
                    DispatchQueue.main.async {
                        self.profilePings[item.id] = realMs ?? -1
                    }
                    semaphore.signal()
                    group.leave()
                } else {
                    NetworkChecker.measureTcpPing(host: item.config.host, port: item.config.port, timeout: 2.5) { ms in
                        self.profilePings[item.id] = ms ?? -1
                        semaphore.signal()
                        group.leave()
                    }
                }
            }
        }
        group.notify(queue: .main) { [weak self] in
            self?.isPingingAll = false
        }
    }

    func checkPublicIp() {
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
            case .failure:
                self.ipCheckError = "Không tra được IP: lỗi mạng hoặc proxy chưa thông"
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
        logText = SharedStore.readLogs(maxLines: 120)
    }

    func clearLogs() {
        SharedStore.clearLogs()
        refreshLogs()
    }

    func refreshLifetime() {
        lifetimeUp = SharedStore.lifetimeUp
        lifetimeDown = SharedStore.lifetimeDown
    }

    func setForeground(_ active: Bool) {
        isForeground = active
        if active {
            appRamMB = SharedStore.currentRamMB()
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
        statsTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            self?.tickSecond()
        }
    }

    private func stopStatsPolling() {
        statsTimer?.invalidate()
        statsTimer = nil
        if status != .connected {
            speedUp = 0
            speedDown = 0
        }
    }

    private func tickSecond() {
        guard isForeground else { return }
        tickCounter += 1
        if let start = localConnectStart, status == .connected {
            connectedSeconds = max(0, Int(Date().timeIntervalSince(start)))
        }
        if tickCounter % 3 == 0 {
            appRamMB = SharedStore.currentRamMB()
        }
        pollExtensionStats()
    }

    private func pollExtensionStats() {
        guard let session = manager?.connection as? NETunnelProviderSession,
              status == .connected,
              let msg = "stats".data(using: .utf8) else {
            return
        }
        try? session.sendProviderMessage(msg) { [weak self] responseData in
            guard let self = self,
                  let data = responseData,
                  let payload = try? JSONDecoder().decode(TunnelStatsPayload.self, from: data) else {
                return
            }
            DispatchQueue.main.async {
                let now = Date()
                let elapsed = max(0.2, now.timeIntervalSince(self.prevSampleDate))
                let dUp = payload.bytesUp >= self.prevUp ? (payload.bytesUp - self.prevUp) : 0
                let dDown = payload.bytesDown >= self.prevDown ? (payload.bytesDown - self.prevDown) : 0

                self.speedUp = UInt64(Double(dUp) / elapsed)
                self.speedDown = UInt64(Double(dDown) / elapsed)
                self.sessionUp = payload.bytesUp
                self.sessionDown = payload.bytesDown
                self.prevUp = payload.bytesUp
                self.prevDown = payload.bytesDown
                self.prevSampleDate = now
                if payload.connectedAtEpoch > 0 {
                    self.connectedSeconds = max(0, Int(now.timeIntervalSince1970 - payload.connectedAtEpoch))
                }
                if self.tickCounter % 4 == 0 {
                    self.refreshLifetime()
                }
            }
        }
    }
}

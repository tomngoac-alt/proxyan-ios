import Darwin
import Foundation
import NetworkExtension
import Tun2SocksKit
#if canImport(WidgetKit)
import WidgetKit
#endif

final class PacketTunnelProvider: NEPacketTunnelProvider {

    private var activeConfig: ProxyConfigModel = ProxyConfigModel()
    private var xrayStarted: Bool = false
    private var tun2socksStarted: Bool = false
    private var currentTunTargetHost: String = ""
    private var currentTunTargetPort: Int = 0
    private var isStopping: Bool = false
    private var flushedUp: UInt64 = 0
    private var flushedDown: UInt64 = 0
    private var connectedAtEpoch: TimeInterval = 0
    private var flushTimer: DispatchSourceTimer?
    private var scheduleTimer: DispatchSourceTimer?

    // Auto-Failover Watchdog (v5.4) & v7.0 Smart Latency / Data Limit Guard
    private var failoverTimer: DispatchSourceTimer?
    private let failoverQueue = DispatchQueue(label: "com.proxyan.client.tunnel.failover", qos: .utility)
    private var failoverStrikes: Int = 0
    private var isCheckingFailover: Bool = false
    private var latencyCheckCounter: Int = 0
    private var dataLimitWarnedToday: Bool = false
    private let bannerLock = NSLock()
    private var pendingFailoverBanner: String? = nil

    // KVO observer on `defaultPath` to recover automatically on Wi-Fi <-> 4G handoff / wake from sleep
    private static var defaultPathKvoContext: UInt8 = 0
    private let pathObserverLock = NSLock()
    private var isObservingDefaultPath: Bool = false
    private var lastSatisfiedPath: NWPath?
    private var pathResetWork: DispatchWorkItem?
    private let pathMonitorQueue = DispatchQueue(label: "com.proxyan.client.tunnel.path", qos: .utility)

    private let localXraySocksPort = 10808
    private let localXrayHttpPort = 10809

    deinit {
        stopPathObserver()
    }

    override func startTunnel(options: [String: NSObject]?, completionHandler: @escaping (Error?) -> Void) {
        XrayBridge.configureLowMemory()
        stopPathObserver()

        let cfg: ProxyConfigModel = {
            if let proto = self.protocolConfiguration as? NETunnelProviderProtocol,
               let jsonStr = proto.providerConfiguration?["config_json"] as? String,
               let data = jsonStr.data(using: .utf8),
               let decoded = try? JSONDecoder().decode(ProxyConfigModel.self, from: data) {
                return decoded
            }
            return SharedStore.loadConfig()
        }()

        self.activeConfig = cfg
        self.xrayStarted = false
        self.tun2socksStarted = false
        self.isStopping = false
        self.flushedUp = 0
        self.flushedDown = 0
        self.latencyCheckCounter = 0
        self.dataLimitWarnedToday = false
        self.connectedAtEpoch = Date().timeIntervalSince1970

        let host = cfg.host.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        guard !host.isEmpty, (1...65535).contains(cfg.port) else {
            let err = NSError(
                domain: "com.proxyan.client",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Địa chỉ IP hoặc Port không hợp lệ"]
            )
            SharedStore.appendLog("LỖI: IP/Port không hợp lệ")
            completionHandler(err)
            return
        }

        let dnsList = cfg.dnsServer
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let finalDns = dnsList.isEmpty ? ["1.1.1.1", "8.8.8.8"] : dnsList

        let bypassList = cfg.bypassDomains
            .components(separatedBy: CharacterSet(charactersIn: ",;\n"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        let blockedList = cfg.blockedDomains
            .components(separatedBy: CharacterSet(charactersIn: ",;\n"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        // 1. Pre-resolve server IPs (IPv4 + IPv6) BEFORE bringing up TUN so outbound proxy traffic never loops.
        // This also acts as DNS bootstrap for domain-based proxy servers in Xray mode.
        let resolved = NetworkDiagnostics.resolveIPAddresses(for: host)
        let isIPv6OnlyServer = resolved.ipv4.isEmpty && !resolved.ipv6.isEmpty

        // v5.7: resolve Proxy Chain & Multi-Node Service Routing profiles + bootstrap IPs
        let savedProfiles = SharedStore.loadProfiles()
        func findProfileById(_ idStr: String) -> SavedProxyProfile? {
            let clean = idStr.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty else { return nil }
            return savedProfiles.first(where: { $0.id.uuidString.caseInsensitiveCompare(clean) == .orderedSame })
        }
        let chainEntryProf = cfg.chainEnabled ? findProfileById(cfg.chainEntryProfileId) : nil
        let svcAiProf = cfg.serviceRoutingEnabled ? findProfileById(cfg.serviceAiProfileId) : nil
        let svcMediaProf = cfg.serviceRoutingEnabled ? findProfileById(cfg.serviceMediaProfileId) : nil
        let svcSocialProf = cfg.serviceRoutingEnabled ? findProfileById(cfg.serviceSocialProfileId) : nil
        var extraBootstrapHosts: [String: [String]] = [:]
        var extraExcludedV4: [String] = []
        var extraExcludedV6: [String] = []
        for p in [chainEntryProf, svcAiProf, svcMediaProf, svcSocialProf].compactMap({ $0 }) {
            let h = p.config.host.trimmingCharacters(in: CharacterSet(charactersIn: "[] "))
            guard !h.isEmpty else { continue }
            let r = NetworkDiagnostics.resolveIPAddresses(for: h)
            let ips = r.ipv4.isEmpty ? r.ipv6 : r.ipv4
            if !ips.isEmpty { extraBootstrapHosts[h] = ips }
            for ip4 in r.ipv4 where !extraExcludedV4.contains(ip4) { extraExcludedV4.append(ip4) }
            for ip6 in r.ipv6 where !extraExcludedV6.contains(ip6) { extraExcludedV6.append(ip6) }
        }
        let accessLogPath: String? = cfg.enableTrafficInspector ? SharedStore.trafficAccessLogPath : nil
        if cfg.enableTrafficInspector { SharedStore.clearTrafficRecords() }

        // 2. If protocol uses Xray-core (VLESS / VMess / Trojan / SS / HY2 / WG), start local Xray on 127.0.0.1:10808
        if cfg.protocolType.usesXrayCore {
            guard !cfg.rawUri.isEmpty else {
                let err = NSError(
                    domain: "com.proxyan.client",
                    code: 2,
                    userInfo: [NSLocalizedDescriptionKey: "Thiếu link cấu hình \(cfg.protocolType.badge)"]
                )
                SharedStore.appendLog("LỖI: Thiếu link \(cfg.protocolType.badge)")
                completionHandler(err)
                return
            }

            let bootstrapIPs = resolved.ipv4.isEmpty ? resolved.ipv6 : resolved.ipv4
            let customBlockRules = NetworkDiagnostics.parseHostsBlocklist(SharedStore.loadCustomBlocklist())
            switch XrayBridge.buildXrayConfig(
                fromShareLink: cfg.rawUri,
                socksPort: localXraySocksPort,
                httpPort: localXrayHttpPort,
                dnsServers: finalDns,
                bypassLan: cfg.bypassLan,
                bypassDomains: bypassList,
                blockedDomains: blockedList,
                enableUdp: cfg.enableUdp,
                blockAds: cfg.blockAds,
                routingMode: cfg.routingMode,
                nodeSpoofSni: cfg.nodeSpoofSni,
                autoSpoofSni: cfg.autoSpoofSni,
                enableSpoofSni: cfg.enableSpoofSni,
                spoofSni: cfg.spoofSni,
                spoofMode: cfg.spoofMode,
                verifyPeerCertByName: cfg.verifyPeerCertByName,
                enableTlsFragment: cfg.enableTlsFragment,
                fragmentPackets: cfg.fragmentPackets,
                fragmentLength: cfg.fragmentLength,
                fragmentInterval: cfg.fragmentInterval,
                fragmentMaxSplit: cfg.fragmentMaxSplit,
                enableMux: cfg.enableMux,
                muxConcurrency: cfg.muxConcurrency,
                enableUdpNoise: cfg.enableUdpNoise,
                udpNoiseLength: cfg.udpNoiseLength,
                allowDomains: cfg.allowDomains.components(separatedBy: CharacterSet(charactersIn: ",;\n")).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty },
                customBlocklistRules: customBlockRules,
                adBlockLevel: cfg.adBlockLevel,
                dnsPrivacyMode: cfg.dnsPrivacyMode,
                enableFakeDns: cfg.enableFakeDns,
                gamingMode: cfg.gamingMode,
                chainEntryProfile: chainEntryProf,
                serviceAiProfile: svcAiProf,
                serviceMediaProfile: svcMediaProf,
                serviceSocialProfile: svcSocialProf,
                extraBootstrapHosts: extraBootstrapHosts,
                trafficAccessLogPath: accessLogPath,
                bootstrapHost: host,
                bootstrapIPs: bootstrapIPs,
                isIPv6OnlyServer: isIPv6OnlyServer
            ) {
            case .failure(let err):
                SharedStore.appendLog("LỖI cấu hình Xray: \(err.localizedDescription)")
                completionHandler(err)
                return
            case .success(let xrayJson):
                var runErr = XrayBridge.runXray(xrayJson: xrayJson)
                if runErr != nil && cfg.enableFakeDns {
                    SharedStore.appendLog("FakeDNS không khả dụng trên cấu hình này → tự thử lại không FakeDNS")
                    if case .success(let fallbackJson) = XrayBridge.buildXrayConfig(
                        fromShareLink: cfg.rawUri,
                        socksPort: localXraySocksPort,
                        httpPort: localXrayHttpPort,
                        dnsServers: finalDns,
                        bypassLan: cfg.bypassLan,
                        bypassDomains: bypassList,
                        blockedDomains: blockedList,
                        enableUdp: cfg.enableUdp,
                        blockAds: cfg.blockAds,
                        routingMode: cfg.routingMode,
                        nodeSpoofSni: cfg.nodeSpoofSni,
                        autoSpoofSni: cfg.autoSpoofSni,
                        enableSpoofSni: cfg.enableSpoofSni,
                        spoofSni: cfg.spoofSni,
                        spoofMode: cfg.spoofMode,
                        verifyPeerCertByName: cfg.verifyPeerCertByName,
                        enableTlsFragment: cfg.enableTlsFragment,
                        fragmentPackets: cfg.fragmentPackets,
                        fragmentLength: cfg.fragmentLength,
                        fragmentInterval: cfg.fragmentInterval,
                        fragmentMaxSplit: cfg.fragmentMaxSplit,
                        enableMux: cfg.enableMux,
                        muxConcurrency: cfg.muxConcurrency,
                        enableUdpNoise: cfg.enableUdpNoise,
                        udpNoiseLength: cfg.udpNoiseLength,
                        allowDomains: cfg.allowDomains.components(separatedBy: CharacterSet(charactersIn: ",;\n")).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty },
                        customBlocklistRules: customBlockRules,
                        adBlockLevel: cfg.adBlockLevel,
                        dnsPrivacyMode: cfg.dnsPrivacyMode,
                        enableFakeDns: false,
                        gamingMode: cfg.gamingMode,
                        chainEntryProfile: chainEntryProf,
                        serviceAiProfile: svcAiProf,
                        serviceMediaProfile: svcMediaProf,
                        serviceSocialProfile: svcSocialProf,
                        extraBootstrapHosts: extraBootstrapHosts,
                        trafficAccessLogPath: accessLogPath,
                        bootstrapHost: host,
                        bootstrapIPs: bootstrapIPs,
                        isIPv6OnlyServer: isIPv6OnlyServer
                    ) {
                        runErr = XrayBridge.runXray(xrayJson: fallbackJson)
                    }
                }
                if let runErr = runErr {
                    SharedStore.appendLog("LỖI khởi chạy Xray: \(runErr.localizedDescription)")
                    completionHandler(runErr)
                    return
                }
                self.xrayStarted = true
                // Wait until local Xray SOCKS5 port accepts connections (prevents first-request failures/lag)
                if !Self.waitForLocalPort(port: localXraySocksPort, timeout: 1.5) {
                    XrayBridge.stopXray()
                    self.xrayStarted = false
                    let err = NSError(
                        domain: "com.proxyan.client",
                        code: 3,
                        userInfo: [NSLocalizedDescriptionKey: "Xray-core không mở được cổng SOCKS5 nội bộ"]
                    )
                    SharedStore.appendLog("LỖI: Xray không lắng nghe 127.0.0.1:\(localXraySocksPort)")
                    completionHandler(err)
                    return
                }
            }
        }

        // 3. CRITICAL: Always use numeric tunnelRemoteAddress ("127.0.0.1") for iOS 15 compatibility.
        let settings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: "127.0.0.1")
        let safeMtu = max(1280, min(cfg.mtu, 9000))
        settings.mtu = NSNumber(value: safeMtu)

        if cfg.protocolType == .http {
            // Native iOS HTTP/HTTPS proxy mode (ultra-low RAM)
            let ipv4 = NEIPv4Settings(addresses: ["198.18.0.2"], subnetMasks: ["255.255.255.0"])
            ipv4.includedRoutes = []
            settings.ipv4Settings = ipv4

            let ipv6 = NEIPv6Settings(addresses: ["fd00:198:18::2"], networkPrefixLengths: [64])
            ipv6.includedRoutes = []
            settings.ipv6Settings = ipv6

            let proxy = NEProxySettings()
            let server = NEProxyServer(address: host, port: cfg.port)
            if !cfg.username.isEmpty {
                server.authenticationRequired = true
                server.username = cfg.username
                server.password = cfg.password
            }
            proxy.httpEnabled = true
            proxy.httpServer = server
            proxy.httpsEnabled = true
            proxy.httpsServer = server
            proxy.matchDomains = [""]
            proxy.excludeSimpleHostnames = true

            var exceptions = bypassList
            if cfg.routingMode == .bypassVN {
                for pat in XrayBridge.httpModeVnExceptionDomains where !exceptions.contains(pat) {
                    exceptions.append(pat)
                }
            }
            if !exceptions.isEmpty {
                proxy.exceptionList = exceptions
            }
            settings.proxySettings = proxy
        } else {
            // Full-Tunnel dual-stack TUN -> Tun2SocksKit (to local Xray 127.0.0.1:10808 or direct SOCKS5)
            let ipv4 = NEIPv4Settings(addresses: ["198.18.0.1"], subnetMasks: ["255.255.255.0"])
            ipv4.includedRoutes = [NEIPv4Route.default()]

            var excludedV4: [NEIPv4Route] = [
                NEIPv4Route(destinationAddress: "127.0.0.0", subnetMask: "255.0.0.0")
            ]
            for ip in resolved.ipv4 {
                excludedV4.append(NEIPv4Route(destinationAddress: ip, subnetMask: "255.255.255.255"))
            }
            for ip in extraExcludedV4 {
                excludedV4.append(NEIPv4Route(destinationAddress: ip, subnetMask: "255.255.255.255"))
            }
            if let wifi = NetworkDiagnostics.detectWifiSubnet() {
                excludedV4.append(NEIPv4Route(destinationAddress: wifi.networkAddress, subnetMask: wifi.netmask))
            }
            if cfg.bypassLan {
                excludedV4.append(NEIPv4Route(destinationAddress: "10.0.0.0", subnetMask: "255.0.0.0"))
                excludedV4.append(NEIPv4Route(destinationAddress: "172.16.0.0", subnetMask: "255.240.0.0"))
                excludedV4.append(NEIPv4Route(destinationAddress: "192.168.0.0", subnetMask: "255.255.0.0"))
            }
            ipv4.excludedRoutes = excludedV4
            settings.ipv4Settings = ipv4

            // Dual-stack IPv6 TUN prevents Happy Eyeballs stalls (300ms+) and blocks IPv6 leaks on iOS 15
            let ipv6 = NEIPv6Settings(addresses: ["fd00:198:18::1"], networkPrefixLengths: [64])
            ipv6.includedRoutes = [NEIPv6Route.default()]
            var excludedV6: [NEIPv6Route] = [
                NEIPv6Route(destinationAddress: "::1", networkPrefixLength: 128)
            ]
            for ip6 in resolved.ipv6 {
                excludedV6.append(NEIPv6Route(destinationAddress: ip6, networkPrefixLength: 128))
            }
            for ip6 in extraExcludedV6 {
                excludedV6.append(NEIPv6Route(destinationAddress: ip6, networkPrefixLength: 128))
            }
            ipv6.excludedRoutes = excludedV6
            settings.ipv6Settings = ipv6

            // For direct SOCKS5 with UDP disabled, use DoT (NEDNSOverTLSSettings) on public resolvers so DNS doesn't break without UDP
            let dns: NEDNSSettings
            if !cfg.protocolType.usesXrayCore && !cfg.enableUdp && Self.allServersSupportDoT(finalDns) {
                let dot = NEDNSOverTLSSettings(servers: finalDns)
                dot.matchDomains = [""]
                dns = dot
            } else {
                let plain = NEDNSSettings(servers: finalDns)
                plain.matchDomains = [""]
                dns = plain
            }
            settings.dnsSettings = dns
        }

        setTunnelNetworkSettings(settings) { [weak self] error in
            guard let self = self else { return }
            if let error = error {
                if self.xrayStarted {
                    XrayBridge.stopXray()
                    self.xrayStarted = false
                }
                SharedStore.appendLog("LỖI cấu hình TUN: \(error.localizedDescription)")
                completionHandler(error)
                return
            }

            if cfg.protocolType != .http {
                let targetHost = self.xrayStarted ? "127.0.0.1" : host
                let targetPort = self.xrayStarted ? self.localXraySocksPort : cfg.port
                let user = self.xrayStarted ? "" : cfg.username
                let pass = self.xrayStarted ? "" : cfg.password
                // CRITICAL: local Xray SOCKS5 inbound requires standard RFC 1928 UDP_IN_UDP ('udp')
                let effectiveUdp = self.xrayStarted ? true : cfg.enableUdp

                let yaml = self.buildHevSocks5Yaml(
                    host: targetHost,
                    port: targetPort,
                    user: user,
                    pass: pass,
                    enableUdp: effectiveUdp,
                    mtu: safeMtu
                )
                self.currentTunTargetHost = targetHost
                self.currentTunTargetPort = targetPort
                self.tun2socksStarted = true
                Socks5Tunnel.run(withConfig: .string(content: yaml)) { [weak self] code in
                    let wasStopping = self?.isStopping ?? false
                    SharedStore.appendLog(wasStopping ? "Tun2Socks đã dừng sạch (code \(code))" : "LỖI/Dừng Tun2Socks (code \(code))")
                    if !wasStopping && code != 0 {
                        self?.tun2socksStarted = false
                    }
                }
                self.startTrafficFlushTimer()
                self.startFailoverWatchdog()
                self.startScheduleTimer()
                let modeLabel = cfg.routingMode == .bypassVN ? "BypassVN" : "Global"
                let sniTag: String = {
                    if !cfg.nodeSpoofSni.trimmingCharacters(in: .whitespaces).isEmpty {
                        return " +NodeSNI:\(XrayBridge.cleanDomainInput(cfg.nodeSpoofSni))"
                    }
                    if cfg.enableSpoofSni && !cfg.spoofSni.trimmingCharacters(in: .whitespaces).isEmpty {
                        return " +Spoof:\(XrayBridge.cleanDomainInput(cfg.spoofSni))"
                    }
                    return cfg.autoSpoofSni ? " +AutoSpoof" : ""
                }()
                let fragTag = cfg.enableTlsFragment ? " +Frag(\(cfg.fragmentPackets))" : ""
                let muxTag = cfg.enableMux ? " +Mux(\(cfg.muxConcurrency))" : ""
                let noiseTag = cfg.enableUdpNoise ? " +UDPNoise" : ""
                let extraV56 = (cfg.gamingMode ? " +Gaming" : "") + (cfg.enableFakeDns ? " +FakeDNS" : "") + (cfg.dnsPrivacyMode != .auto ? " +DNS:\(cfg.dnsPrivacyMode.shortLabel)" : "")
                SharedStore.appendLog("KẾT NỐI \(cfg.protocolType.badge) [\(modeLabel)\(sniTag)\(fragTag)\(muxTag)\(noiseTag)\(extraV56)] → \(host):\(cfg.port) (v4:\(resolved.ipv4.count), v6:\(resolved.ipv6.count))")
            } else {
                SharedStore.appendLog("KẾT NỐI HTTP → \(host):\(cfg.port)")
            }

            SharedStore.syncWidgetState(isConnected: true, config: cfg)
            Self.reloadWidgets()
            self.startPathObserver()
            completionHandler(nil)
        }
    }

    override func stopTunnel(with reason: NEProviderStopReason, completionHandler: @escaping () -> Void) {
        isStopping = true
        stopPathObserver()
        stopFailoverWatchdog()
        stopScheduleTimer()
        flushTimer?.cancel()
        flushTimer = nil
        if tun2socksStarted {
            flushTrafficDelta()
            Socks5Tunnel.quit()
            tun2socksStarted = false
        }
        if xrayStarted {
            XrayBridge.stopXray()
            xrayStarted = false
        }
        SharedStore.syncWidgetState(isConnected: false)
        Self.reloadWidgets()
        SharedStore.appendLog("NGẮT KẾT NỐI (mã \(reason.rawValue))")
        completionHandler()
    }

    override func handleAppMessage(_ messageData: Data, completionHandler: ((Data?) -> Void)? = nil) {
        guard let req = String(data: messageData, encoding: .utf8) else {
            completionHandler?(nil)
            return
        }
        if req == "stats" {
            let st = (tun2socksStarted && activeConfig.protocolType != .http) ? Socks5Tunnel.stats : nil
            bannerLock.lock()
            let banner = pendingFailoverBanner
            pendingFailoverBanner = nil
            bannerLock.unlock()

            let payload = TunnelStatsPayload(
                bytesUp: UInt64(max(0, st?.up.bytes ?? 0)),
                bytesDown: UInt64(max(0, st?.down.bytes ?? 0)),
                packetsUp: UInt64(max(0, st?.up.packets ?? 0)),
                packetsDown: UInt64(max(0, st?.down.packets ?? 0)),
                connectedAtEpoch: connectedAtEpoch,
                statsSupported: activeConfig.protocolType != .http,
                tunnelRamMB: SharedStore.currentRamMB(),
                activeHost: activeConfig.host,
                activePort: activeConfig.port,
                activeProtoRaw: activeConfig.protocolType.rawValue,
                failoverBanner: banner
            )
            let data = try? JSONEncoder().encode(payload)
            completionHandler?(data)
            return
        }
        if req == "reset_connections" {
            if xrayStarted {
                XrayBridge.resetConnections()
            }
            SharedStore.appendLog("Đã reset toàn bộ kết nối & cache")
            completionHandler?("ok".data(using: .utf8))
            return
        }
        completionHandler?(nil)
    }

    // MARK: - Network Handoff Recovery (`defaultPath` KVO)

    private func startPathObserver() {
        pathObserverLock.lock()
        defer { pathObserverLock.unlock() }
        guard !isObservingDefaultPath else { return }
        lastSatisfiedPath = self.defaultPath
        addObserver(self, forKeyPath: "defaultPath", options: [.new], context: &Self.defaultPathKvoContext)
        isObservingDefaultPath = true
    }

    private func stopPathObserver() {
        pathObserverLock.lock()
        pathResetWork?.cancel()
        pathResetWork = nil
        lastSatisfiedPath = nil
        let wasObserving = isObservingDefaultPath
        isObservingDefaultPath = false
        pathObserverLock.unlock()

        if wasObserving {
            removeObserver(self, forKeyPath: "defaultPath", context: &Self.defaultPathKvoContext)
        }
    }

    override func observeValue(
        forKeyPath keyPath: String?,
        of object: Any?,
        change: [NSKeyValueChangeKey: Any]?,
        context: UnsafeMutableRawPointer?
    ) {
        guard context == &Self.defaultPathKvoContext else {
            super.observeValue(forKeyPath: keyPath, of: object, change: change, context: context)
            return
        }
        guard !isStopping, let newPath = self.defaultPath, newPath.status == .satisfied else {
            return
        }
        pathObserverLock.lock()
        if let prev = lastSatisfiedPath, newPath.isEqual(to: prev) {
            pathObserverLock.unlock()
            return
        }
        let hadPrevious = (lastSatisfiedPath != nil)
        lastSatisfiedPath = newPath
        pathResetWork?.cancel()
        guard hadPrevious else {
            pathObserverLock.unlock()
            return
        }
        let work = DispatchWorkItem { [weak self] in
            guard let self = self, !self.isStopping else { return }
            if self.xrayStarted {
                XrayBridge.resetConnections()
            }
            let netLabel = newPath.isExpensive ? "4G/Di động" : "Wi-Fi"
            SharedStore.appendLog("Đổi mạng (\(netLabel)) → Đã tự làm mới kết nối chống treo")
        }
        pathResetWork = work
        pathObserverLock.unlock()
        pathMonitorQueue.asyncAfter(deadline: .now() + 0.8, execute: work)
    }

    // MARK: - Helpers

    private func buildHevSocks5Yaml(
        host: String,
        port: Int,
        user: String,
        pass: String,
        enableUdp: Bool,
        mtu: Int
    ) -> String {
        let udpMode = enableUdp ? "udp" : "tcp"
        let safeHost = host.replacingOccurrences(of: "'", with: "''")
        var lines: [String] = [
            "tunnel:",
            "  mtu: \(mtu)",
            "socks5:",
            "  port: \(port)",
            "  address: '\(safeHost)'",
            "  udp: '\(udpMode)'"
        ]
        if !user.isEmpty {
            let safeUser = user.replacingOccurrences(of: "'", with: "''")
            let safePass = pass.replacingOccurrences(of: "'", with: "''")
            lines.append("  username: '\(safeUser)'")
            lines.append("  password: '\(safePass)'")
        }
        // Tuned for iPhone 7 Plus (A10 / 50MB NE jetsam):
        // - max-session-count prevents unbounded lwIP sessions colliding with Go Xray runtime (hev-socks5-tunnel 2.21)
        // - 32KB TCP buffer + 4 UDP copy buffers keeps RAM low while preserving smooth throughput
        lines.append(contentsOf: [
            "misc:",
            "  task-stack-size: 53248",
            "  tcp-buffer-size: 32768",
            "  max-session-count: 140",
            "  udp-copy-buffer-nums: 4",
            "  connect-timeout: 5000",
            "  read-write-timeout: 60000",
            "  log-level: error"
        ])
        return lines.joined(separator: "\n")
    }

    private func startTrafficFlushTimer() {
        flushTimer?.cancel()
        let interval: Int = activeConfig.smartSleep ? 60 : 15
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
        timer.schedule(deadline: .now() + .seconds(interval), repeating: .seconds(interval))
        timer.setEventHandler { [weak self] in
            self?.flushTrafficDelta()
        }
        timer.resume()
        flushTimer = timer
    }

    private func startScheduleTimer() {
        stopScheduleTimer()
        guard activeConfig.scheduleEnabled else { return }
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
        timer.schedule(deadline: .now() + 30, repeating: 30)
        timer.setEventHandler { [weak self] in
            guard let self = self, !self.isStopping else { return }
            let cfg = self.activeConfig
            guard cfg.scheduleEnabled else { return }
            if !NetworkDiagnostics.isCurrentScheduleActive(startMinute: cfg.scheduleStartMinute, endMinute: cfg.scheduleEndMinute) {
                SharedStore.appendLog("⏰ Hết khung giờ hẹn tự động → Tự ngắt VPN")
                self.isStopping = true
                self.cancelTunnelWithError(nil)
            }
        }
        timer.resume()
        scheduleTimer = timer
    }

    private func stopScheduleTimer() {
        scheduleTimer?.cancel()
        scheduleTimer = nil
    }

    private func flushTrafficDelta() {
        guard tun2socksStarted else { return }
        let st = Socks5Tunnel.stats
        let curUp = UInt64(max(0, st.up.bytes))
        let curDown = UInt64(max(0, st.down.bytes))
        let dUp = curUp >= flushedUp ? (curUp - flushedUp) : 0
        let dDown = curDown >= flushedDown ? (curDown - flushedDown) : 0
        if dUp > 0 || dDown > 0 {
            SharedStore.addLifetimeTraffic(deltaUp: dUp, deltaDown: dDown)
            flushedUp = curUp
            flushedDown = curDown
            if activeConfig.dailyDataLimitMB > 0 {
                let limitBytes = UInt64(activeConfig.dailyDataLimitMB) * 1024 * 1024
                let todayBytes = SharedStore.todayTrafficBytes()
                if todayBytes >= limitBytes {
                    if !dataLimitWarnedToday {
                        dataLimitWarnedToday = true
                        let warnMsg = "⚠ Đã đạt hạn mức Data ngày (\(activeConfig.dailyDataLimitMB) MB)"
                        bannerLock.lock()
                        pendingFailoverBanner = warnMsg
                        bannerLock.unlock()
                        SharedStore.appendLog(warnMsg)
                    }
                    if activeConfig.autoStopOnDataLimit && !isStopping {
                        SharedStore.appendLog("🛑 Tự ngắt VPN do vượt hạn mức Data ngày (\(activeConfig.dailyDataLimitMB) MB)")
                        isStopping = true
                        cancelTunnelWithError(nil)
                    }
                }
            }
        }
    }

    // MARK: - Background Auto-Failover Watchdog (v5.4)

    private static func reloadWidgets() {
        #if canImport(WidgetKit)
        if #available(iOS 14.0, *) {
            WidgetCenter.shared.reloadAllTimelines()
        }
        #endif
    }

    private func startFailoverWatchdog() {
        stopFailoverWatchdog()
        guard (activeConfig.autoFailover || activeConfig.autoDpiBypass || activeConfig.smartLatencySwitch), activeConfig.protocolType != .http else { return }
        failoverStrikes = 0
        latencyCheckCounter = 0
        isCheckingFailover = false
        let timer = DispatchSource.makeTimerSource(queue: failoverQueue)
        timer.schedule(deadline: .now() + 25, repeating: 25)
        timer.setEventHandler { [weak self] in
            self?.runFailoverCheck()
        }
        timer.resume()
        failoverTimer = timer
    }

    private func stopFailoverWatchdog() {
        failoverTimer?.cancel()
        failoverTimer = nil
        failoverStrikes = 0
        isCheckingFailover = false
    }

    private func isSameNode(_ a: ProxyConfigModel, _ b: ProxyConfigModel) -> Bool {
        if a.protocolType != b.protocolType { return false }
        if a.protocolType.usesXrayCore && !a.rawUri.isEmpty && !b.rawUri.isEmpty {
            return a.rawUri == b.rawUri
        }
        return a.host == b.host && a.port == b.port
    }

    private func probeCurrentTunnelLatencyMs() -> Int? {
        if xrayStarted {
            return NetworkDiagnostics.probeHttp204ViaProxy(
                proxyHost: "127.0.0.1",
                proxyPort: localXraySocksPort,
                isHttpProxy: false,
                timeoutMs: 3500
            )
        }
        return NetworkDiagnostics.probeHttp204ViaProxy(
            proxyHost: activeConfig.host,
            proxyPort: activeConfig.port,
            isHttpProxy: activeConfig.protocolType == .http,
            username: activeConfig.username,
            password: activeConfig.password,
            timeoutMs: 3500
        )
    }

    private func probeCurrentTunnelHealth() -> Bool {
        return probeCurrentTunnelLatencyMs() != nil
    }

    private func runFailoverCheck() {
        guard !isStopping, (activeConfig.autoFailover || activeConfig.autoDpiBypass || activeConfig.smartLatencySwitch), !isCheckingFailover else { return }
        guard self.defaultPath?.status == .satisfied else {
            // Physical Wi-Fi/4G is offline — do not count strikes
            failoverStrikes = 0
            return
        }
        isCheckingFailover = true
        defer { isCheckingFailover = false }

        if let ms = probeCurrentTunnelLatencyMs() {
            failoverStrikes = 0
            if activeConfig.smartLatencySwitch {
                latencyCheckCounter += 1
                if latencyCheckCounter >= 10 && ms > 400 {
                    latencyCheckCounter = 0
                    let targetMax = min(220, max(80, ms * 60 / 100))
                    performBackgroundFailover(
                        maxCandidateMs: targetMax,
                        reasonPrefix: "⚡ Smart Latency (cũ \(ms)ms)"
                    )
                }
            }
            return
        }

        failoverStrikes += 1
        if failoverStrikes < 3 {
            return
        }

        // Confirm once more after 1.5s to avoid false positive during transient cell handoff
        usleep(1_500_000)
        if isStopping || probeCurrentTunnelHealth() {
            failoverStrikes = 0
            return
        }

        // Auto-DPI Bypass (v5.6): detect ISP blocking before abandoning current node
        if activeConfig.autoDpiBypass && !activeConfig.enableTlsFragment && !activeConfig.autoSpoofSni && !activeConfig.enableSpoofSni {
            failoverStrikes = 0
            performAutoDpiUpgrade()
            return
        }

        failoverStrikes = 0
        guard activeConfig.autoFailover else { return }
        performBackgroundFailover()
    }

    private func performAutoDpiUpgrade() {
        guard !isStopping, activeConfig.protocolType.usesXrayCore, !activeConfig.rawUri.isEmpty else { return }
        var upgraded = activeConfig
        upgraded.enableTlsFragment = true
        upgraded.fragmentPackets = "tlshello"
        upgraded.fragmentLength = "50-100"
        upgraded.fragmentInterval = "10-20"
        if !upgraded.enableSpoofSni && upgraded.nodeSpoofSni.trimmingCharacters(in: .whitespaces).isEmpty {
            upgraded.autoSpoofSni = true
        }

        let cleanHost = upgraded.host.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        let resolved = NetworkDiagnostics.resolveIPAddresses(for: cleanHost)
        let isIPv6OnlyServer = resolved.ipv4.isEmpty && !resolved.ipv6.isEmpty
        let dnsList = upgraded.dnsServer.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let finalDns = dnsList.isEmpty ? ["1.1.1.1", "8.8.8.8"] : dnsList
        let bypassList = upgraded.bypassDomains.components(separatedBy: CharacterSet(charactersIn: ",;\n")).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let blockedList = upgraded.blockedDomains.components(separatedBy: CharacterSet(charactersIn: ",;\n")).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let allowList = upgraded.allowDomains.components(separatedBy: CharacterSet(charactersIn: ",;\n")).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let customBlockRules = NetworkDiagnostics.parseHostsBlocklist(SharedStore.loadCustomBlocklist())
        let bootstrapIPs = resolved.ipv4.isEmpty ? resolved.ipv6 : resolved.ipv4

        guard case .success(let newJson) = XrayBridge.buildXrayConfig(
            fromShareLink: upgraded.rawUri,
            socksPort: localXraySocksPort,
            httpPort: localXrayHttpPort,
            dnsServers: finalDns,
            bypassLan: upgraded.bypassLan,
            bypassDomains: bypassList,
            blockedDomains: blockedList,
            enableUdp: upgraded.enableUdp,
            blockAds: upgraded.blockAds,
            routingMode: upgraded.routingMode,
            nodeSpoofSni: upgraded.nodeSpoofSni,
            autoSpoofSni: upgraded.autoSpoofSni,
            enableSpoofSni: upgraded.enableSpoofSni,
            spoofSni: upgraded.spoofSni,
            spoofMode: upgraded.spoofMode,
            verifyPeerCertByName: upgraded.verifyPeerCertByName,
            enableTlsFragment: upgraded.enableTlsFragment,
            fragmentPackets: upgraded.fragmentPackets,
            fragmentLength: upgraded.fragmentLength,
            fragmentInterval: upgraded.fragmentInterval,
            fragmentMaxSplit: upgraded.fragmentMaxSplit,
            enableMux: upgraded.enableMux,
            muxConcurrency: upgraded.muxConcurrency,
            enableUdpNoise: upgraded.enableUdpNoise,
            udpNoiseLength: upgraded.udpNoiseLength,
            allowDomains: allowList,
            customBlocklistRules: customBlockRules,
            adBlockLevel: upgraded.adBlockLevel,
            dnsPrivacyMode: upgraded.dnsPrivacyMode,
            enableFakeDns: false,
            gamingMode: upgraded.gamingMode,
            bootstrapHost: cleanHost,
            bootstrapIPs: bootstrapIPs,
            isIPv6OnlyServer: isIPv6OnlyServer
        ) else { return }

        if xrayStarted {
            XrayBridge.stopXray()
            xrayStarted = false
        }
        guard XrayBridge.runXray(xrayJson: newJson) == nil else { return }
        xrayStarted = true
        _ = Self.waitForLocalPort(port: localXraySocksPort, timeout: 1.5)
        activeConfig = upgraded
        SharedStore.saveConfig(upgraded)

        let msg = "🛡 Tự phát hiện chặn DPI → Đã tự bật chống DPI Magic V2Ray (Fragment + AutoSpoof)"
        bannerLock.lock()
        pendingFailoverBanner = msg
        bannerLock.unlock()
        SharedStore.appendLog(msg)
    }

    private func performBackgroundFailover(maxCandidateMs: Int? = nil, reasonPrefix: String = "🛡 Auto-Failover") {
        let allProfiles = SharedStore.loadProfiles()
        // Prefer Xray candidates when Xray is active so Tun2SocksKit stays seamlessly attached to 127.0.0.1:10808
        let compatible = allProfiles.filter { item in
            guard !isSameNode(item.config, activeConfig) else { return false }
            if xrayStarted {
                return item.config.protocolType.usesXrayCore && !item.config.rawUri.isEmpty
            }
            return item.config.protocolType != .http
        }
        guard !compatible.isEmpty else { return }

        let ordered = compatible.filter { $0.isPinned } + compatible.filter { !$0.isPinned }
        let candidates = Array(ordered.prefix(6))

        var bestCandidate: (SavedProxyProfile, Int)? = nil
        let xrayCands = candidates.filter { $0.config.protocolType.usesXrayCore && !$0.config.rawUri.isEmpty }
        let socksCands = candidates.filter { !$0.config.protocolType.usesXrayCore }

        if !xrayCands.isEmpty {
            let delays = XrayBridge.pingBatch(
                shareLinks: xrayCands.map { $0.config.rawUri },
                nodeSpoofSnis: xrayCands.map { $0.config.nodeSpoofSni },
                timeoutSec: 4,
                globalConfig: activeConfig
            )
            for (i, item) in xrayCands.enumerated() where i < delays.count {
                if let ms = delays[i], ms > 0 {
                    if bestCandidate == nil || ms < bestCandidate!.1 {
                        bestCandidate = (item, ms)
                    }
                }
            }
        }

        for item in socksCands {
            if let ms = NetworkDiagnostics.probeHttp204ViaProxy(
                proxyHost: item.config.host,
                proxyPort: item.config.port,
                isHttpProxy: false,
                username: item.config.username,
                password: item.config.password,
                timeoutMs: 3000
            ), ms > 0 {
                if bestCandidate == nil || ms < bestCandidate!.1 {
                    bestCandidate = (item, ms)
                }
            }
        }

        guard let (winner, winnerMs) = bestCandidate, !isStopping else {
            if maxCandidateMs == nil {
                SharedStore.appendLog("Auto-Failover: Máy chủ hiện tại mất phản hồi nhưng chưa tìm thấy node dự phòng sống.")
            }
            return
        }
        if let limitMs = maxCandidateMs, winnerMs >= limitMs {
            return
        }

        var nextCfg = activeConfig
        nextCfg.protocolType = winner.config.protocolType
        nextCfg.rawUri = winner.config.rawUri
        nextCfg.host = winner.config.host
        nextCfg.port = winner.config.port
        nextCfg.username = winner.config.username
        nextCfg.password = winner.config.password
        nextCfg.nodeSpoofSni = winner.config.nodeSpoofSni

        let cleanHost = nextCfg.host.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        let resolved = NetworkDiagnostics.resolveIPAddresses(for: cleanHost)
        let isIPv6OnlyServer = resolved.ipv4.isEmpty && !resolved.ipv6.isEmpty

        let dnsList = nextCfg.dnsServer.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let finalDns = dnsList.isEmpty ? ["1.1.1.1", "8.8.8.8"] : dnsList
        let bypassList = nextCfg.bypassDomains.components(separatedBy: CharacterSet(charactersIn: ",;\n")).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let blockedList = nextCfg.blockedDomains.components(separatedBy: CharacterSet(charactersIn: ",;\n")).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }

        if nextCfg.protocolType.usesXrayCore {
            let bootstrapIPs = resolved.ipv4.isEmpty ? resolved.ipv6 : resolved.ipv4
            let allowList = nextCfg.allowDomains.components(separatedBy: CharacterSet(charactersIn: ",;\n")).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            let customBlockRules = NetworkDiagnostics.parseHostsBlocklist(SharedStore.loadCustomBlocklist())
            guard case .success(let newXrayJson) = XrayBridge.buildXrayConfig(
                fromShareLink: nextCfg.rawUri,
                socksPort: localXraySocksPort,
                httpPort: localXrayHttpPort,
                dnsServers: finalDns,
                bypassLan: nextCfg.bypassLan,
                bypassDomains: bypassList,
                blockedDomains: blockedList,
                enableUdp: nextCfg.enableUdp,
                blockAds: nextCfg.blockAds,
                routingMode: nextCfg.routingMode,
                nodeSpoofSni: nextCfg.nodeSpoofSni,
                autoSpoofSni: nextCfg.autoSpoofSni,
                enableSpoofSni: nextCfg.enableSpoofSni,
                spoofSni: nextCfg.spoofSni,
                spoofMode: nextCfg.spoofMode,
                verifyPeerCertByName: nextCfg.verifyPeerCertByName,
                enableTlsFragment: nextCfg.enableTlsFragment,
                fragmentPackets: nextCfg.fragmentPackets,
                fragmentLength: nextCfg.fragmentLength,
                fragmentInterval: nextCfg.fragmentInterval,
                fragmentMaxSplit: nextCfg.fragmentMaxSplit,
                enableMux: nextCfg.enableMux,
                muxConcurrency: nextCfg.muxConcurrency,
                enableUdpNoise: nextCfg.enableUdpNoise,
                udpNoiseLength: nextCfg.udpNoiseLength,
                allowDomains: allowList,
                customBlocklistRules: customBlockRules,
                adBlockLevel: nextCfg.adBlockLevel,
                dnsPrivacyMode: nextCfg.dnsPrivacyMode,
                enableFakeDns: false,
                gamingMode: nextCfg.gamingMode,
                bootstrapHost: cleanHost,
                bootstrapIPs: bootstrapIPs,
                isIPv6OnlyServer: isIPv6OnlyServer
            ) else {
                return
            }

            if xrayStarted {
                XrayBridge.stopXray()
                xrayStarted = false
            }
            if XrayBridge.runXray(xrayJson: newXrayJson) != nil {
                return
            }
            xrayStarted = true
            _ = Self.waitForLocalPort(port: localXraySocksPort, timeout: 1.5)
        }

        // Update excluded routes on TUN so new server IP bypasses utun cleanly
        let settings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: "127.0.0.1")
        let safeMtu = max(1280, min(nextCfg.mtu, 9000))
        settings.mtu = NSNumber(value: safeMtu)

        let ipv4 = NEIPv4Settings(addresses: ["198.18.0.1"], subnetMasks: ["255.255.255.0"])
        ipv4.includedRoutes = [NEIPv4Route.default()]
        var excludedV4: [NEIPv4Route] = [NEIPv4Route(destinationAddress: "127.0.0.0", subnetMask: "255.0.0.0")]
        for ip in resolved.ipv4 {
            excludedV4.append(NEIPv4Route(destinationAddress: ip, subnetMask: "255.255.255.255"))
        }
        if let wifi = NetworkDiagnostics.detectWifiSubnet() {
            excludedV4.append(NEIPv4Route(destinationAddress: wifi.networkAddress, subnetMask: wifi.netmask))
        }
        if nextCfg.bypassLan {
            excludedV4.append(NEIPv4Route(destinationAddress: "10.0.0.0", subnetMask: "255.0.0.0"))
            excludedV4.append(NEIPv4Route(destinationAddress: "172.16.0.0", subnetMask: "255.240.0.0"))
            excludedV4.append(NEIPv4Route(destinationAddress: "192.168.0.0", subnetMask: "255.255.0.0"))
        }
        ipv4.excludedRoutes = excludedV4
        settings.ipv4Settings = ipv4

        let ipv6 = NEIPv6Settings(addresses: ["fd00:198:18::1"], networkPrefixLengths: [64])
        ipv6.includedRoutes = [NEIPv6Route.default()]
        var excludedV6: [NEIPv6Route] = [NEIPv6Route(destinationAddress: "::1", networkPrefixLength: 128)]
        for ip6 in resolved.ipv6 {
            excludedV6.append(NEIPv6Route(destinationAddress: ip6, networkPrefixLength: 128))
        }
        ipv6.excludedRoutes = excludedV6
        settings.ipv6Settings = ipv6

        let plainDns = NEDNSSettings(servers: finalDns)
        plainDns.matchDomains = [""]
        settings.dnsSettings = plainDns

        setTunnelNetworkSettings(settings) { [weak self] err in
            guard let self = self, err == nil, !self.isStopping else { return }
            let targetHost = self.xrayStarted ? "127.0.0.1" : cleanHost
            let targetPort = self.xrayStarted ? self.localXraySocksPort : nextCfg.port
            if self.currentTunTargetHost != targetHost || self.currentTunTargetPort != targetPort {
                if self.tun2socksStarted {
                    Socks5Tunnel.quit()
                    usleep(150_000)
                }
                let yaml = self.buildHevSocks5Yaml(
                    host: targetHost,
                    port: targetPort,
                    user: self.xrayStarted ? "" : nextCfg.username,
                    pass: self.xrayStarted ? "" : nextCfg.password,
                    enableUdp: self.xrayStarted ? true : nextCfg.enableUdp,
                    mtu: safeMtu
                )
                self.currentTunTargetHost = targetHost
                self.currentTunTargetPort = targetPort
                self.tun2socksStarted = true
                Socks5Tunnel.run(withConfig: .string(content: yaml)) { _ in }
            }
        }

        self.activeConfig = nextCfg
        SharedStore.saveConfig(nextCfg)
        SharedStore.syncWidgetState(isConnected: true, config: nextCfg)
        Self.reloadWidgets()

        let msg = "\(reasonPrefix): Đã tự chuyển sang \(winner.name) (\(winnerMs) ms)"
        bannerLock.lock()
        pendingFailoverBanner = msg
        bannerLock.unlock()
        SharedStore.appendLog(msg)
    }

    /// Polls 127.0.0.1:port until Xray-core binds its local SOCKS5 listener.
    private static func waitForLocalPort(port: Int, timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            let fd = socket(AF_INET, SOCK_STREAM, 0)
            if fd >= 0 {
                var one: Int32 = 1
                setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
                var addr = sockaddr_in()
                addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
                addr.sin_family = sa_family_t(AF_INET)
                addr.sin_port = UInt16(port).bigEndian
                addr.sin_addr.s_addr = inet_addr("127.0.0.1")
                let res = withUnsafePointer(to: &addr) {
                    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                        connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                    }
                }
                close(fd)
                if res == 0 {
                    return true
                }
            }
            usleep(25_000)
        }
        return false
    }

    private static func allServersSupportDoT(_ servers: [String]) -> Bool {
        let supported: Set<String> = [
            "1.1.1.1", "1.0.0.1", "1.1.1.2",
            "8.8.8.8", "8.8.4.4",
            "9.9.9.9", "149.112.112.112"
        ]
        guard !servers.isEmpty else { return false }
        return servers.allSatisfy { supported.contains($0.trimmingCharacters(in: .whitespaces)) }
    }
}

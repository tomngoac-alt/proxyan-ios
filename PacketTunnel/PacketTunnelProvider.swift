import Foundation
import NetworkExtension
import Tun2SocksKit

final class PacketTunnelProvider: NEPacketTunnelProvider {

    private var activeConfig: ProxyConfigModel = ProxyConfigModel()
    private var xrayStarted: Bool = false
    private var tun2socksStarted: Bool = false
    private var flushedUp: UInt64 = 0
    private var flushedDown: UInt64 = 0
    private var connectedAtEpoch: TimeInterval = 0
    private var flushTimer: DispatchSourceTimer?

    private let localXraySocksPort = 10808
    private let localXrayHttpPort = 10809

    override func startTunnel(options: [String: NSObject]?, completionHandler: @escaping (Error?) -> Void) {
        XrayBridge.configureLowMemory()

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
        self.flushedUp = 0
        self.flushedDown = 0
        self.connectedAtEpoch = Date().timeIntervalSince1970

        let host = cfg.host.trimmingCharacters(in: .whitespacesAndNewlines)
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

        // 1. Pre-resolve server IPv4 addresses BEFORE bringing up TUN so outbound server traffic never loops
        let resolvedServerIps = NetworkDiagnostics.resolveIPv4Addresses(for: host)

        // 2. If protocol uses Xray-core (VLESS / VMess / Trojan / SS), start Xray-core locally on 127.0.0.1:10808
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

            switch XrayBridge.buildXrayConfig(
                fromShareLink: cfg.rawUri,
                socksPort: localXraySocksPort,
                httpPort: localXrayHttpPort,
                dnsServers: finalDns,
                bypassLan: cfg.bypassLan
            ) {
            case .failure(let err):
                SharedStore.appendLog("LỖI cấu hình Xray: \(err.localizedDescription)")
                completionHandler(err)
                return
            case .success(let xrayJson):
                if let runErr = XrayBridge.runXray(xrayJson: xrayJson) {
                    SharedStore.appendLog("LỖI khởi chạy Xray: \(runErr.localizedDescription)")
                    completionHandler(runErr)
                    return
                }
                self.xrayStarted = true
            }
        }

        // 3. CRITICAL: Always pass a numeric IP ("127.0.0.1") to tunnelRemoteAddress!
        // Passing a domain name causes iOS 15/16 NEPacketTunnelNetworkSettings to immediately reject and fail.
        let settings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: "127.0.0.1")
        let safeMtu = max(1280, min(cfg.mtu, 9000))
        settings.mtu = NSNumber(value: safeMtu)

        if cfg.protocolType == .http {
            // Ultra-lightweight native iOS HTTP/HTTPS proxy mode (~0 MB RAM)
            let ipv4 = NEIPv4Settings(addresses: ["198.18.0.2"], subnetMasks: ["255.255.255.0"])
            ipv4.includedRoutes = []
            settings.ipv4Settings = ipv4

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
            let exceptions = cfg.bypassDomains
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            if !exceptions.isEmpty {
                proxy.exceptionList = exceptions
            }
            settings.proxySettings = proxy
        } else {
            // Full-Tunnel IPv4 TUN -> Tun2SocksKit (either to local Xray 127.0.0.1:10808 or direct SOCKS5 host:port)
            let ipv4 = NEIPv4Settings(addresses: ["198.18.0.1"], subnetMasks: ["255.255.255.0"])
            ipv4.includedRoutes = [NEIPv4Route.default()]

            var excluded: [NEIPv4Route] = [
                NEIPv4Route(destinationAddress: "127.0.0.0", subnetMask: "255.0.0.0")
            ]
            for ip in resolvedServerIps {
                excluded.append(NEIPv4Route(destinationAddress: ip, subnetMask: "255.255.255.255"))
            }
            if let wifi = NetworkDiagnostics.detectWifiSubnet() {
                excluded.append(NEIPv4Route(destinationAddress: wifi.networkAddress, subnetMask: wifi.netmask))
            }
            if cfg.bypassLan {
                excluded.append(NEIPv4Route(destinationAddress: "10.0.0.0", subnetMask: "255.0.0.0"))
                excluded.append(NEIPv4Route(destinationAddress: "172.16.0.0", subnetMask: "255.240.0.0"))
                excluded.append(NEIPv4Route(destinationAddress: "192.168.0.0", subnetMask: "255.255.0.0"))
            } else {
                excluded.append(NEIPv4Route(destinationAddress: "192.168.43.0", subnetMask: "255.255.255.0"))
                excluded.append(NEIPv4Route(destinationAddress: "192.168.49.0", subnetMask: "255.255.255.0"))
            }
            ipv4.excludedRoutes = excluded
            settings.ipv4Settings = ipv4

            let dns = NEDNSSettings(servers: finalDns)
            dns.matchDomains = [""]
            settings.dnsSettings = dns

            // Also attach local HTTP proxy when Xray-core is active for maximum iOS app compatibility
            if self.xrayStarted {
                let proxy = NEProxySettings()
                let localHttp = NEProxyServer(address: "127.0.0.1", port: localXrayHttpPort)
                proxy.httpEnabled = true
                proxy.httpServer = localHttp
                proxy.httpsEnabled = true
                proxy.httpsServer = localHttp
                proxy.matchDomains = [""]
                proxy.excludeSimpleHostnames = true
                settings.proxySettings = proxy
            }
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

                let yaml = self.buildHevSocks5Yaml(
                    host: targetHost,
                    port: targetPort,
                    user: user,
                    pass: pass,
                    enableUdp: cfg.enableUdp,
                    mtu: safeMtu
                )
                self.tun2socksStarted = true
                Socks5Tunnel.run(withConfig: .string(content: yaml)) { code in
                    SharedStore.appendLog("Tun2Socks dừng (code \(code))")
                }
                self.startTrafficFlushTimer()
                SharedStore.appendLog("KẾT NỐI \(cfg.protocolType.badge) → \(host):\(cfg.port)")
            } else {
                SharedStore.appendLog("KẾT NỐI HTTP → \(host):\(cfg.port)")
            }

            completionHandler(nil)
        }
    }

    override func stopTunnel(with reason: NEProviderStopReason, completionHandler: @escaping () -> Void) {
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
        SharedStore.appendLog("NGẮT KẾT NỐI (mã \(reason.rawValue))")
        completionHandler()
    }

    override func handleAppMessage(_ messageData: Data, completionHandler: ((Data?) -> Void)? = nil) {
        guard let req = String(data: messageData, encoding: .utf8) else {
            completionHandler?(nil)
            return
        }
        if req == "stats" {
            let st = tun2socksStarted ? Socks5Tunnel.stats : nil
            let payload = TunnelStatsPayload(
                bytesUp: UInt64(max(0, st?.up.bytes ?? 0)),
                bytesDown: UInt64(max(0, st?.down.bytes ?? 0)),
                packetsUp: UInt64(max(0, st?.up.packets ?? 0)),
                packetsDown: UInt64(max(0, st?.down.packets ?? 0)),
                connectedAtEpoch: connectedAtEpoch
            )
            let data = try? JSONEncoder().encode(payload)
            completionHandler?(data)
            return
        }
        completionHandler?(nil)
    }

    private func buildHevSocks5Yaml(
        host: String,
        port: Int,
        user: String,
        pass: String,
        enableUdp: Bool,
        mtu: Int
    ) -> String {
        let udpMode = enableUdp ? "udp" : "tcp"
        var lines: [String] = [
            "tunnel:",
            "  mtu: \(mtu)",
            "socks5:",
            "  port: \(port)",
            "  address: '\(host)'",
            "  udp: '\(udpMode)'"
        ]
        if !user.isEmpty {
            let safeUser = user.replacingOccurrences(of: "'", with: "''")
            let safePass = pass.replacingOccurrences(of: "'", with: "''")
            lines.append("  username: '\(safeUser)'")
            lines.append("  password: '\(safePass)'")
        }
        // Conservative buffer sizes so iPhone 7 Plus (iOS 15.8.8) never hits 50MB NE jetsam limit
        lines.append(contentsOf: [
            "misc:",
            "  task-stack-size: 20480",
            "  tcp-buffer-size: 8192",
            "  connect-timeout: 5000",
            "  read-write-timeout: 60000",
            "  log-level: error"
        ])
        return lines.joined(separator: "\n")
    }

    private func startTrafficFlushTimer() {
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
        timer.schedule(deadline: .now() + 10, repeating: 10)
        timer.setEventHandler { [weak self] in
            self?.flushTrafficDelta()
        }
        timer.resume()
        flushTimer = timer
    }

    private func flushTrafficDelta() {
        let st = Socks5Tunnel.stats
        let curUp = UInt64(max(0, st.up.bytes))
        let curDown = UInt64(max(0, st.down.bytes))
        let dUp = curUp >= flushedUp ? (curUp - flushedUp) : 0
        let dDown = curDown >= flushedDown ? (curDown - flushedDown) : 0
        if dUp > 0 || dDown > 0 {
            SharedStore.addLifetimeTraffic(deltaUp: dUp, deltaDown: dDown)
            flushedUp = curUp
            flushedDown = curDown
        }
    }
}

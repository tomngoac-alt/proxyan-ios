import Foundation
import NetworkExtension
import Tun2SocksKit

final class PacketTunnelProvider: NEPacketTunnelProvider {

    private var activeConfig: ProxyConfigModel = ProxyConfigModel()
    private var flushedUp: UInt64 = 0
    private var flushedDown: UInt64 = 0
    private var connectedAtEpoch: TimeInterval = 0
    private var flushTimer: DispatchSourceTimer?

    override func startTunnel(options: [String: NSObject]?, completionHandler: @escaping (Error?) -> Void) {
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
        self.flushedUp = 0
        self.flushedDown = 0
        self.connectedAtEpoch = Date().timeIntervalSince1970

        let host = cfg.host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !host.isEmpty, (1...65535).contains(cfg.port) else {
            let err = NSError(
                domain: "com.example.proxyan.ios",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Địa chỉ IP hoặc Port không hợp lệ"]
            )
            SharedStore.appendLog("LỖI: IP/Port không hợp lệ")
            completionHandler(err)
            return
        }

        let settings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: host)
        settings.mtu = NSNumber(value: max(1280, min(cfg.mtu, 9000)))

        switch cfg.mode {
        case .socks5Full:
            let ipv4 = NEIPv4Settings(addresses: ["198.18.0.1"], subnetMasks: ["255.255.255.0"])
            ipv4.includedRoutes = [NEIPv4Route.default()]

            // Dynamically exclude Proxyan host + active Wi-Fi hotspot subnet + optional private LAN
            var excluded: [NEIPv4Route] = [
                NEIPv4Route(destinationAddress: "127.0.0.0", subnetMask: "255.0.0.0")
            ]
            if isIPv4Literal(host) {
                excluded.append(NEIPv4Route(destinationAddress: host, subnetMask: "255.255.255.255"))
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

            let dnsList = cfg.dnsServer
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            let dns = NEDNSSettings(servers: dnsList.isEmpty ? ["1.1.1.1", "8.8.8.8"] : dnsList)
            dns.matchDomains = [""]
            settings.dnsSettings = dns

        case .httpProxy:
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
        }

        setTunnelNetworkSettings(settings) { [weak self] error in
            guard let self = self else { return }
            if let error = error {
                SharedStore.appendLog("LỖI cấu hình TUN: \(error.localizedDescription)")
                completionHandler(error)
                return
            }

            if cfg.mode == .socks5Full {
                let yaml = self.buildHevSocks5Yaml(cfg: cfg)
                Socks5Tunnel.run(withConfig: .string(content: yaml)) { code in
                    SharedStore.appendLog("Tun2Socks dừng (code \(code))")
                }
                self.startTrafficFlushTimer()
                SharedStore.appendLog("KẾT NỐI SOCKS5 Full-Tunnel → \(host):\(cfg.port) (UDP: \(cfg.enableUdp ? "Bật" : "Tắt"))")
            } else {
                SharedStore.appendLog("KẾT NỐI HTTP Proxy → \(host):\(cfg.port)")
            }

            completionHandler(nil)
        }
    }

    override func stopTunnel(with reason: NEProviderStopReason, completionHandler: @escaping () -> Void) {
        flushTimer?.cancel()
        flushTimer = nil
        if activeConfig.mode == .socks5Full {
            flushTrafficDelta()
            Socks5Tunnel.quit()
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
            let st = activeConfig.mode == .socks5Full ? Socks5Tunnel.stats : nil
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

    private func buildHevSocks5Yaml(cfg: ProxyConfigModel) -> String {
        let udpMode = cfg.enableUdp ? "udp" : "tcp"
        var lines: [String] = [
            "tunnel:",
            "  mtu: \(max(1280, min(cfg.mtu, 9000)))",
            "socks5:",
            "  port: \(cfg.port)",
            "  address: '\(cfg.host.trimmingCharacters(in: .whitespacesAndNewlines))'",
            "  udp: '\(udpMode)'"
        ]
        if !cfg.username.isEmpty {
            let safeUser = cfg.username.replacingOccurrences(of: "'", with: "''")
            let safePass = cfg.password.replacingOccurrences(of: "'", with: "''")
            lines.append("  username: '\(safeUser)'")
            lines.append("  password: '\(safePass)'")
        }
        lines.append(contentsOf: [
            "misc:",
            "  task-stack-size: 24576",
            "  tcp-buffer-size: 65536",
            "  connect-timeout: 5000",
            "  read-write-timeout: 90000",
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

    private func isIPv4Literal(_ str: String) -> Bool {
        var addr = in_addr()
        return str.withCString { inet_pton(AF_INET, $0, &addr) == 1 }
    }
}

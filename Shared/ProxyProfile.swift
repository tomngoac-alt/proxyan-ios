import Darwin
import Foundation

public enum ProxyProtocol: String, Codable, CaseIterable, Identifiable {
    case vless = "vless"
    case vmess = "vmess"
    case trojan = "trojan"
    case shadowsocks = "ss"
    case socks5 = "socks5"
    case http = "http"

    public var id: String { rawValue }

    public var badge: String {
        switch self {
        case .vless: return "VLESS"
        case .vmess: return "VMESS"
        case .trojan: return "TROJAN"
        case .shadowsocks: return "SS"
        case .socks5: return "S5"
        case .http: return "HTTP"
        }
    }

    public var displayName: String {
        switch self {
        case .vless: return "VLESS (Xray)"
        case .vmess: return "VMess (Xray)"
        case .trojan: return "Trojan (Xray)"
        case .shadowsocks: return "Shadowsocks"
        case .socks5: return "SOCKS5 (Proxyan)"
        case .http: return "HTTP (Nhẹ)"
        }
    }

    public var usesXrayCore: Bool {
        switch self {
        case .vless, .vmess, .trojan, .shadowsocks:
            return true
        case .socks5, .http:
            return false
        }
    }
}

public struct ProxyConfigModel: Codable, Equatable {
    public var protocolType: ProxyProtocol
    public var rawUri: String
    public var host: String
    public var port: Int
    public var username: String
    public var password: String
    public var dnsServer: String
    public var enableUdp: Bool
    public var bypassLan: Bool
    public var onDemandKeepAlive: Bool
    public var bypassDomains: String
    public var mtu: Int

    public init(
        protocolType: ProxyProtocol = .socks5,
        rawUri: String = "",
        host: String = "192.168.43.1",
        port: Int = 1080,
        username: String = "",
        password: String = "",
        dnsServer: String = "1.1.1.1, 8.8.8.8",
        enableUdp: Bool = true,
        bypassLan: Bool = true,
        onDemandKeepAlive: Bool = false,
        bypassDomains: String = "captive.apple.com, *.local",
        mtu: Int = 1500
    ) {
        self.protocolType = protocolType
        self.rawUri = rawUri
        self.host = host
        self.port = port
        self.username = username
        self.password = password
        self.dnsServer = dnsServer
        self.enableUdp = enableUdp
        self.bypassLan = bypassLan
        self.onDemandKeepAlive = onDemandKeepAlive
        self.bypassDomains = bypassDomains
        self.mtu = mtu
    }

    public func toShareLink(name: String? = nil) -> String {
        if protocolType.usesXrayCore, !rawUri.isEmpty {
            return rawUri
        }
        let scheme = (protocolType == .http) ? "http" : "socks5"
        var auth = ""
        if !username.isEmpty {
            let u = username.addingPercentEncoding(withAllowedCharacters: .urlUserAllowed) ?? username
            let p = password.addingPercentEncoding(withAllowedCharacters: .urlPasswordAllowed) ?? password
            auth = password.isEmpty ? "\(u)@" : "\(u):\(p)@"
        }
        var tag = ""
        if let name = name, !name.isEmpty {
            let enc = name.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed) ?? name
            tag = "#\(enc)"
        }
        return "\(scheme)://\(auth)\(host):\(port)\(tag)"
    }
}

public struct SavedProxyProfile: Codable, Identifiable, Equatable {
    public var id: UUID
    public var name: String
    public var config: ProxyConfigModel

    public init(id: UUID = UUID(), name: String, config: ProxyConfigModel) {
        self.id = id
        self.name = name
        self.config = config
    }
}

public struct TunnelStatsPayload: Codable {
    public var bytesUp: UInt64
    public var bytesDown: UInt64
    public var packetsUp: UInt64
    public var packetsDown: UInt64
    public var connectedAtEpoch: TimeInterval

    public init(
        bytesUp: UInt64 = 0,
        bytesDown: UInt64 = 0,
        packetsUp: UInt64 = 0,
        packetsDown: UInt64 = 0,
        connectedAtEpoch: TimeInterval = 0
    ) {
        self.bytesUp = bytesUp
        self.bytesDown = bytesDown
        self.packetsUp = packetsUp
        self.packetsDown = packetsDown
        self.connectedAtEpoch = connectedAtEpoch
    }
}

public struct WifiSubnetInfo {
    public let deviceIp: String
    public let netmask: String
    public let networkAddress: String
    public let suggestedGatewayIp: String
}

public enum NetworkDiagnostics {
    public static func detectWifiSubnet() -> WifiSubnetInfo? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }

        var ptr: UnsafeMutablePointer<ifaddrs>? = firstAddr
        while let current = ptr {
            defer { ptr = current.pointee.ifa_next }
            let flags = Int32(current.pointee.ifa_flags)
            guard (flags & IFF_UP) != 0, (flags & IFF_LOOPBACK) == 0 else { continue }
            guard let addr = current.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) else { continue }

            let name = String(cString: current.pointee.ifa_name)
            guard name == "en0" || name == "en1" || name.hasPrefix("en") else { continue }

            let sin = addr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee }
            let ipHostOrder = UInt32(bigEndian: sin.sin_addr.s_addr)
            if (ipHostOrder & 0xFFFF0000) == 0xA9FE0000 { continue }

            var maskHostOrder: UInt32 = 0xFFFFFF00
            if let netmaskPtr = current.pointee.ifa_netmask, netmaskPtr.pointee.sa_family == UInt8(AF_INET) {
                let maskSin = netmaskPtr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee }
                if maskSin.sin_addr.s_addr != 0 {
                    maskHostOrder = UInt32(bigEndian: maskSin.sin_addr.s_addr)
                }
            }

            let networkOrder = ipHostOrder & maskHostOrder
            let gatewayOrder = networkOrder | 1

            return WifiSubnetInfo(
                deviceIp: ipv4String(fromHostOrder: ipHostOrder),
                netmask: ipv4String(fromHostOrder: maskHostOrder),
                networkAddress: ipv4String(fromHostOrder: networkOrder),
                suggestedGatewayIp: ipv4String(fromHostOrder: gatewayOrder)
            )
        }
        return nil
    }

    /// Resolves a hostname to IPv4 addresses (used to exclude VPN server IP from TUN routes).
    public static func resolveIPv4Addresses(for host: String) -> [String] {
        let trimmed = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        var testAddr = in_addr()
        if trimmed.withCString({ inet_pton(AF_INET, $0, &testAddr) == 1 }) {
            return [trimmed]
        }

        var hints = addrinfo()
        hints.ai_family = AF_INET
        hints.ai_socktype = SOCK_STREAM
        var res: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(trimmed, nil, &hints, &res) == 0, let first = res else { return [] }
        defer { freeaddrinfo(res) }

        var ips: [String] = []
        var ptr: UnsafeMutablePointer<addrinfo>? = first
        while let cur = ptr {
            if let sa = cur.pointee.ai_addr, sa.pointee.sa_family == UInt8(AF_INET) {
                var sin = sa.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee }
                var buf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
                if inet_ntop(AF_INET, &sin.sin_addr, &buf, socklen_t(INET_ADDRSTRLEN)) != nil {
                    let ip = String(cString: buf)
                    if !ips.contains(ip) { ips.append(ip) }
                }
            }
            ptr = cur.pointee.ai_next
        }
        return ips
    }

    private static func ipv4String(fromHostOrder val: UInt32) -> String {
        let b1 = (val >> 24) & 0xFF
        let b2 = (val >> 16) & 0xFF
        let b3 = (val >> 8) & 0xFF
        let b4 = val & 0xFF
        return "\(b1).\(b2).\(b3).\(b4)"
    }

    /// Parses ANY Shadowrocket / v2RayTun / Happ URI:
    /// `vmess://`, `vless://`, `trojan://`, `ss://`, `socks5://`, `socks://`, `http://`, `https://`, or `ip:port`.
    public static func parseAnyProxyUri(_ raw: String) -> (name: String?, config: ProxyConfigModel)? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let lower = trimmed.lowercased()

        // 1. VMess (base64 JSON)
        if lower.hasPrefix("vmess://") {
            let b64Part = String(trimmed.dropFirst("vmess://".count))
            if let decodedData = decodeBase64Flexible(b64Part),
               let json = try? JSONSerialization.jsonObject(with: decodedData) as? [String: Any] {
                let host = (json["add"] as? String) ?? ""
                let port: Int = {
                    if let p = json["port"] as? Int { return p }
                    if let s = json["port"] as? String, let p = Int(s) { return p }
                    return 443
                }()
                let ps = (json["ps"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !host.isEmpty, (1...65535).contains(port) else { return nil }
                let cfg = ProxyConfigModel(protocolType: .vmess, rawUri: trimmed, host: host, port: port)
                return (ps?.isEmpty == false ? ps : "VMess \(host):\(port)", cfg)
            }
            // Fallback for URI-style vmess://
            if let comp = URLComponents(string: trimmed), let host = comp.host, !host.isEmpty {
                let port = comp.port ?? 443
                let label = comp.fragment?.removingPercentEncoding
                let cfg = ProxyConfigModel(protocolType: .vmess, rawUri: trimmed, host: host, port: port)
                return (label, cfg)
            }
            return nil
        }

        // 2. VLESS
        if lower.hasPrefix("vless://") {
            guard let comp = URLComponents(string: trimmed), let host = comp.host, !host.isEmpty else { return nil }
            let port = comp.port ?? 443
            let label = comp.fragment?.removingPercentEncoding
            let cfg = ProxyConfigModel(protocolType: .vless, rawUri: trimmed, host: host, port: port)
            return (label, cfg)
        }

        // 3. Trojan
        if lower.hasPrefix("trojan://") {
            guard let comp = URLComponents(string: trimmed), let host = comp.host, !host.isEmpty else { return nil }
            let port = comp.port ?? 443
            let label = comp.fragment?.removingPercentEncoding
            let cfg = ProxyConfigModel(protocolType: .trojan, rawUri: trimmed, host: host, port: port)
            return (label, cfg)
        }

        // 4. Shadowsocks (SIP002 or legacy base64)
        if lower.hasPrefix("ss://") {
            let bodyAndFrag = String(trimmed.dropFirst("ss://".count))
            let parts = bodyAndFrag.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
            let mainPart = String(parts[0])
            let label = parts.count > 1 ? String(parts[1]).removingPercentEncoding : nil

            if mainPart.contains("@") {
                if let comp = URLComponents(string: "ss://\(mainPart)"), let host = comp.host, !host.isEmpty {
                    let port = comp.port ?? 8388
                    let cfg = ProxyConfigModel(protocolType: .shadowsocks, rawUri: trimmed, host: host, port: port)
                    return (label, cfg)
                }
            } else if let decoded = decodeBase64Flexible(mainPart), let s = String(data: decoded, encoding: .utf8),
                      let comp = URLComponents(string: "ss://\(s)"), let host = comp.host, !host.isEmpty {
                let port = comp.port ?? 8388
                let cfg = ProxyConfigModel(protocolType: .shadowsocks, rawUri: trimmed, host: host, port: port)
                return (label, cfg)
            }
            return nil
        }

        // 5. SOCKS5 / HTTP / plain ip:port
        let withScheme = trimmed.contains("://") ? trimmed : "socks5://\(trimmed)"
        guard let comp = URLComponents(string: withScheme), let host = comp.host, !host.isEmpty else {
            return nil
        }
        let scheme = (comp.scheme ?? "socks5").lowercased()
        let proto: ProxyProtocol = scheme.hasPrefix("http") ? .http : .socks5
        let port = comp.port ?? (proto == .http ? 8080 : 1080)
        guard (1...65535).contains(port) else { return nil }

        let cfg = ProxyConfigModel(
            protocolType: proto,
            rawUri: "",
            host: host,
            port: port,
            username: comp.user?.removingPercentEncoding ?? "",
            password: comp.password?.removingPercentEncoding ?? "",
            enableUdp: proto == .socks5
        )
        let label = comp.fragment?.removingPercentEncoding
        return (label, cfg)
    }

    public static func decodeBase64Flexible(_ str: String) -> Data? {
        var s = str
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
            .replacingOccurrences(of: "\n", with: "")
            .replacingOccurrences(of: "\r", with: "")
        let rem = s.count % 4
        if rem > 0 {
            s += String(repeating: "=", count: 4 - rem)
        }
        return Data(base64Encoded: s, options: .ignoreUnknownCharacters)
    }
}

public enum SharedStore {
    public static let appGroupId = "group.com.proxyan.client"
    public static let tunnelBundleId = "com.proxyan.client.PacketTunnel"

    private static let keyConfig = "proxyan_ios_config_v4"
    private static let keyProfiles = "proxyan_ios_profiles_v4"
    private static let keySubUrl = "proxyan_ios_sub_url"
    private static let keyLifetimeUp = "proxyan_ios_lifetime_up"
    private static let keyLifetimeDown = "proxyan_ios_lifetime_down"
    private static let logFileName = "proxyan_ios.log"

    public static var defaults: UserDefaults {
        UserDefaults(suiteName: appGroupId) ?? .standard
    }

    public static func loadConfig() -> ProxyConfigModel {
        guard let data = defaults.data(forKey: keyConfig),
              let cfg = try? JSONDecoder().decode(ProxyConfigModel.self, from: data) else {
            return ProxyConfigModel()
        }
        return cfg
    }

    public static func saveConfig(_ cfg: ProxyConfigModel) {
        if let data = try? JSONEncoder().encode(cfg) {
            defaults.set(data, forKey: keyConfig)
            defaults.synchronize()
        }
    }

    public static var savedSubUrl: String {
        get { defaults.string(forKey: keySubUrl) ?? "" }
        set { defaults.set(newValue, forKey: keySubUrl) }
    }

    public static func loadProfiles() -> [SavedProxyProfile] {
        if let data = defaults.data(forKey: keyProfiles),
           let list = try? JSONDecoder().decode([SavedProxyProfile].self, from: data),
           !list.isEmpty {
            return list
        }
        let gw = NetworkDiagnostics.detectWifiSubnet()?.suggestedGatewayIp ?? "192.168.43.1"
        let defaultsList = [
            SavedProxyProfile(
                name: "Proxyan SOCKS5 (Android)",
                config: ProxyConfigModel(protocolType: .socks5, host: gw, port: 1080)
            ),
            SavedProxyProfile(
                name: "Proxyan HTTP (Siêu nhẹ)",
                config: ProxyConfigModel(protocolType: .http, host: gw, port: 8080, enableUdp: false)
            )
        ]
        saveProfiles(defaultsList)
        return defaultsList
    }

    public static func saveProfiles(_ profiles: [SavedProxyProfile]) {
        if let data = try? JSONEncoder().encode(profiles) {
            defaults.set(data, forKey: keyProfiles)
        }
    }

    public static var lifetimeUp: UInt64 {
        UInt64(max(0, defaults.object(forKey: keyLifetimeUp) as? Int64 ?? 0))
    }

    public static var lifetimeDown: UInt64 {
        UInt64(max(0, defaults.object(forKey: keyLifetimeDown) as? Int64 ?? 0))
    }

    public static func addLifetimeTraffic(deltaUp: UInt64, deltaDown: UInt64) {
        guard deltaUp > 0 || deltaDown > 0 else { return }
        let newUp = lifetimeUp &+ deltaUp
        let newDown = lifetimeDown &+ deltaDown
        defaults.set(Int64(bitPattern: newUp), forKey: keyLifetimeUp)
        defaults.set(Int64(bitPattern: newDown), forKey: keyLifetimeDown)
    }

    public static func resetLifetimeTraffic() {
        defaults.set(Int64(0), forKey: keyLifetimeUp)
        defaults.set(Int64(0), forKey: keyLifetimeDown)
    }

    private static var logFileURL: URL? {
        if let groupUrl = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupId) {
            return groupUrl.appendingPathComponent(logFileName)
        }
        return FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?
            .appendingPathComponent(logFileName)
    }

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "dd/MM HH:mm:ss"
        return f
    }()

    public static func appendLog(_ message: String) {
        guard let url = logFileURL else { return }
        let line = "[\(dateFormatter.string(from: Date()))] \(message)\n"
        guard let data = line.data(using: .utf8) else { return }

        if FileManager.default.fileExists(atPath: url.path) {
            if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
               let size = attrs[.size] as? UInt64, size > 64 * 1024 {
                if let existing = try? Data(contentsOf: url), existing.count > 32 * 1024 {
                    let sliced = existing.suffix(32 * 1024)
                    try? sliced.write(to: url, options: .atomic)
                }
            }
            if let handle = try? FileHandle(forWritingTo: url) {
                handle.seekToEndOfFile()
                handle.write(data)
                try? handle.close()
            }
        } else {
            try? data.write(to: url, options: .atomic)
        }
    }

    public static func readLogs(maxLines: Int = 120) -> String {
        guard let url = logFileURL,
              let content = try? String(contentsOf: url, encoding: .utf8),
              !content.isEmpty else {
            return "Chưa có nhật ký kết nối."
        }
        let lines = content.split(separator: "\n", omittingEmptySubsequences: true)
        let tail = lines.suffix(maxLines)
        return tail.joined(separator: "\n")
    }

    public static func clearLogs() {
        guard let url = logFileURL else { return }
        try? "".write(to: url, atomically: true, encoding: .utf8)
    }

    public static func formatBytes(_ bytes: UInt64) -> String {
        if bytes < 1024 { return "\(bytes) B" }
        let kb = Double(bytes) / 1024.0
        if kb < 1024.0 { return String(format: "%.1f KB", kb) }
        let mb = kb / 1024.0
        if mb < 1024.0 { return String(format: "%.2f MB", mb) }
        let gb = mb / 1024.0
        return String(format: "%.2f GB", gb)
    }

    public static func formatDuration(_ seconds: Int) -> String {
        let s = max(0, seconds)
        let h = s / 3600
        let m = (s % 3600) / 60
        let sec = s % 60
        return String(format: "%02d:%02d:%02d", h, m, sec)
    }

    public static func currentRamMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size) / 4
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return 0 }
        return Double(info.phys_footprint) / (1024.0 * 1024.0)
    }
}

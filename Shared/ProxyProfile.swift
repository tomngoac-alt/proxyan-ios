import Darwin
import Foundation

public enum ProxyProtocol: String, Codable, CaseIterable, Identifiable {
    case vless = "vless"
    case vmess = "vmess"
    case trojan = "trojan"
    case shadowsocks = "ss"
    case hysteria2 = "hy2"
    case wireguard = "wg"
    case socks5 = "socks5"
    case http = "http"

    public var id: String { rawValue }

    public var badge: String {
        switch self {
        case .vless: return "VLESS"
        case .vmess: return "VMESS"
        case .trojan: return "TROJAN"
        case .shadowsocks: return "SS"
        case .hysteria2: return "HY2"
        case .wireguard: return "WG"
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
        case .hysteria2: return "Hysteria2 (Xray)"
        case .wireguard: return "WireGuard (Xray)"
        case .socks5: return "SOCKS5 (Proxyan)"
        case .http: return "HTTP (Nhẹ)"
        }
    }

    public var usesXrayCore: Bool {
        switch self {
        case .vless, .vmess, .trojan, .shadowsocks, .hysteria2, .wireguard:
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
    public var blockAds: Bool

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
        mtu: Int = 1500,
        blockAds: Bool = true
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
        self.blockAds = blockAds
    }

    private enum CodingKeys: String, CodingKey {
        case protocolType, rawUri, host, port, username, password, dnsServer
        case enableUdp, bypassLan, onDemandKeepAlive, bypassDomains, mtu, blockAds
    }

    /// Backward-compatible decoder so v4.1 saved profiles/configs upgrade seamlessly to v5.0
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        protocolType = try c.decodeIfPresent(ProxyProtocol.self, forKey: .protocolType) ?? .socks5
        rawUri = try c.decodeIfPresent(String.self, forKey: .rawUri) ?? ""
        host = try c.decodeIfPresent(String.self, forKey: .host) ?? "192.168.43.1"
        port = try c.decodeIfPresent(Int.self, forKey: .port) ?? 1080
        username = try c.decodeIfPresent(String.self, forKey: .username) ?? ""
        password = try c.decodeIfPresent(String.self, forKey: .password) ?? ""
        dnsServer = try c.decodeIfPresent(String.self, forKey: .dnsServer) ?? "1.1.1.1, 8.8.8.8"
        enableUdp = try c.decodeIfPresent(Bool.self, forKey: .enableUdp) ?? true
        bypassLan = try c.decodeIfPresent(Bool.self, forKey: .bypassLan) ?? true
        onDemandKeepAlive = try c.decodeIfPresent(Bool.self, forKey: .onDemandKeepAlive) ?? false
        bypassDomains = try c.decodeIfPresent(String.self, forKey: .bypassDomains) ?? "captive.apple.com, *.local"
        mtu = try c.decodeIfPresent(Int.self, forKey: .mtu) ?? 1500
        blockAds = try c.decodeIfPresent(Bool.self, forKey: .blockAds) ?? true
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
    public var statsSupported: Bool
    public var tunnelRamMB: Double

    public init(
        bytesUp: UInt64 = 0,
        bytesDown: UInt64 = 0,
        packetsUp: UInt64 = 0,
        packetsDown: UInt64 = 0,
        connectedAtEpoch: TimeInterval = 0,
        statsSupported: Bool = true,
        tunnelRamMB: Double = 0
    ) {
        self.bytesUp = bytesUp
        self.bytesDown = bytesDown
        self.packetsUp = packetsUp
        self.packetsDown = packetsDown
        self.connectedAtEpoch = connectedAtEpoch
        self.statsSupported = statsSupported
        self.tunnelRamMB = tunnelRamMB
    }
}

public struct WifiSubnetInfo {
    public let deviceIp: String
    public let netmask: String
    public let networkAddress: String
    public let suggestedGatewayIp: String
}

public struct SubscriptionQuota: Codable, Equatable {
    public let upload: UInt64?
    public let download: UInt64?
    public let total: UInt64?
    public let expireEpoch: TimeInterval?

    public init(upload: UInt64?, download: UInt64?, total: UInt64?, expireEpoch: TimeInterval?) {
        self.upload = upload
        self.download = download
        self.total = total
        self.expireEpoch = expireEpoch
    }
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
            if (ipHostOrder & 0xFF000000) == 0x7F000000 { continue }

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

    /// Resolves a hostname to both IPv4 and IPv6 addresses (used to exclude VPN server IPs from TUN routes).
    public static func resolveIPAddresses(for host: String) -> (ipv4: [String], ipv6: [String]) {
        let trimmed = host.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        guard !trimmed.isEmpty else { return ([], []) }

        var v4Addr = in_addr()
        if trimmed.withCString({ inet_pton(AF_INET, $0, &v4Addr) == 1 }) {
            return ([trimmed], [])
        }
        var v6Addr = in6_addr()
        if trimmed.withCString({ inet_pton(AF_INET6, $0, &v6Addr) == 1 }) {
            return ([], [trimmed])
        }

        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = SOCK_STREAM
        var res: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(trimmed, nil, &hints, &res) == 0, let first = res else { return ([], []) }
        defer { freeaddrinfo(res) }

        var ipv4s: [String] = []
        var ipv6s: [String] = []
        var ptr: UnsafeMutablePointer<addrinfo>? = first
        while let cur = ptr {
            if let sa = cur.pointee.ai_addr {
                if sa.pointee.sa_family == UInt8(AF_INET) {
                    var sin = sa.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee }
                    var buf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
                    if inet_ntop(AF_INET, &sin.sin_addr, &buf, socklen_t(INET_ADDRSTRLEN)) != nil {
                        let ip = String(cString: buf)
                        if !ipv4s.contains(ip) { ipv4s.append(ip) }
                    }
                } else if sa.pointee.sa_family == UInt8(AF_INET6) {
                    var sin6 = sa.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { $0.pointee }
                    var buf = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
                    if inet_ntop(AF_INET6, &sin6.sin6_addr, &buf, socklen_t(INET6_ADDRSTRLEN)) != nil {
                        let ip = String(cString: buf)
                        if !ipv6s.contains(ip) { ipv6s.append(ip) }
                    }
                }
            }
            ptr = cur.pointee.ai_next
        }
        return (ipv4s, ipv6s)
    }

    public static func resolveIPv4Addresses(for host: String) -> [String] {
        resolveIPAddresses(for: host).ipv4
    }

    private static func ipv4String(fromHostOrder val: UInt32) -> String {
        let b1 = (val >> 24) & 0xFF
        let b2 = (val >> 16) & 0xFF
        let b3 = (val >> 8) & 0xFF
        let b4 = val & 0xFF
        return "\(b1).\(b2).\(b3).\(b4)"
    }

    /// Detects if a pasted http(s) URL is likely a subscription URL rather than a proxy URI.
    public static func isLikelySubscriptionURL(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()
        guard lower.hasPrefix("http://") || lower.hasPrefix("https://") else { return false }
        guard !trimmed.contains("\n"), let comp = URLComponents(string: trimmed), let host = comp.host, !host.isEmpty else {
            return false
        }
        // Has userinfo (user:pass@host) -> single HTTP proxy URI
        if comp.user != nil { return false }
        // Has explicit proxy port other than 80/443 -> likely single HTTP proxy
        if let p = comp.port, p != 80 && p != 443 { return false }
        let path = comp.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if path.isEmpty && comp.query == nil { return false }
        if trimmed.contains("#") && path.isEmpty { return false }
        // Keywords strongly indicate subscription
        if lower.contains("sub") || lower.contains("token") || lower.contains("subscribe") || lower.contains("client") {
            return true
        }
        // Any https URL with a non-trivial path is almost always a subscription URL
        return lower.hasPrefix("https://") && !path.isEmpty
    }

    /// Parses ANY Shadowrocket / v2RayTun / Happ URI:
    /// `vmess://`, `vless://`, `trojan://`, `ss://`, `hy2://`, `hysteria2://`, `wg://`, `wireguard://`,
    /// `socks5://`, `socks://`, `http://`, `https://`, or `ip:port`.
    public static func parseAnyProxyUri(_ raw: String) -> (name: String?, config: ProxyConfigModel)? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let lower = trimmed.lowercased()

        func cleanHost(_ h: String) -> String {
            h.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        }

        // 1. VMess (base64 JSON or URI-style)
        if lower.hasPrefix("vmess://") {
            let b64Part = String(trimmed.dropFirst("vmess://".count))
            if let decodedData = decodeBase64Flexible(b64Part),
               let json = try? JSONSerialization.jsonObject(with: decodedData) as? [String: Any] {
                let host = cleanHost((json["add"] as? String) ?? "")
                let port: Int = {
                    if let p = json["port"] as? Int { return p }
                    if let s = json["port"] as? String, let p = Int(s.trimmingCharacters(in: .whitespaces)) { return p }
                    if let d = json["port"] as? Double { return Int(d) }
                    return 443
                }()
                let ps = (json["ps"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !host.isEmpty, (1...65535).contains(port) else { return nil }
                let cfg = ProxyConfigModel(protocolType: .vmess, rawUri: trimmed, host: host, port: port)
                return (ps?.isEmpty == false ? ps : "VMess \(host):\(port)", cfg)
            }
            if let comp = URLComponents(string: trimmed), let host = comp.host, !host.isEmpty {
                let port = comp.port ?? 443
                let label = comp.fragment?.removingPercentEncoding
                let cfg = ProxyConfigModel(protocolType: .vmess, rawUri: trimmed, host: cleanHost(host), port: port)
                return (label, cfg)
            }
            return nil
        }

        // 2. VLESS
        if lower.hasPrefix("vless://") {
            guard let comp = URLComponents(string: trimmed), let host = comp.host, !host.isEmpty else { return nil }
            let port = comp.port ?? 443
            guard (1...65535).contains(port) else { return nil }
            let label = comp.fragment?.removingPercentEncoding
            let cfg = ProxyConfigModel(protocolType: .vless, rawUri: trimmed, host: cleanHost(host), port: port)
            return (label, cfg)
        }

        // 3. Trojan
        if lower.hasPrefix("trojan://") {
            guard let comp = URLComponents(string: trimmed), let host = comp.host, !host.isEmpty else { return nil }
            let port = comp.port ?? 443
            guard (1...65535).contains(port) else { return nil }
            let label = comp.fragment?.removingPercentEncoding
            let cfg = ProxyConfigModel(protocolType: .trojan, rawUri: trimmed, host: cleanHost(host), port: port)
            return (label, cfg)
        }

        // 4. Hysteria2 / WireGuard (native Xray-core v26 outbounds via LibXray)
        if lower.hasPrefix("hysteria2://") || lower.hasPrefix("hy2://") {
            guard let comp = URLComponents(string: trimmed), let host = comp.host, !host.isEmpty else { return nil }
            let port = comp.port ?? 443
            guard (1...65535).contains(port) else { return nil }
            let label = comp.fragment?.removingPercentEncoding
            let cfg = ProxyConfigModel(protocolType: .hysteria2, rawUri: trimmed, host: cleanHost(host), port: port)
            return (label, cfg)
        }

        if lower.hasPrefix("wireguard://") || lower.hasPrefix("wg://") {
            let comp = URLComponents(string: trimmed)
            let host = cleanHost(comp?.host ?? "")
            let port = comp?.port ?? 2408
            guard !host.isEmpty, (1...65535).contains(port) else { return nil }
            let label = comp?.fragment?.removingPercentEncoding
            let cfg = ProxyConfigModel(protocolType: .wireguard, rawUri: trimmed, host: host, port: port)
            return (label, cfg)
        }

        // 5. Shadowsocks (SIP002 or legacy base64)
        if lower.hasPrefix("ss://") {
            let bodyAndFrag = String(trimmed.dropFirst("ss://".count))
            let parts = bodyAndFrag.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
            let mainPart = String(parts[0])
            let label = parts.count > 1 ? String(parts[1]).removingPercentEncoding : nil

            if mainPart.contains("@") {
                if let comp = URLComponents(string: "ss://\(mainPart)"), let host = comp.host, !host.isEmpty {
                    let port = comp.port ?? 8388
                    guard (1...65535).contains(port) else { return nil }
                    let cfg = ProxyConfigModel(protocolType: .shadowsocks, rawUri: trimmed, host: cleanHost(host), port: port)
                    return (label, cfg)
                }
            } else if let decoded = decodeBase64Flexible(mainPart), let s = String(data: decoded, encoding: .utf8),
                      let comp = URLComponents(string: "ss://\(s)"), let host = comp.host, !host.isEmpty {
                let port = comp.port ?? 8388
                guard (1...65535).contains(port) else { return nil }
                let cfg = ProxyConfigModel(protocolType: .shadowsocks, rawUri: trimmed, host: cleanHost(host), port: port)
                return (label, cfg)
            }
            return nil
        }

        // 6. SOCKS5 / HTTP / plain ip:port
        let withScheme = trimmed.contains("://") ? trimmed : "socks5://\(trimmed)"
        guard let comp = URLComponents(string: withScheme), let host = comp.host, !host.isEmpty else {
            return nil
        }
        let scheme = (comp.scheme ?? "socks5").lowercased()
        let proto: ProxyProtocol = (scheme == "socks" || scheme == "socks5" || scheme == "socks5h") ? .socks5 : .http
        let port = comp.port ?? (proto == .http ? 8080 : 1080)
        guard (1...65535).contains(port) else { return nil }

        let cfg = ProxyConfigModel(
            protocolType: proto,
            rawUri: "",
            host: cleanHost(host),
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
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "\t", with: "")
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
    private static let keySubQuota = "proxyan_ios_sub_quota"
    private static let keyLifetimeUp = "proxyan_ios_lifetime_up"
    private static let keyLifetimeDown = "proxyan_ios_lifetime_down"
    private static let logFileName = "proxyan_ios.log"

    private static let sharedDefaults: UserDefaults = {
        UserDefaults(suiteName: appGroupId) ?? .standard
    }()

    private static let ioLock = NSLock()
    private static let logLock = NSLock()

    public static var defaults: UserDefaults { sharedDefaults }

    public static func loadConfig() -> ProxyConfigModel {
        ioLock.lock()
        defer { ioLock.unlock() }
        guard let data = sharedDefaults.data(forKey: keyConfig),
              let cfg = try? JSONDecoder().decode(ProxyConfigModel.self, from: data) else {
            return ProxyConfigModel()
        }
        return cfg
    }

    public static func saveConfig(_ cfg: ProxyConfigModel) {
        guard let data = try? JSONEncoder().encode(cfg) else { return }
        ioLock.lock()
        sharedDefaults.set(data, forKey: keyConfig)
        ioLock.unlock()
    }

    public static var savedSubUrl: String {
        get {
            ioLock.lock()
            defer { ioLock.unlock() }
            return sharedDefaults.string(forKey: keySubUrl) ?? ""
        }
        set {
            ioLock.lock()
            sharedDefaults.set(newValue, forKey: keySubUrl)
            ioLock.unlock()
        }
    }

    public static var savedSubQuota: SubscriptionQuota? {
        get {
            ioLock.lock()
            defer { ioLock.unlock() }
            guard let data = sharedDefaults.data(forKey: keySubQuota) else { return nil }
            return try? JSONDecoder().decode(SubscriptionQuota.self, from: data)
        }
        set {
            ioLock.lock()
            if let val = newValue, let data = try? JSONEncoder().encode(val) {
                sharedDefaults.set(data, forKey: keySubQuota)
            } else {
                sharedDefaults.removeObject(forKey: keySubQuota)
            }
            ioLock.unlock()
        }
    }

    public static func loadProfiles() -> [SavedProxyProfile] {
        ioLock.lock()
        if let data = sharedDefaults.data(forKey: keyProfiles),
           let list = try? JSONDecoder().decode([SavedProxyProfile].self, from: data),
           !list.isEmpty {
            ioLock.unlock()
            return list
        }
        ioLock.unlock()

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
        guard let data = try? JSONEncoder().encode(profiles) else { return }
        ioLock.lock()
        sharedDefaults.set(data, forKey: keyProfiles)
        ioLock.unlock()
    }

    public static var lifetimeUp: UInt64 {
        ioLock.lock()
        defer { ioLock.unlock() }
        return UInt64(max(0, sharedDefaults.object(forKey: keyLifetimeUp) as? Int64 ?? 0))
    }

    public static var lifetimeDown: UInt64 {
        ioLock.lock()
        defer { ioLock.unlock() }
        return UInt64(max(0, sharedDefaults.object(forKey: keyLifetimeDown) as? Int64 ?? 0))
    }

    public static func addLifetimeTraffic(deltaUp: UInt64, deltaDown: UInt64) {
        guard deltaUp > 0 || deltaDown > 0 else { return }
        ioLock.lock()
        let oldUp = UInt64(max(0, sharedDefaults.object(forKey: keyLifetimeUp) as? Int64 ?? 0))
        let oldDown = UInt64(max(0, sharedDefaults.object(forKey: keyLifetimeDown) as? Int64 ?? 0))
        let newUp = oldUp &+ deltaUp
        let newDown = oldDown &+ deltaDown
        sharedDefaults.set(Int64(bitPattern: newUp), forKey: keyLifetimeUp)
        sharedDefaults.set(Int64(bitPattern: newDown), forKey: keyLifetimeDown)
        ioLock.unlock()
    }

    public static func resetLifetimeTraffic() {
        ioLock.lock()
        sharedDefaults.set(Int64(0), forKey: keyLifetimeUp)
        sharedDefaults.set(Int64(0), forKey: keyLifetimeDown)
        ioLock.unlock()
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
        logLock.lock()
        defer { logLock.unlock() }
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

    public static func readLogs(maxLines: Int = 80) -> String {
        logLock.lock()
        defer { logLock.unlock() }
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
        logLock.lock()
        defer { logLock.unlock() }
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
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return 0 }
        return Double(info.phys_footprint) / (1024.0 * 1024.0)
    }
}

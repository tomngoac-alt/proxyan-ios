import Darwin
import Foundation

public enum ProxyMode: String, Codable, CaseIterable, Identifiable {
    case socks5Full = "socks5"
    case httpProxy = "http"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .socks5Full: return "SOCKS5 (Toàn máy)"
        case .httpProxy: return "HTTP / HTTPS (Nhẹ)"
        }
    }
}

public struct ProxyConfigModel: Codable, Equatable {
    public var mode: ProxyMode
    public var host: String
    public var port: Int
    public var username: String
    public var password: String
    public var dnsServer: String
    public var enableUdp: Bool
    public var bypassLan: Bool
    public var onDemandKeepAlive: Bool
    public var bypassDomains: String
    public var bypassLan: Bool
    public var onDemandKeepAlive: Bool
    public var bypassDomains: String
    public var mtu: Int

    public init(
        mode: ProxyMode = .socks5Full,
        host: String = "192.168.43.1",
        port: Int = 1080,
        username: String = "",
        password: String = "",
        dnsServer: String = "1.1.1.1, 8.8.8.8",
        enableUdp: Bool = true,
        bypassLan: Bool = true,
        onDemandKeepAlive: Bool = false,
        bypassDomains: String = "captive.apple.com, *.local",
        bypassLan: Bool = true,
        onDemandKeepAlive: Bool = false,
        bypassDomains: String = "captive.apple.com, *.local",
        mtu: Int = 1500
    ) {
        self.mode = mode
        self.host = host
        self.port = port
        self.username = username
        self.password = password
        self.dnsServer = dnsServer
        self.enableUdp = enableUdp
        self.bypassLan = bypassLan
        self.onDemandKeepAlive = onDemandKeepAlive
        self.bypassDomains = bypassDomains
        self.bypassLan = bypassLan
        self.onDemandKeepAlive = onDemandKeepAlive
        self.bypassDomains = bypassDomains
        self.mtu = mtu
    }

    public func toUriString(name: String? = nil) -> String {
        let scheme = (mode == .httpProxy) ? "http" : "socks5"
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
    /// Detects active iPhone Wi-Fi (`en0`) IPv4 subnet and computes Android Hotspot gateway IP (e.g. `192.168.x.1`),
    /// working automatically even on Android 11+ randomized hotspot subnets.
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
            // Skip link-local 169.254.x.x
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

    private static func ipv4String(fromHostOrder val: UInt32) -> String {
        let b1 = (val >> 24) & 0xFF
        let b2 = (val >> 16) & 0xFF
        let b3 = (val >> 8) & 0xFF
        let b4 = val & 0xFF
        return "\(b1).\(b2).\(b3).\(b4)"
    }

    /// Parses clipboard strings like `socks5://user:pass@192.168.43.1:1080#MyProxy`,
    /// `http://192.168.43.1:8080`, or plain `192.168.43.1:1080`.
    public static func parseProxyUri(_ raw: String) -> (name: String?, config: ProxyConfigModel)? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let withScheme: String
        if trimmed.contains("://") {
            withScheme = trimmed
        } else {
            withScheme = "socks5://\(trimmed)"
        }

        guard let comp = URLComponents(string: withScheme),
              let host = comp.host, !host.isEmpty else {
            return nil
        }

        let scheme = (comp.scheme ?? "socks5").lowercased()
        let mode: ProxyMode = (scheme.hasPrefix("http")) ? .httpProxy : .socks5Full
        let defaultPort = (mode == .httpProxy) ? 8080 : 1080
        let port = comp.port ?? defaultPort
        guard (1...65535).contains(port) else { return nil }

        var cfg = ProxyConfigModel(
            mode: mode,
            host: host,
            port: port,
            username: comp.user?.removingPercentEncoding ?? "",
            password: comp.password?.removingPercentEncoding ?? ""
        )
        let label = comp.fragment?.removingPercentEncoding
        if mode == .httpProxy {
            cfg.enableUdp = false
        }
        return (label, cfg)
    }
}

public enum SharedStore {
    public static let appGroupId = "group.com.example.proxyan.ios"
    public static let tunnelBundleId = "com.example.proxyan.ios.PacketTunnel"

    private static let keyConfig = "proxyan_ios_config"
    private static let keyProfiles = "proxyan_ios_profiles_v2"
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

    public static func loadProfiles() -> [SavedProxyProfile] {
        if let data = defaults.data(forKey: keyProfiles),
           let list = try? JSONDecoder().decode([SavedProxyProfile].self, from: data),
           !list.isEmpty {
            return list
        }
        let gw = NetworkDiagnostics.detectWifiSubnet()?.suggestedGatewayIp ?? "192.168.43.1"
        let defaultsList = [
            SavedProxyProfile(
                name: "Proxyan SOCKS5 (Toàn máy)",
                config: ProxyConfigModel(mode: .socks5Full, host: gw, port: 1080)
            ),
            SavedProxyProfile(
                name: "Proxyan HTTP (Siêu nhẹ)",
                config: ProxyConfigModel(mode: .httpProxy, host: gw, port: 8080, enableUdp: false)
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

    public static func readLogs(maxLines: Int = 100) -> String {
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

import CryptoKit
import Darwin
import Foundation
import Security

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

public enum RoutingMode: String, Codable, CaseIterable, Identifiable {
    case global = "global"
    case bypassVN = "bypass_vn"

    public var id: String { rawValue }

    public var shortLabel: String {
        switch self {
        case .global: return "🌏 Toàn cục"
        case .bypassVN: return "🇻🇳 Bỏ qua VN"
        }
    }

    public var detailLabel: String {
        switch self {
        case .global:
            return "Toàn cục — Mọi lưu lượng quốc tế & trong nước đi qua VPN"
        case .bypassVN:
            return "Thông minh — Web .vn, Ngân hàng VN, Zalo, VNeID, MoMo đi trực tiếp"
        }
    }
}

public enum SpoofSniMode: String, Codable, CaseIterable, Identifiable {
    case tlsRecordSplit = "tls_split"
    case tlsOnly = "tls_only"
    case tlsAndHttpHost = "tls_ws_host"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .tlsRecordSplit:
            return "TLS SNI + Tách Record (Chuẩn iOS non-root)"
        case .tlsOnly:
            return "Chỉ ghi đè TLS SNI"
        case .tlsAndHttpHost:
            return "TLS SNI + HTTP/WS Host (4G Bug Host)"
        }
    }
}

public enum SmartAutoVpnMode: String, Codable, CaseIterable, Identifiable {
    case off = "off"
    case cellularOnly = "cellular_only"
    case exceptTrustedWifi = "except_trusted_wifi"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .off:
            return "Tắt (Bật/tắt thủ công hoặc luôn giữ On-Demand)"
        case .cellularOnly:
            return "📱 Tự bật khi ra 4G/5G • Tự tắt khi vào Wi-Fi"
        case .exceptTrustedWifi:
            return "🏠 Luôn bật, trừ các Wi-Fi tin cậy bên dưới"
        }
    }
}

public enum DnsPrivacyMode: String, Codable, CaseIterable, Identifiable {
    case auto = "auto"
    case doh = "doh"
    case doq = "doq"
    case plain = "plain"

    public var id: String { rawValue }

    public var shortLabel: String {
        switch self {
        case .auto: return "Tự động"
        case .doh: return "DoH (HTTPS 443)"
        case .doq: return "DoQ (QUIC/TLS 853)"
        case .plain: return "UDP/TCP thường"
        }
    }

    public var detailLabel: String {
        switch self {
        case .auto: return "IP phổ biến tự bọc DoH, còn lại giữ nguyên"
        case .doh: return "Mã hóa toàn bộ truy vấn DNS qua HTTPS (443) — khuyến nghị"
        case .doq: return "Mã hóa DNS qua QUIC + TLS 1.3 (UDP 853)"
        case .plain: return "DNS UDP/TCP truyền thống (nhanh, không mã hóa)"
        }
    }
}

public enum AdBlockLevel: String, Codable, CaseIterable, Identifiable {
    case off = "off"
    case basic = "basic"
    case aggressive = "aggressive"

    public var id: String { rawValue }

    public var shortLabel: String {
        switch self {
        case .off: return "Tắt"
        case .basic: return "Cơ bản"
        case .aggressive: return "Mạnh + Mã độc"
        }
    }

    public var detailLabel: String {
        switch self {
        case .off: return "Không chặn quảng cáo tự động"
        case .basic: return "Chặn quảng cáo & tracker phổ biến (Quốc tế + VN)"
        case .aggressive: return "Chặn mạnh: quảng cáo, tracker, telemetry, mã độc & lừa đảo"
        }
    }
}

public enum PerAppSplitMode: String, Codable, CaseIterable, Identifiable {
    case all = "all"
    case bypassSelected = "bypass_selected"
    case onlySelected = "only_selected"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .all: return "Tất cả ứng dụng qua VPN"
        case .bypassSelected: return "Bỏ qua các ứng dụng đã chọn (Đi thẳng)"
        case .onlySelected: return "Chỉ các ứng dụng đã chọn qua VPN"
        }
    }
}

public enum RulePreset: String, CaseIterable, Identifiable {
    case gaming = "gaming"
    case streaming = "streaming"
    case mobile4g = "mobile_4g"
    case privacy = "privacy"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .gaming: return "🎮 Gaming ping thấp"
        case .streaming: return "🎬 Xem phim / TikTok"
        case .mobile4g: return "📡 4G vượt bóp"
        case .privacy: return "🛡 Bảo mật tối đa"
        }
    }

    public var subtitle: String {
        switch self {
        case .gaming: return "Bỏ qua VN • Gaming Mode • UDP • Mux 4 • DNS DoH"
        case .streaming: return "Bỏ qua VN • AdBlock Cơ bản • Mux 8 • DoH • MTU 1500"
        case .mobile4g: return "Auto-DPI • Fragment Magic • Auto Spoof • UDP Noise"
        case .privacy: return "Toàn cục • DoH + FakeDNS • AdBlock Mạnh • Ẩn Log"
        }
    }

    public func apply(to cfg: inout ProxyConfigModel) {
        switch self {
        case .gaming:
            cfg.routingMode = .bypassVN
            cfg.enableUdp = true
            cfg.gamingMode = true
            cfg.smartSleep = false
            cfg.enableMux = true
            cfg.muxConcurrency = 4
            cfg.enableTlsFragment = false
            cfg.dnsPrivacyMode = .doh
            cfg.adBlockLevel = .basic
            cfg.blockAds = true
        case .streaming:
            cfg.routingMode = .bypassVN
            cfg.enableUdp = true
            cfg.gamingMode = false
            cfg.enableMux = true
            cfg.muxConcurrency = 8
            cfg.dnsPrivacyMode = .doh
            cfg.adBlockLevel = .basic
            cfg.blockAds = true
            cfg.mtu = 1500
        case .mobile4g:
            cfg.routingMode = .bypassVN
            cfg.autoDpiBypass = true
            cfg.autoSpoofSni = true
            cfg.enableTlsFragment = true
            cfg.fragmentPackets = "tlshello"
            cfg.fragmentLength = "50-100"
            cfg.fragmentInterval = "10-20"
            cfg.enableUdpNoise = true
            cfg.udpNoiseLength = "16-64"
            cfg.dnsPrivacyMode = .doh
        case .privacy:
            cfg.routingMode = .global
            cfg.dnsPrivacyMode = .doh
            cfg.enableFakeDns = true
            cfg.adBlockLevel = .aggressive
            cfg.blockAds = true
            cfg.hideLogSecrets = true
            cfg.autoDpiBypass = true
        }
    }
}

public struct TrafficRecord: Identifiable, Equatable {
    public let id: String
    public let time: String
    public let host: String
    public let port: String
    public let proto: String
    public let outboundTag: String

    public init(time: String, host: String, port: String, proto: String, outboundTag: String) {
        self.id = "\(time)|\(host)|\(port)|\(outboundTag)"
        self.time = time
        self.host = host
        self.port = port
        self.proto = proto
        self.outboundTag = outboundTag
    }
}

public struct MusicTrack: Codable, Identifiable, Equatable {
    public let id: String
    public let videoId: String
    public let title: String
    public let channel: String
    public let thumbnailUrl: String
    public let streamUrl: String
    public let isLiveRadio: Bool

    public init(
        id: String? = nil,
        videoId: String = "",
        title: String,
        channel: String,
        thumbnailUrl: String = "",
        streamUrl: String = "",
        isLiveRadio: Bool = false
    ) {
        self.id = id ?? (videoId.isEmpty ? streamUrl : videoId)
        self.videoId = videoId
        self.title = title
        self.channel = channel
        self.thumbnailUrl = thumbnailUrl
        self.streamUrl = streamUrl
        self.isLiveRadio = isLiveRadio
    }
}

public struct MusicPlaylist: Codable, Identifiable, Equatable {
    public let id: String
    public var name: String
    public var tracks: [MusicTrack]

    public init(id: String = UUID().uuidString, name: String, tracks: [MusicTrack] = []) {
        self.id = id
        self.name = name
        self.tracks = tracks
    }
}

public enum AppThemeMode: String, Codable, CaseIterable, Identifiable {
    case midnight = "midnight"
    case amoled = "amoled"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .midnight: return "🌌 Midnight (Mặc định)"
        case .amoled: return "🖤 AMOLED Đen thuần (Tiết kiệm pin)"
        }
    }
}

public struct LyricLine: Identifiable, Equatable {
    public let id: String
    public let timeSec: Double
    public let text: String

    public init(timeSec: Double, text: String) {
        self.id = String(format: "%.2f|%@", timeSec, text)
        self.timeSec = timeSec
        self.text = text
    }
}

public struct LyricsResult: Equatable {
    public let lines: [LyricLine]
    public let plainText: String
    public let isSynced: Bool
    public let sourceTrack: String

    public static func parseLrc(_ lrc: String, sourceTrack: String) -> LyricsResult {
        var parsed: [LyricLine] = []
        let pattern = #"\[(\d{1,2}):(\d{2})(?:\.(\d{1,3}))?\]\s*(.*)"#
        let rx = try? NSRegularExpression(pattern: pattern)
        for rawLine in lrc.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, let rx = rx else { continue }
            let ns = trimmed as NSString
            if let m = rx.firstMatch(in: trimmed, range: NSRange(location: 0, length: ns.length)),
               m.numberOfRanges >= 5 {
                let minVal = Double(ns.substring(with: m.range(at: 1))) ?? 0
                let secVal = Double(ns.substring(with: m.range(at: 2))) ?? 0
                var fracVal: Double = 0
                if m.range(at: 3).location != NSNotFound {
                    let fracStr = ns.substring(with: m.range(at: 3))
                    fracVal = (Double(fracStr) ?? 0) / (fracStr.count == 3 ? 1000.0 : (fracStr.count == 2 ? 100.0 : 10.0))
                }
                let text = ns.substring(with: m.range(at: 4)).trimmingCharacters(in: .whitespaces)
                if !text.isEmpty {
                    parsed.append(LyricLine(timeSec: minVal * 60.0 + secVal + fracVal, text: text))
                }
            }
        }
        parsed.sort { $0.timeSec < $1.timeSec }
        return LyricsResult(lines: parsed, plainText: parsed.map { $0.text }.joined(separator: "\n"), isSynced: !parsed.isEmpty, sourceTrack: sourceTrack)
    }
}

public struct CarrierProfileInfo: Equatable {
    public let carrierName: String
    public let recommendedSni: String
    public let recommendedBugHosts: [String]
    public let recommendedCleanIps: [String]
    public let tip: String
}

public enum CarrierProfileDetector {
    public static func detect(ispOrOperator raw: String) -> CarrierProfileInfo? {
        let s = raw.lowercased()
        guard !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        if s.contains("viettel") || s.contains("tv360") {
            return CarrierProfileInfo(
                carrierName: "Viettel",
                recommendedSni: "tv360.vn",
                recommendedBugHosts: ["tv360.vn", "vietteltelecom.vn", "www.speedtest.com", "m.tiktok.com"],
                recommendedCleanIps: ["104.18.22.45", "172.67.72.164", "162.159.36.1"],
                tip: "Viettel 4G thường qua tốt với SNI tv360.vn / vietteltelecom.vn hoặc Bug Host Speedtest."
            )
        }
        if s.contains("vnpt") || s.contains("vina") {
            return CarrierProfileInfo(
                carrierName: "VNPT / VinaPhone",
                recommendedSni: "vnpt.com.vn",
                recommendedBugHosts: ["vnpt.com.vn", "zingmp3.vn", "www.speedtest.com", "m.youtube.com"],
                recommendedCleanIps: ["104.16.132.229", "172.64.80.1", "1.1.1.1"],
                tip: "VNPT / VinaPhone ưu tiên SNI vnpt.com.vn hoặc zingmp3.vn, kèm bật Auto Spoof SNI."
            )
        }
        if s.contains("fpt") {
            return CarrierProfileInfo(
                carrierName: "FPT Telecom",
                recommendedSni: "fptplay.net",
                recommendedBugHosts: ["fptplay.net", "www.speedtest.com", "m.tiktok.com", "m.youtube.com"],
                recommendedCleanIps: ["104.17.112.188", "104.26.10.78", "1.1.1.1"],
                tip: "FPT ưu tiên SNI fptplay.net hoặc Speedtest; bật Fragment nếu bị chặn TLS."
            )
        }
        if s.contains("mobi") || s.contains("mobifone") {
            return CarrierProfileInfo(
                carrierName: "MobiFone",
                recommendedSni: "m.tiktok.com",
                recommendedBugHosts: ["m.tiktok.com", "m.youtube.com", "www.speedtest.com", "zalo.me"],
                recommendedCleanIps: ["104.18.38.120", "172.66.40.115", "1.0.0.1"],
                tip: "MobiFone thường chặn mạnh TLS — nên bật SNI m.tiktok.com + Tách Record."
            )
        }
        if s.contains("vietnamobile") || s.contains("wintel") {
            return CarrierProfileInfo(
                carrierName: "Vietnamobile",
                recommendedSni: "www.speedtest.com",
                recommendedBugHosts: ["www.speedtest.com", "m.tiktok.com", "m.youtube.com"],
                recommendedCleanIps: ["104.16.132.229", "162.159.36.1"],
                tip: "Vietnamobile ưu tiên Speedtest/YouTube kèm Fragment Magic Chuẩn."
            )
        }
        if s.contains("cmc") {
            return CarrierProfileInfo(
                carrierName: "CMC Telecom",
                recommendedSni: "m.youtube.com",
                recommendedBugHosts: ["m.youtube.com", "www.speedtest.com", "m.tiktok.com"],
                recommendedCleanIps: ["172.67.180.55", "188.114.96.3", "1.1.1.1"],
                tip: "CMC Telecom ưu tiên YouTube/Speedtest SNI."
            )
        }
        return nil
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
    public var routingMode: RoutingMode
    // Anti-DPI Firewall Fragment & Spoof SNI (Magic V2Ray style, Xray v26 finalmask)
    public var autoSpoofSni: Bool
    public var enableSpoofSni: Bool
    public var spoofSni: String
    public var spoofMode: SpoofSniMode
    public var verifyPeerCertByName: String
    public var enableTlsFragment: Bool
    public var fragmentPackets: String
    public var fragmentLength: String
    public var fragmentInterval: String
    public var fragmentMaxSplit: String
    public var blockedDomains: String
    public var autoRefreshSubsOnLaunch: Bool
    // v5.4: Per-node Spoof SNI, Auto-Failover Watchdog, and Android Hotspot/LAN Share parity
    public var nodeSpoofSni: String
    public var autoFailover: Bool
    public var enableLanShare: Bool
    public var lanShareSocksPort: Int
    public var lanShareHttpPort: Int
    // v5.5: Multiplex (mux/xudp), FinalMask UDP Noise, and Smart Wi-Fi/4G Auto-VPN
    public var enableMux: Bool
    public var muxConcurrency: Int
    public var enableUdpNoise: Bool
    public var udpNoiseLength: String
    public var smartAutoVpnMode: SmartAutoVpnMode
    public var trustedWifiSsids: String
    // v5.6: Context Automation, Carrier Auto-Profile, Auto-DPI, Schedule, DNS Privacy/DoH/DoT/FakeDNS, AdBlock Levels, App Lock/Log Privacy, Gaming & Smart Sleep
    public var wifiAutoOnSsids: String
    public var carrierAutoProfile: Bool
    public var autoDpiBypass: Bool
    public var scheduleEnabled: Bool
    public var scheduleStartMinute: Int
    public var scheduleEndMinute: Int
    public var dnsPrivacyMode: DnsPrivacyMode
    public var enableFakeDns: Bool
    public var adBlockLevel: AdBlockLevel
    public var allowDomains: String
    public var hideLogSecrets: Bool
    public var gamingMode: Bool
    public var smartSleep: Bool
    // v5.7: Per-App Split Tunneling, Proxy Chain (2-hop), Multi-Node Service Routing, Live Traffic Inspector
    public var perAppMode: PerAppSplitMode
    public var perAppPackages: String
    public var chainEnabled: Bool
    public var chainEntryProfileId: String
    public var serviceRoutingEnabled: Bool
    public var serviceAiProfileId: String
    public var serviceMediaProfileId: String
    public var serviceSocialProfileId: String
    public var enableTrafficInspector: Bool
    // v7.0: Compact Server List, Smart Latency Switch, Daily Data Limit Guard
    public var compactServerList: Bool
    public var smartLatencySwitch: Bool
    public var dailyDataLimitMB: Int
    public var autoStopOnDataLimit: Bool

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
        blockAds: Bool = true,
        routingMode: RoutingMode = .global,
        autoSpoofSni: Bool = false,
        enableSpoofSni: Bool = false,
        spoofSni: String = "",
        spoofMode: SpoofSniMode = .tlsRecordSplit,
        verifyPeerCertByName: String = "",
        enableTlsFragment: Bool = false,
        fragmentPackets: String = "tlshello",
        fragmentLength: String = "50-100",
        fragmentInterval: String = "10-20",
        fragmentMaxSplit: String = "",
        blockedDomains: String = "",
        autoRefreshSubsOnLaunch: Bool = true,
        nodeSpoofSni: String = "",
        autoFailover: Bool = false,
        enableLanShare: Bool = false,
        lanShareSocksPort: Int = 1080,
        lanShareHttpPort: Int = 8080,
        enableMux: Bool = false,
        muxConcurrency: Int = 8,
        enableUdpNoise: Bool = false,
        udpNoiseLength: String = "16-64",
        smartAutoVpnMode: SmartAutoVpnMode = .off,
        trustedWifiSsids: String = "",
        wifiAutoOnSsids: String = "",
        carrierAutoProfile: Bool = false,
        autoDpiBypass: Bool = false,
        scheduleEnabled: Bool = false,
        scheduleStartMinute: Int = 420,
        scheduleEndMinute: Int = 1380,
        dnsPrivacyMode: DnsPrivacyMode = .auto,
        enableFakeDns: Bool = false,
        adBlockLevel: AdBlockLevel = .basic,
        allowDomains: String = "",
        hideLogSecrets: Bool = false,
        gamingMode: Bool = false,
        smartSleep: Bool = false,
        perAppMode: PerAppSplitMode = .all,
        perAppPackages: String = "",
        chainEnabled: Bool = false,
        chainEntryProfileId: String = "",
        serviceRoutingEnabled: Bool = false,
        serviceAiProfileId: String = "",
        serviceMediaProfileId: String = "",
        serviceSocialProfileId: String = "",
        enableTrafficInspector: Bool = false,
        compactServerList: Bool = false,
        smartLatencySwitch: Bool = false,
        dailyDataLimitMB: Int = 0,
        autoStopOnDataLimit: Bool = false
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
        self.routingMode = routingMode
        self.autoSpoofSni = autoSpoofSni
        self.enableSpoofSni = enableSpoofSni
        self.spoofSni = spoofSni
        self.spoofMode = spoofMode
        self.verifyPeerCertByName = verifyPeerCertByName
        self.enableTlsFragment = enableTlsFragment
        self.fragmentPackets = fragmentPackets
        self.fragmentLength = fragmentLength
        self.fragmentInterval = fragmentInterval
        self.fragmentMaxSplit = fragmentMaxSplit
        self.blockedDomains = blockedDomains
        self.autoRefreshSubsOnLaunch = autoRefreshSubsOnLaunch
        self.nodeSpoofSni = nodeSpoofSni
        self.autoFailover = autoFailover
        self.enableLanShare = enableLanShare
        self.lanShareSocksPort = lanShareSocksPort
        self.lanShareHttpPort = lanShareHttpPort
        self.enableMux = enableMux
        self.muxConcurrency = muxConcurrency
        self.enableUdpNoise = enableUdpNoise
        self.udpNoiseLength = udpNoiseLength
        self.smartAutoVpnMode = smartAutoVpnMode
        self.trustedWifiSsids = trustedWifiSsids
        self.wifiAutoOnSsids = wifiAutoOnSsids
        self.carrierAutoProfile = carrierAutoProfile
        self.autoDpiBypass = autoDpiBypass
        self.scheduleEnabled = scheduleEnabled
        self.scheduleStartMinute = max(0, min(1439, scheduleStartMinute))
        self.scheduleEndMinute = max(0, min(1439, scheduleEndMinute))
        self.dnsPrivacyMode = dnsPrivacyMode
        self.enableFakeDns = enableFakeDns
        self.adBlockLevel = adBlockLevel
        self.allowDomains = allowDomains
        self.hideLogSecrets = hideLogSecrets
        self.gamingMode = gamingMode
        self.smartSleep = smartSleep
        self.perAppMode = perAppMode
        self.perAppPackages = perAppPackages
        self.chainEnabled = chainEnabled
        self.chainEntryProfileId = chainEntryProfileId
        self.serviceRoutingEnabled = serviceRoutingEnabled
        self.serviceAiProfileId = serviceAiProfileId
        self.serviceMediaProfileId = serviceMediaProfileId
        self.serviceSocialProfileId = serviceSocialProfileId
        self.enableTrafficInspector = enableTrafficInspector
        self.compactServerList = compactServerList
        self.smartLatencySwitch = smartLatencySwitch
        self.dailyDataLimitMB = max(0, dailyDataLimitMB)
        self.autoStopOnDataLimit = autoStopOnDataLimit
    }

    private enum CodingKeys: String, CodingKey {
        case protocolType, rawUri, host, port, username, password, dnsServer
        case enableUdp, bypassLan, onDemandKeepAlive, bypassDomains, mtu, blockAds, routingMode
        case autoSpoofSni, enableSpoofSni, spoofSni, spoofMode, verifyPeerCertByName
        case enableTlsFragment, fragmentPackets, fragmentLength, fragmentInterval, fragmentMaxSplit
        case blockedDomains, autoRefreshSubsOnLaunch
        case nodeSpoofSni, autoFailover, enableLanShare, lanShareSocksPort, lanShareHttpPort
        case enableMux, muxConcurrency, enableUdpNoise, udpNoiseLength, smartAutoVpnMode, trustedWifiSsids
        case wifiAutoOnSsids, carrierAutoProfile, autoDpiBypass, scheduleEnabled, scheduleStartMinute, scheduleEndMinute
        case dnsPrivacyMode, enableFakeDns, adBlockLevel, allowDomains, hideLogSecrets, gamingMode, smartSleep
        case perAppMode, perAppPackages, chainEnabled, chainEntryProfileId
        case serviceRoutingEnabled, serviceAiProfileId, serviceMediaProfileId, serviceSocialProfileId, enableTrafficInspector
        case compactServerList, smartLatencySwitch, dailyDataLimitMB, autoStopOnDataLimit
    }

    /// Backward-compatible decoder so v4.1-v5.5 saved profiles upgrade seamlessly to v5.6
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
        let decodedBlockAds = try c.decodeIfPresent(Bool.self, forKey: .blockAds) ?? true
        blockAds = decodedBlockAds
        routingMode = try c.decodeIfPresent(RoutingMode.self, forKey: .routingMode) ?? .global
        autoSpoofSni = try c.decodeIfPresent(Bool.self, forKey: .autoSpoofSni) ?? false
        let legacySpoof = try c.decodeIfPresent(String.self, forKey: .spoofSni) ?? ""
        spoofSni = legacySpoof
        enableSpoofSni = try c.decodeIfPresent(Bool.self, forKey: .enableSpoofSni) ?? (!legacySpoof.isEmpty)
        spoofMode = try c.decodeIfPresent(SpoofSniMode.self, forKey: .spoofMode) ?? .tlsRecordSplit
        verifyPeerCertByName = try c.decodeIfPresent(String.self, forKey: .verifyPeerCertByName) ?? ""
        enableTlsFragment = try c.decodeIfPresent(Bool.self, forKey: .enableTlsFragment) ?? false
        fragmentPackets = try c.decodeIfPresent(String.self, forKey: .fragmentPackets) ?? "tlshello"
        fragmentLength = try c.decodeIfPresent(String.self, forKey: .fragmentLength) ?? "50-100"
        fragmentInterval = try c.decodeIfPresent(String.self, forKey: .fragmentInterval) ?? "10-20"
        fragmentMaxSplit = try c.decodeIfPresent(String.self, forKey: .fragmentMaxSplit) ?? ""
        blockedDomains = try c.decodeIfPresent(String.self, forKey: .blockedDomains) ?? ""
        autoRefreshSubsOnLaunch = try c.decodeIfPresent(Bool.self, forKey: .autoRefreshSubsOnLaunch) ?? true
        nodeSpoofSni = try c.decodeIfPresent(String.self, forKey: .nodeSpoofSni) ?? ""
        autoFailover = try c.decodeIfPresent(Bool.self, forKey: .autoFailover) ?? false
        enableLanShare = try c.decodeIfPresent(Bool.self, forKey: .enableLanShare) ?? false
        lanShareSocksPort = try c.decodeIfPresent(Int.self, forKey: .lanShareSocksPort) ?? 1080
        lanShareHttpPort = try c.decodeIfPresent(Int.self, forKey: .lanShareHttpPort) ?? 8080
        enableMux = try c.decodeIfPresent(Bool.self, forKey: .enableMux) ?? false
        muxConcurrency = max(1, min(32, try c.decodeIfPresent(Int.self, forKey: .muxConcurrency) ?? 8))
        enableUdpNoise = try c.decodeIfPresent(Bool.self, forKey: .enableUdpNoise) ?? false
        udpNoiseLength = try c.decodeIfPresent(String.self, forKey: .udpNoiseLength) ?? "16-64"
        smartAutoVpnMode = try c.decodeIfPresent(SmartAutoVpnMode.self, forKey: .smartAutoVpnMode) ?? .off
        trustedWifiSsids = try c.decodeIfPresent(String.self, forKey: .trustedWifiSsids) ?? ""
        wifiAutoOnSsids = try c.decodeIfPresent(String.self, forKey: .wifiAutoOnSsids) ?? ""
        carrierAutoProfile = try c.decodeIfPresent(Bool.self, forKey: .carrierAutoProfile) ?? false
        autoDpiBypass = try c.decodeIfPresent(Bool.self, forKey: .autoDpiBypass) ?? false
        scheduleEnabled = try c.decodeIfPresent(Bool.self, forKey: .scheduleEnabled) ?? false
        scheduleStartMinute = max(0, min(1439, try c.decodeIfPresent(Int.self, forKey: .scheduleStartMinute) ?? 420))
        scheduleEndMinute = max(0, min(1439, try c.decodeIfPresent(Int.self, forKey: .scheduleEndMinute) ?? 1380))
        dnsPrivacyMode = try c.decodeIfPresent(DnsPrivacyMode.self, forKey: .dnsPrivacyMode) ?? .auto
        enableFakeDns = try c.decodeIfPresent(Bool.self, forKey: .enableFakeDns) ?? false
        adBlockLevel = try c.decodeIfPresent(AdBlockLevel.self, forKey: .adBlockLevel) ?? (decodedBlockAds ? .basic : .off)
        allowDomains = try c.decodeIfPresent(String.self, forKey: .allowDomains) ?? ""
        hideLogSecrets = try c.decodeIfPresent(Bool.self, forKey: .hideLogSecrets) ?? false
        gamingMode = try c.decodeIfPresent(Bool.self, forKey: .gamingMode) ?? false
        smartSleep = try c.decodeIfPresent(Bool.self, forKey: .smartSleep) ?? false
        perAppMode = try c.decodeIfPresent(PerAppSplitMode.self, forKey: .perAppMode) ?? .all
        perAppPackages = try c.decodeIfPresent(String.self, forKey: .perAppPackages) ?? ""
        chainEnabled = try c.decodeIfPresent(Bool.self, forKey: .chainEnabled) ?? false
        chainEntryProfileId = try c.decodeIfPresent(String.self, forKey: .chainEntryProfileId) ?? ""
        serviceRoutingEnabled = try c.decodeIfPresent(Bool.self, forKey: .serviceRoutingEnabled) ?? false
        serviceAiProfileId = try c.decodeIfPresent(String.self, forKey: .serviceAiProfileId) ?? ""
        serviceMediaProfileId = try c.decodeIfPresent(String.self, forKey: .serviceMediaProfileId) ?? ""
        serviceSocialProfileId = try c.decodeIfPresent(String.self, forKey: .serviceSocialProfileId) ?? ""
        enableTrafficInspector = try c.decodeIfPresent(Bool.self, forKey: .enableTrafficInspector) ?? false
        compactServerList = try c.decodeIfPresent(Bool.self, forKey: .compactServerList) ?? false
        smartLatencySwitch = try c.decodeIfPresent(Bool.self, forKey: .smartLatencySwitch) ?? false
        dailyDataLimitMB = max(0, try c.decodeIfPresent(Int.self, forKey: .dailyDataLimitMB) ?? 0)
        autoStopOnDataLimit = try c.decodeIfPresent(Bool.self, forKey: .autoStopOnDataLimit) ?? false
    }

    /// Checks if routing/tunnel/DPI/SNI rules differ between two configs (used to prompt 1-tap reconnect)
    public func hasRoutingDiff(from other: ProxyConfigModel) -> Bool {
        return routingMode != other.routingMode ||
            enableUdp != other.enableUdp ||
            bypassLan != other.bypassLan ||
            blockAds != other.blockAds ||
            adBlockLevel != other.adBlockLevel ||
            allowDomains.trimmingCharacters(in: .whitespacesAndNewlines) != other.allowDomains.trimmingCharacters(in: .whitespacesAndNewlines) ||
            dnsPrivacyMode != other.dnsPrivacyMode ||
            enableFakeDns != other.enableFakeDns ||
            gamingMode != other.gamingMode ||
            autoSpoofSni != other.autoSpoofSni ||
            enableSpoofSni != other.enableSpoofSni ||
            spoofSni.trimmingCharacters(in: .whitespaces) != other.spoofSni.trimmingCharacters(in: .whitespaces) ||
            nodeSpoofSni.trimmingCharacters(in: .whitespaces) != other.nodeSpoofSni.trimmingCharacters(in: .whitespaces) ||
            spoofMode != other.spoofMode ||
            verifyPeerCertByName.trimmingCharacters(in: .whitespaces) != other.verifyPeerCertByName.trimmingCharacters(in: .whitespaces) ||
            enableTlsFragment != other.enableTlsFragment ||
            fragmentPackets != other.fragmentPackets ||
            fragmentLength.trimmingCharacters(in: .whitespaces) != other.fragmentLength.trimmingCharacters(in: .whitespaces) ||
            fragmentInterval.trimmingCharacters(in: .whitespaces) != other.fragmentInterval.trimmingCharacters(in: .whitespaces) ||
            fragmentMaxSplit.trimmingCharacters(in: .whitespaces) != other.fragmentMaxSplit.trimmingCharacters(in: .whitespaces) ||
            enableMux != other.enableMux ||
            muxConcurrency != other.muxConcurrency ||
            enableUdpNoise != other.enableUdpNoise ||
            udpNoiseLength.trimmingCharacters(in: .whitespaces) != other.udpNoiseLength.trimmingCharacters(in: .whitespaces) ||
            blockedDomains.trimmingCharacters(in: .whitespacesAndNewlines) != other.blockedDomains.trimmingCharacters(in: .whitespacesAndNewlines) ||
            dnsServer.trimmingCharacters(in: .whitespaces) != other.dnsServer.trimmingCharacters(in: .whitespaces) ||
            mtu != other.mtu ||
            bypassDomains.trimmingCharacters(in: .whitespaces) != other.bypassDomains.trimmingCharacters(in: .whitespaces) ||
            autoFailover != other.autoFailover ||
            autoDpiBypass != other.autoDpiBypass ||
            smartAutoVpnMode != other.smartAutoVpnMode ||
            trustedWifiSsids.trimmingCharacters(in: .whitespaces) != other.trustedWifiSsids.trimmingCharacters(in: .whitespaces) ||
            wifiAutoOnSsids.trimmingCharacters(in: .whitespaces) != other.wifiAutoOnSsids.trimmingCharacters(in: .whitespaces) ||
            scheduleEnabled != other.scheduleEnabled ||
            scheduleStartMinute != other.scheduleStartMinute ||
            scheduleEndMinute != other.scheduleEndMinute ||
            perAppMode != other.perAppMode ||
            perAppPackages.trimmingCharacters(in: .whitespaces) != other.perAppPackages.trimmingCharacters(in: .whitespaces) ||
            chainEnabled != other.chainEnabled ||
            chainEntryProfileId != other.chainEntryProfileId ||
            serviceRoutingEnabled != other.serviceRoutingEnabled ||
            serviceAiProfileId != other.serviceAiProfileId ||
            serviceMediaProfileId != other.serviceMediaProfileId ||
            serviceSocialProfileId != other.serviceSocialProfileId ||
            enableTrafficInspector != other.enableTrafficInspector ||
            smartLatencySwitch != other.smartLatencySwitch ||
            dailyDataLimitMB != other.dailyDataLimitMB ||
            autoStopOnDataLimit != other.autoStopOnDataLimit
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

public enum CountryFlagDetector {
    private static let tokenFlags: [(code: String, flag: String)] = [
        ("vn", "🇻🇳"), ("sg", "🇸🇬"), ("jp", "🇯🇵"), ("hk", "🇭🇰"),
        ("tw", "🇹🇼"), ("kr", "🇰🇷"), ("us", "🇺🇸"), ("usa", "🇺🇸"),
        ("de", "🇩🇪"), ("uk", "🇬🇧"), ("gb", "🇬🇧"), ("fr", "🇫🇷"),
        ("nl", "🇳🇱"), ("au", "🇦🇺"), ("in", "🇮🇳"), ("ca", "🇨🇦"),
        ("th", "🇹🇭"), ("id", "🇮🇩"), ("my", "🇲🇾"), ("ph", "🇵🇭"),
        ("ru", "🇷🇺"), ("tr", "🇹🇷"), ("br", "🇧🇷")
    ]

    private static let keywordFlags: [(keyword: String, flag: String)] = [
        ("vietnam", "🇻🇳"), ("việt", "🇻🇳"), ("viettel", "🇻🇳"), ("vnpt", "🇻🇳"), ("fpt", "🇻🇳"),
        ("hanoi", "🇻🇳"), ("hà nội", "🇻🇳"), ("saigon", "🇻🇳"), ("hcm", "🇻🇳"),
        ("singapore", "🇸🇬"),
        ("japan", "🇯🇵"), ("nhật", "🇯🇵"), ("tokyo", "🇯🇵"), ("osaka", "🇯🇵"),
        ("hongkong", "🇭🇰"), ("hong kong", "🇭🇰"), ("hồng kông", "🇭🇰"),
        ("taiwan", "🇹🇼"), ("đài loan", "🇹🇼"), ("taipei", "🇹🇼"),
        ("korea", "🇰🇷"), ("hàn", "🇰🇷"), ("seoul", "🇰🇷"),
        ("america", "🇺🇸"), ("mỹ", "🇺🇸"), ("los angeles", "🇺🇸"), ("seattle", "🇺🇸"),
        ("dallas", "🇺🇸"), ("new york", "🇺🇸"), ("sanjose", "🇺🇸"), ("san jose", "🇺🇸"), ("silicon", "🇺🇸"),
        ("germany", "🇩🇪"), ("đức", "🇩🇪"), ("frankfurt", "🇩🇪"),
        ("london", "🇬🇧"), ("anh", "🇬🇧"),
        ("france", "🇫🇷"), ("pháp", "🇫🇷"), ("paris", "🇫🇷"),
        ("netherlands", "🇳🇱"), ("amsterdam", "🇳🇱"),
        ("australia", "🇦🇺"), ("sydney", "🇦🇺"),
        ("india", "🇮🇳"), ("mumbai", "🇮🇳"),
        ("canada", "🇨🇦"), ("toronto", "🇨🇦"),
        ("thailand", "🇹🇭"), ("bangkok", "🇹🇭"),
        ("indonesia", "🇮🇩"), ("jakarta", "🇮🇩"),
        ("malaysia", "🇲🇾"), ("kuala", "🇲🇾"),
        ("philippines", "🇵🇭"), ("manila", "🇵🇭"),
        ("russia", "🇷🇺"), ("moscow", "🇷🇺"),
        ("turkey", "🇹🇷"), ("istanbul", "🇹🇷"),
        ("brazil", "🇧🇷")
    ]

    public static func decorate(name: String, host: String, proto: ProxyProtocol) -> String {
        // Already contains a country flag regional indicator or phone icon -> keep untouched
        for scalar in name.unicodeScalars {
            if (0x1F1E6...0x1F1FF).contains(scalar.value) || scalar.value == 0x1F4F1 || scalar.value == 0x1F310 {
                return name
            }
        }
        let lowerName = name.lowercased()
        let lowerHost = host.lowercased()

        if !proto.usesXrayCore && (lowerName.contains("proxyan") || lowerName.contains("android") || lowerHost.hasPrefix("192.168.") || lowerHost.hasPrefix("10.") || lowerHost.hasPrefix("172.")) {
            return "📱 \(name)"
        }

        for item in keywordFlags {
            if lowerName.contains(item.keyword) || lowerHost.contains(item.keyword) {
                return "\(item.flag) \(name)"
            }
        }

        let tokens = Set(
            (lowerName + " " + lowerHost)
                .components(separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { !$0.isEmpty }
        )
        for item in tokenFlags {
            if tokens.contains(item.code) {
                return "\(item.flag) \(name)"
            }
        }
        return "🌐 \(name)"
    }
}

public struct SavedProxyProfile: Codable, Identifiable, Equatable {
    public var id: UUID
    public var name: String
    public var config: ProxyConfigModel
    public var subscriptionId: UUID?
    public var groupName: String?
    public var isPinned: Bool

    public var displayFlagAndName: String {
        CountryFlagDetector.decorate(name: name, host: config.host, proto: config.protocolType)
    }

    public init(
        id: UUID = UUID(),
        name: String,
        config: ProxyConfigModel,
        subscriptionId: UUID? = nil,
        groupName: String? = nil,
        isPinned: Bool = false
    ) {
        self.id = id
        self.name = name
        self.config = config
        self.subscriptionId = subscriptionId
        self.groupName = groupName
        self.isPinned = isPinned
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, config, subscriptionId, groupName, isPinned
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Máy chủ"
        config = try c.decodeIfPresent(ProxyConfigModel.self, forKey: .config) ?? ProxyConfigModel()
        subscriptionId = try c.decodeIfPresent(UUID.self, forKey: .subscriptionId)
        groupName = try c.decodeIfPresent(String.self, forKey: .groupName)
        isPinned = try c.decodeIfPresent(Bool.self, forKey: .isPinned) ?? false
    }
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

public struct SubscriptionGroup: Codable, Identifiable, Equatable {
    public var id: UUID
    public var name: String
    public var url: String
    public var updatedAtEpoch: TimeInterval
    public var quota: SubscriptionQuota?
    public var nodeCount: Int

    public init(
        id: UUID = UUID(),
        name: String,
        url: String,
        updatedAtEpoch: TimeInterval = Date().timeIntervalSince1970,
        quota: SubscriptionQuota? = nil,
        nodeCount: Int = 0
    ) {
        self.id = id
        self.name = name
        self.url = url
        self.updatedAtEpoch = updatedAtEpoch
        self.quota = quota
        self.nodeCount = nodeCount
    }
}

public struct ProxyanBackupPayload: Codable {
    public let version: String
    public let exportedAtEpoch: TimeInterval
    public let config: ProxyConfigModel
    public let profiles: [SavedProxyProfile]
    public let subscriptionGroups: [SubscriptionGroup]
    public let youtubeApiKey: String?

    public init(
        version: String = "7.1",
        exportedAtEpoch: TimeInterval = Date().timeIntervalSince1970,
        config: ProxyConfigModel,
        profiles: [SavedProxyProfile],
        subscriptionGroups: [SubscriptionGroup],
        youtubeApiKey: String? = nil
    ) {
        self.version = version
        self.exportedAtEpoch = exportedAtEpoch
        self.config = config
        self.profiles = profiles
        self.subscriptionGroups = subscriptionGroups
        self.youtubeApiKey = youtubeApiKey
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
    public var activeHost: String?
    public var activePort: Int?
    public var activeProtoRaw: String?
    public var failoverBanner: String?

    public init(
        bytesUp: UInt64 = 0,
        bytesDown: UInt64 = 0,
        packetsUp: UInt64 = 0,
        packetsDown: UInt64 = 0,
        connectedAtEpoch: TimeInterval = 0,
        statsSupported: Bool = true,
        tunnelRamMB: Double = 0,
        activeHost: String? = nil,
        activePort: Int? = nil,
        activeProtoRaw: String? = nil,
        failoverBanner: String? = nil
    ) {
        self.bytesUp = bytesUp
        self.bytesDown = bytesDown
        self.packetsUp = packetsUp
        self.packetsDown = packetsDown
        self.connectedAtEpoch = connectedAtEpoch
        self.statsSupported = statsSupported
        self.tunnelRamMB = tunnelRamMB
        self.activeHost = activeHost
        self.activePort = activePort
        self.activeProtoRaw = activeProtoRaw
        self.failoverBanner = failoverBanner
    }
}

public struct WidgetStatusSnapshot: Codable, Equatable {
    public var isConnected: Bool
    public var serverName: String
    public var protocolBadge: String
    public var endpoint: String
    public var routingLabel: String
    public var publicIp: String
    public var country: String
    public var dpiBadge: String
    public var updatedAtEpoch: TimeInterval

    public init(
        isConnected: Bool = false,
        serverName: String = "Proxyan",
        protocolBadge: String = "S5",
        endpoint: String = "192.168.43.1:1080",
        routingLabel: String = "🌏 Toàn cục",
        publicIp: String = "",
        country: String = "",
        dpiBadge: String = "",
        updatedAtEpoch: TimeInterval = Date().timeIntervalSince1970
    ) {
        self.isConnected = isConnected
        self.serverName = serverName
        self.protocolBadge = protocolBadge
        self.endpoint = endpoint
        self.routingLabel = routingLabel
        self.publicIp = publicIp
        self.country = country
        self.dpiBadge = dpiBadge
        self.updatedAtEpoch = updatedAtEpoch
    }
}

// MARK: - Visual Xray Node Inspector & Bi-Directional URI Builder (v5.4)

public struct XrayNodeFields: Equatable {
    public var protocolType: ProxyProtocol
    public var remark: String
    public var host: String
    public var port: Int
    public var credential: String      // UUID (VLESS/VMess), Password (Trojan/SS/HY2), PrivateKey (WG)
    public var cipherOrFlow: String    // Flow (VLESS), Cipher (VMess/SS), PublicKey (WG)
    public var network: String         // tcp, ws, grpc, httpupgrade, xhttp, h2
    public var security: String        // none, tls, reality
    public var sni: String
    public var wsHost: String
    public var path: String            // WS/HTTP path, gRPC serviceName, or WG address
    public var fingerprint: String
    public var alpn: String
    public var realityPubKey: String
    public var realityShortId: String
    public var extraQuery: [(String, String)]
    public var vmessExtra: [String: String]

    public init(
        protocolType: ProxyProtocol = .vless,
        remark: String = "",
        host: String = "",
        port: Int = 443,
        credential: String = "",
        cipherOrFlow: String = "",
        network: String = "tcp",
        security: String = "tls",
        sni: String = "",
        wsHost: String = "",
        path: String = "",
        fingerprint: String = "chrome",
        alpn: String = "",
        realityPubKey: String = "",
        realityShortId: String = "",
        extraQuery: [(String, String)] = [],
        vmessExtra: [String: String] = [:]
    ) {
        self.protocolType = protocolType
        self.remark = remark
        self.host = host
        self.port = port
        self.credential = credential
        self.cipherOrFlow = cipherOrFlow
        self.network = network
        self.security = security
        self.sni = sni
        self.wsHost = wsHost
        self.path = path
        self.fingerprint = fingerprint
        self.alpn = alpn
        self.realityPubKey = realityPubKey
        self.realityShortId = realityShortId
        self.extraQuery = extraQuery
        self.vmessExtra = vmessExtra
    }

    public static func == (lhs: XrayNodeFields, rhs: XrayNodeFields) -> Bool {
        return lhs.protocolType == rhs.protocolType &&
            lhs.remark == rhs.remark &&
            lhs.host == rhs.host &&
            lhs.port == rhs.port &&
            lhs.credential == rhs.credential &&
            lhs.cipherOrFlow == rhs.cipherOrFlow &&
            lhs.network == rhs.network &&
            lhs.security == rhs.security &&
            lhs.sni == rhs.sni &&
            lhs.wsHost == rhs.wsHost &&
            lhs.path == rhs.path &&
            lhs.fingerprint == rhs.fingerprint &&
            lhs.alpn == rhs.alpn &&
            lhs.realityPubKey == rhs.realityPubKey &&
            lhs.realityShortId == rhs.realityShortId
    }
}

public enum XrayNodeInspector {
    public static func parse(uri raw: String, fallbackProto: ProxyProtocol = .vless) -> XrayNodeFields? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return defaultFields(for: fallbackProto)
        }
        let lower = trimmed.lowercased()

        if lower.hasPrefix("vmess://") {
            let b64 = String(trimmed.dropFirst("vmess://".count))
            if let data = NetworkDiagnostics.decodeBase64Flexible(b64),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                func strVal(_ k: String) -> String {
                    if let s = obj[k] as? String { return s }
                    if let n = obj[k] as? Int { return String(n) }
                    if let d = obj[k] as? Double { return String(Int(d)) }
                    return ""
                }
                let host = strVal("add").trimmingCharacters(in: CharacterSet(charactersIn: "[] "))
                let port = Int(strVal("port").trimmingCharacters(in: .whitespaces)) ?? 443
                let tlsRaw = strVal("tls").lowercased()
                let netRaw = strVal("net").lowercased()
                var extras: [String: String] = [:]
                let known: Set<String> = ["v", "ps", "add", "port", "id", "scy", "net", "host", "path", "tls", "sni", "alpn", "fp"]
                for (k, _) in obj where !known.contains(k) {
                    let v = strVal(k)
                    if !v.isEmpty { extras[k] = v }
                }
                return XrayNodeFields(
                    protocolType: .vmess,
                    remark: strVal("ps"),
                    host: host,
                    port: (1...65535).contains(port) ? port : 443,
                    credential: strVal("id"),
                    cipherOrFlow: strVal("scy").isEmpty ? "auto" : strVal("scy"),
                    network: netRaw.isEmpty ? "tcp" : netRaw,
                    security: (tlsRaw == "tls") ? "tls" : "none",
                    sni: strVal("sni"),
                    wsHost: strVal("host"),
                    path: strVal("path"),
                    fingerprint: strVal("fp"),
                    alpn: strVal("alpn"),
                    vmessExtra: extras
                )
            }
        }

        if lower.hasPrefix("ss://") {
            let body = String(trimmed.dropFirst("ss://".count))
            let hashParts = body.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
            let mainPart = String(hashParts[0])
            let remark = hashParts.count > 1 ? (String(hashParts[1]).removingPercentEncoding ?? String(hashParts[1])) : ""

            let normalizedUri: String
            if mainPart.contains("@") {
                normalizedUri = "ss://\(mainPart)"
            } else if let d = NetworkDiagnostics.decodeBase64Flexible(mainPart),
                      let s = String(data: d, encoding: .utf8) {
                normalizedUri = "ss://\(s)"
            } else {
                return nil
            }
            guard let comp = URLComponents(string: normalizedUri),
                  let host = comp.host?.trimmingCharacters(in: CharacterSet(charactersIn: "[] ")),
                  !host.isEmpty else {
                return nil
            }
            let port = comp.port ?? 8388
            var method = "aes-256-gcm"
            var password = ""
            if let u = comp.user, let p = comp.password {
                method = u.removingPercentEncoding ?? u
                password = p.removingPercentEncoding ?? p
            } else if let u = comp.user {
                let rawUser = u.removingPercentEncoding ?? u
                if let d = NetworkDiagnostics.decodeBase64Flexible(rawUser),
                   let decoded = String(data: d, encoding: .utf8),
                   let colon = decoded.firstIndex(of: ":") {
                    method = String(decoded[..<colon])
                    password = String(decoded[decoded.index(after: colon)...])
                } else if let colon = rawUser.firstIndex(of: ":") {
                    method = String(rawUser[..<colon])
                    password = String(rawUser[rawUser.index(after: colon)...])
                }
            }
            let extras = (comp.queryItems ?? []).compactMap { item -> (String, String)? in
                guard let v = item.value else { return nil }
                return (item.name, v)
            }
            return XrayNodeFields(
                protocolType: .shadowsocks,
                remark: remark,
                host: host,
                port: port,
                credential: password,
                cipherOrFlow: method,
                network: "tcp",
                security: "none",
                extraQuery: extras
            )
        }

        guard let comp = URLComponents(string: trimmed),
              let rawHost = comp.host else {
            return nil
        }
        let host = rawHost.trimmingCharacters(in: CharacterSet(charactersIn: "[] "))
        guard !host.isEmpty else { return nil }
        let proto: ProxyProtocol = {
            if lower.hasPrefix("vless://") { return .vless }
            if lower.hasPrefix("trojan://") { return .trojan }
            if lower.hasPrefix("hysteria2://") || lower.hasPrefix("hy2://") { return .hysteria2 }
            if lower.hasPrefix("wireguard://") || lower.hasPrefix("wg://") { return .wireguard }
            return fallbackProto
        }()
        let defaultPort = (proto == .wireguard) ? 2408 : 443
        let port = comp.port ?? defaultPort
        let userCred = comp.user?.removingPercentEncoding ?? comp.user ?? ""
        let remark = comp.fragment?.removingPercentEncoding ?? comp.fragment ?? ""

        let qItems = comp.queryItems ?? []
        func qVal(_ names: [String]) -> String {
            for n in names {
                if let found = qItems.first(where: { $0.name.lowercased() == n.lowercased() })?.value {
                    return found
                }
            }
            return ""
        }

        if proto == .wireguard {
            let handled: Set<String> = ["publickey", "address"]
            let extras = qItems.compactMap { item -> (String, String)? in
                guard let v = item.value, !handled.contains(item.name.lowercased()) else { return nil }
                return (item.name, v)
            }
            return XrayNodeFields(
                protocolType: .wireguard,
                remark: remark,
                host: host,
                port: port,
                credential: userCred,
                cipherOrFlow: qVal(["publickey"]),
                network: "udp",
                security: "none",
                path: qVal(["address"]),
                extraQuery: extras
            )
        }

        if proto == .hysteria2 {
            let handled: Set<String> = ["sni", "peer", "alpn"]
            let extras = qItems.compactMap { item -> (String, String)? in
                guard let v = item.value, !handled.contains(item.name.lowercased()) else { return nil }
                return (item.name, v)
            }
            return XrayNodeFields(
                protocolType: .hysteria2,
                remark: remark,
                host: host,
                port: port,
                credential: userCred,
                cipherOrFlow: qVal(["obfs"]),
                network: "udp",
                security: "tls",
                sni: qVal(["sni", "peer"]),
                alpn: qVal(["alpn"]),
                extraQuery: extras
            )
        }

        let net = qVal(["type"]).lowercased()
        let pbk = qVal(["pbk"])
        let secRaw = qVal(["security"]).lowercased()
        let effectiveSec: String = {
            if !secRaw.isEmpty { return secRaw }
            if !pbk.isEmpty { return "reality" }
            return (proto == .trojan) ? "tls" : "none"
        }()
        let pathOrService = (net == "grpc") ? qVal(["servicename", "path"]) : qVal(["path", "servicename"])

        let handled: Set<String> = [
            "type", "security", "sni", "peer", "host", "path", "servicename",
            "fp", "alpn", "flow", "pbk", "sid", "encryption"
        ]
        let extras = qItems.compactMap { item -> (String, String)? in
            guard let v = item.value, !handled.contains(item.name.lowercased()) else { return nil }
            return (item.name, v)
        }

        return XrayNodeFields(
            protocolType: proto,
            remark: remark,
            host: host,
            port: port,
            credential: userCred,
            cipherOrFlow: qVal(["flow"]),
            network: net.isEmpty ? "tcp" : net,
            security: effectiveSec,
            sni: qVal(["sni", "peer"]),
            wsHost: qVal(["host"]),
            path: pathOrService,
            fingerprint: qVal(["fp"]),
            alpn: qVal(["alpn"]),
            realityPubKey: pbk,
            realityShortId: qVal(["sid"]),
            extraQuery: extras
        )
    }

    public static func defaultFields(for proto: ProxyProtocol) -> XrayNodeFields {
        switch proto {
        case .vmess:
            return XrayNodeFields(protocolType: .vmess, port: 443, cipherOrFlow: "auto", network: "ws", security: "tls")
        case .trojan:
            return XrayNodeFields(protocolType: .trojan, port: 443, network: "tcp", security: "tls")
        case .shadowsocks:
            return XrayNodeFields(protocolType: .shadowsocks, port: 8388, cipherOrFlow: "aes-256-gcm", network: "tcp", security: "none")
        case .hysteria2:
            return XrayNodeFields(protocolType: .hysteria2, port: 443, network: "udp", security: "tls")
        case .wireguard:
            return XrayNodeFields(protocolType: .wireguard, port: 2408, network: "udp", security: "none", path: "172.16.0.2/32")
        default:
            return XrayNodeFields(protocolType: .vless, port: 443, network: "ws", security: "tls")
        }
    }

    public static func buildUri(from f: XrayNodeFields, customRemark: String? = nil) -> String? {
        let cleanHost = f.host.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        guard !cleanHost.isEmpty, (1...65535).contains(f.port) else { return nil }
        let urlHost = cleanHost.contains(":") ? "[\(cleanHost)]" : cleanHost
        let cred = f.credential.trimmingCharacters(in: .whitespacesAndNewlines)
        let remark = (customRemark?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? customRemark!.trimmingCharacters(in: .whitespacesAndNewlines)
            : f.remark.trimmingCharacters(in: .whitespacesAndNewlines)
        let fragSuffix: String = {
            guard !remark.isEmpty else { return "" }
            let enc = remark.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed) ?? remark
            return "#\(enc)"
        }()

        func encodeQuery(_ items: [(String, String)]) -> String {
            let valid = items.filter { !$0.1.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            guard !valid.isEmpty else { return "" }
            var comp = URLComponents()
            comp.queryItems = valid.map { URLQueryItem(name: $0.0, value: $0.1.trimmingCharacters(in: .whitespacesAndNewlines)) }
            return comp.percentEncodedQuery.map { "?\($0)" } ?? ""
        }

        switch f.protocolType {
        case .vmess:
            guard !cred.isEmpty else { return nil }
            var obj: [String: Any] = [
                "v": "2",
                "ps": remark.isEmpty ? "VMess \(cleanHost):\(f.port)" : remark,
                "add": cleanHost,
                "port": String(f.port),
                "id": cred,
                "aid": f.vmessExtra["aid"] ?? "0",
                "scy": f.cipherOrFlow.trimmingCharacters(in: .whitespaces).isEmpty ? "auto" : f.cipherOrFlow.trimmingCharacters(in: .whitespaces),
                "net": f.network.isEmpty ? "tcp" : f.network,
                "type": f.vmessExtra["type"] ?? "none",
                "host": f.wsHost.trimmingCharacters(in: .whitespaces),
                "path": f.path.trimmingCharacters(in: .whitespaces),
                "tls": (f.security == "tls") ? "tls" : "",
                "sni": f.sni.trimmingCharacters(in: .whitespaces),
                "alpn": f.alpn.trimmingCharacters(in: .whitespaces),
                "fp": f.fingerprint.trimmingCharacters(in: .whitespaces)
            ]
            for (k, v) in f.vmessExtra where obj[k] == nil {
                obj[k] = v
            }
            guard let jsonData = try? JSONSerialization.data(withJSONObject: obj) else { return nil }
            return "vmess://\(jsonData.base64EncodedString())"

        case .shadowsocks:
            let method = f.cipherOrFlow.trimmingCharacters(in: .whitespaces).isEmpty ? "aes-256-gcm" : f.cipherOrFlow.trimmingCharacters(in: .whitespaces)
            guard !cred.isEmpty, let credData = "\(method):\(cred)".data(using: .utf8) else { return nil }
            let b64 = credData.base64EncodedString()
                .replacingOccurrences(of: "+", with: "-")
                .replacingOccurrences(of: "/", with: "_")
                .replacingOccurrences(of: "=", with: "")
            let q = encodeQuery(f.extraQuery)
            return "ss://\(b64)@\(urlHost):\(f.port)\(q)\(fragSuffix)"

        case .hysteria2:
            guard !cred.isEmpty else { return nil }
            let encCred = cred.addingPercentEncoding(withAllowedCharacters: .urlUserAllowed) ?? cred
            var qList: [(String, String)] = []
            if !f.sni.isEmpty { qList.append(("sni", f.sni)) }
            if !f.alpn.isEmpty { qList.append(("alpn", f.alpn)) }
            for item in f.extraQuery { qList.append(item) }
            return "hysteria2://\(encCred)@\(urlHost):\(f.port)\(encodeQuery(qList))\(fragSuffix)"

        case .wireguard:
            guard !cred.isEmpty else { return nil }
            let encCred = cred.addingPercentEncoding(withAllowedCharacters: .urlUserAllowed) ?? cred
            var qList: [(String, String)] = []
            if !f.cipherOrFlow.isEmpty { qList.append(("publickey", f.cipherOrFlow)) }
            if !f.path.isEmpty { qList.append(("address", f.path)) }
            for item in f.extraQuery { qList.append(item) }
            return "wireguard://\(encCred)@\(urlHost):\(f.port)\(encodeQuery(qList))\(fragSuffix)"

        case .vless, .trojan:
            guard !cred.isEmpty else { return nil }
            let scheme = (f.protocolType == .trojan) ? "trojan" : "vless"
            let encCred = cred.addingPercentEncoding(withAllowedCharacters: .urlUserAllowed) ?? cred
            let net = f.network.isEmpty ? "tcp" : f.network.lowercased()
            let sec = f.security.isEmpty ? ((f.protocolType == .trojan) ? "tls" : "none") : f.security.lowercased()
            var qList: [(String, String)] = []
            if f.protocolType == .vless {
                qList.append(("encryption", "none"))
            }
            qList.append(("security", sec))
            qList.append(("type", net))
            if (sec == "tls" || sec == "reality") && !f.sni.isEmpty {
                qList.append(("sni", f.sni))
            }
            if !f.fingerprint.isEmpty && (sec == "tls" || sec == "reality") {
                qList.append(("fp", f.fingerprint))
            }
            if f.protocolType == .vless && !f.cipherOrFlow.isEmpty {
                qList.append(("flow", f.cipherOrFlow))
            }
            if sec == "reality" {
                if !f.realityPubKey.isEmpty { qList.append(("pbk", f.realityPubKey)) }
                if !f.realityShortId.isEmpty { qList.append(("sid", f.realityShortId)) }
            }
            if !f.alpn.isEmpty { qList.append(("alpn", f.alpn)) }
            if !f.wsHost.isEmpty { qList.append(("host", f.wsHost)) }
            if !f.path.isEmpty {
                if net == "grpc" {
                    qList.append(("serviceName", f.path))
                } else {
                    qList.append(("path", f.path))
                }
            }
            for item in f.extraQuery { qList.append(item) }
            return "\(scheme)://\(encCred)@\(urlHost):\(f.port)\(encodeQuery(qList))\(fragSuffix)"

        default:
            return nil
        }
    }
}

public struct WifiSubnetInfo {
    public let deviceIp: String
    public let netmask: String
    public let networkAddress: String
    public let suggestedGatewayIp: String
}

// MARK: - Built-in Lightweight Clash / Mihomo YAML Proxy Parser (Zero external deps)

public enum ClashYamlParser {
    /// Returns true if raw text looks like a Clash/Mihomo YAML config with a `proxies:` section.
    public static func looksLikeClashYaml(_ text: String) -> Bool {
        for rawLine in text.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed == "proxies:" || trimmed.hasPrefix("proxies: #") || trimmed.hasPrefix("proxies:#") {
                return true
            }
        }
        return false
    }

    /// Parses a Clash/Mihomo YAML document into `[SavedProxyProfile]`.
    public static func parseProxies(from yamlText: String) -> [SavedProxyProfile] {
        let lines = yamlText.components(separatedBy: .newlines)
        var inProxies = false
        var rawItems: [[(indent: Int, text: String)]] = []
        var currentBlock: [(indent: Int, text: String)] = []
        var flowAccumulator = ""
        var flowBraceDepth = 0
        var listDashIndent: Int? = nil

        func flushCurrentBlock() {
            if !currentBlock.isEmpty {
                rawItems.append(currentBlock)
                currentBlock = []
            }
        }

        for rawLine in lines {
            let cleanLine = rawLine.replacingOccurrences(of: "\r", with: "")
                .replacingOccurrences(of: "\u{FEFF}", with: "")
            let trimmed = cleanLine.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") { continue }

            let indent = cleanLine.prefix(while: { $0 == " " || $0 == "\t" }).count

            if !inProxies {
                if trimmed == "proxies:" || trimmed.hasPrefix("proxies: #") || trimmed.hasPrefix("proxies:#") {
                    inProxies = true
                }
                continue
            }

            if flowBraceDepth > 0 {
                flowAccumulator += " " + trimmed
                flowBraceDepth += braceDelta(in: trimmed)
                if flowBraceDepth <= 0 {
                    flowBraceDepth = 0
                    rawItems.append([(0, flowAccumulator)])
                    flowAccumulator = ""
                }
                continue
            }

            if indent == 0 && !trimmed.hasPrefix("-") {
                flushCurrentBlock()
                break
            }
            if let dashIndent = listDashIndent, indent < dashIndent && !trimmed.hasPrefix("-") {
                flushCurrentBlock()
                break
            }

            if trimmed == "-" || trimmed.hasPrefix("- ") || trimmed.hasPrefix("-{") {
                if listDashIndent == nil || indent <= (listDashIndent ?? 0) {
                    listDashIndent = indent
                    flushCurrentBlock()

                    let afterDash = String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces)
                    if afterDash.hasPrefix("{") {
                        let delta = braceDelta(in: afterDash)
                        if delta <= 0 {
                            rawItems.append([(0, afterDash)])
                        } else {
                            flowAccumulator = afterDash
                            flowBraceDepth = delta
                        }
                    } else if !afterDash.isEmpty {
                        currentBlock.append((indent + 2, afterDash))
                    }
                    continue
                }
            }

            if !currentBlock.isEmpty {
                currentBlock.append((indent, trimmed))
            }
        }
        flushCurrentBlock()

        var profiles: [SavedProxyProfile] = []
        var seenKeys = Set<String>()

        for itemLines in rawItems {
            let dict: [String: Any]
            if itemLines.count == 1, itemLines[0].text.hasPrefix("{") {
                dict = parseFlowMap(itemLines[0].text)
            } else {
                dict = parseBlockMap(itemLines)
            }
            guard let converted = convertProxyDict(dict) else { continue }
            let dedupKey = "\(converted.config.protocolType.rawValue)|\(converted.config.host):\(converted.config.port)|\(converted.config.rawUri)"
            if seenKeys.contains(dedupKey) { continue }
            seenKeys.insert(dedupKey)
            profiles.append(SavedProxyProfile(name: converted.name, config: converted.config))
        }

        return profiles
    }

    private static func braceDelta(in s: String) -> Int {
        var depth = 0
        var inSingle = false
        var inDouble = false
        var prevEscape = false
        for ch in s {
            if prevEscape { prevEscape = false; continue }
            if ch == "\\" && inDouble { prevEscape = true; continue }
            if ch == "'" && !inDouble { inSingle.toggle(); continue }
            if ch == "\"" && !inSingle { inDouble.toggle(); continue }
            if !inSingle && !inDouble {
                if ch == "{" { depth += 1 }
                else if ch == "}" { depth -= 1 }
            }
        }
        return depth
    }

    private static func parseFlowMap(_ raw: String) -> [String: Any] {
        var inner = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if inner.hasPrefix("{") { inner.removeFirst() }
        if inner.hasSuffix("}") { inner.removeLast() }
        let parts = splitTopLevel(inner, separator: ",")
        var result: [String: Any] = [:]
        for part in parts {
            guard let (k, vRaw) = splitFirstKeyValue(part) else { continue }
            result[k] = parseScalarOrFlowValue(vRaw)
        }
        return result
    }

    private static func parseFlowArray(_ raw: String) -> [String] {
        var inner = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if inner.hasPrefix("[") { inner.removeFirst() }
        if inner.hasSuffix("]") { inner.removeLast() }
        return splitTopLevel(inner, separator: ",")
            .map { unquoteScalar($0) }
            .filter { !$0.isEmpty }
    }

    private static func parseBlockMap(_ lines: [(indent: Int, text: String)]) -> [String: Any] {
        guard !lines.isEmpty else { return [:] }
        var result: [String: Any] = [:]
        let baseIndent = lines[0].indent
        var idx = 0

        while idx < lines.count {
            let cur = lines[idx]
            if cur.indent < baseIndent {
                idx += 1
                continue
            }
            guard let (key, valPart) = splitFirstKeyValue(cur.text) else {
                idx += 1
                continue
            }
            if !valPart.isEmpty {
                result[key] = parseScalarOrFlowValue(valPart)
                idx += 1
            } else {
                var children: [(indent: Int, text: String)] = []
                var nextIdx = idx + 1
                while nextIdx < lines.count && lines[nextIdx].indent > cur.indent {
                    children.append(lines[nextIdx])
                    nextIdx += 1
                }
                if let firstChild = children.first {
                    if firstChild.text.hasPrefix("- ") || firstChild.text == "-" {
                        let arr = children.compactMap { line -> String? in
                            guard line.text.hasPrefix("-") else { return nil }
                            let s = unquoteScalar(String(line.text.dropFirst()).trimmingCharacters(in: .whitespaces))
                            return s.isEmpty ? nil : s
                        }
                        result[key] = arr
                    } else {
                        result[key] = parseBlockMap(children)
                    }
                }
                idx = nextIdx
            }
        }
        return result
    }

    private static func parseScalarOrFlowValue(_ raw: String) -> Any {
        let t = stripInlineComment(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        if t.hasPrefix("{") && t.hasSuffix("}") {
            return parseFlowMap(t)
        }
        if t.hasPrefix("[") && t.hasSuffix("]") {
            return parseFlowArray(t)
        }
        return unquoteScalar(t)
    }

    private static func splitTopLevel(_ s: String, separator: Character) -> [String] {
        var parts: [String] = []
        var current = ""
        var inSingle = false
        var inDouble = false
        var prevEscape = false
        var braceDepth = 0
        var bracketDepth = 0

        for ch in s {
            if prevEscape {
                current.append(ch)
                prevEscape = false
                continue
            }
            if ch == "\\" && inDouble {
                current.append(ch)
                prevEscape = true
                continue
            }
            if ch == "'" && !inDouble {
                inSingle.toggle()
                current.append(ch)
                continue
            }
            if ch == "\"" && !inSingle {
                inDouble.toggle()
                current.append(ch)
                continue
            }
            if !inSingle && !inDouble {
                if ch == "{" { braceDepth += 1 }
                else if ch == "}" { braceDepth = max(0, braceDepth - 1) }
                else if ch == "[" { bracketDepth += 1 }
                else if ch == "]" { bracketDepth = max(0, bracketDepth - 1) }
                else if ch == separator && braceDepth == 0 && bracketDepth == 0 {
                    parts.append(current)
                    current = ""
                    continue
                }
            }
            current.append(ch)
        }
        if !current.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            parts.append(current)
        }
        return parts
    }

    private static func splitFirstKeyValue(_ s: String) -> (String, String)? {
        var inSingle = false
        var inDouble = false
        var prevEscape = false
        let chars = Array(s)

        for i in 0..<chars.count {
            let ch = chars[i]
            if prevEscape { prevEscape = false; continue }
            if ch == "\\" && inDouble { prevEscape = true; continue }
            if ch == "'" && !inDouble { inSingle.toggle(); continue }
            if ch == "\"" && !inSingle { inDouble.toggle(); continue }
            if ch == ":" && !inSingle && !inDouble {
                let nextIsBoundary = (i + 1 == chars.count) || chars[i + 1] == " " || chars[i + 1] == "\t" || chars[i + 1] == "{" || chars[i + 1] == "[" || chars[i + 1] == "\"" || chars[i + 1] == "'"
                if nextIsBoundary {
                    let keyRaw = String(chars[0..<i]).trimmingCharacters(in: .whitespaces)
                    let valRaw = (i + 1 < chars.count) ? String(chars[(i + 1)...]).trimmingCharacters(in: .whitespaces) : ""
                    let cleanKey = unquoteScalar(keyRaw)
                    guard !cleanKey.isEmpty else { return nil }
                    return (cleanKey, valRaw)
                }
            }
        }
        return nil
    }

    private static func stripInlineComment(_ s: String) -> String {
        var inSingle = false
        var inDouble = false
        var prevEscape = false
        let chars = Array(s)
        for i in 0..<chars.count {
            let ch = chars[i]
            if prevEscape { prevEscape = false; continue }
            if ch == "\\" && inDouble { prevEscape = true; continue }
            if ch == "'" && !inDouble { inSingle.toggle(); continue }
            if ch == "\"" && !inSingle { inDouble.toggle(); continue }
            if ch == "#" && !inSingle && !inDouble && i > 0 && (chars[i - 1] == " " || chars[i - 1] == "\t") {
                return String(chars[0..<i]).trimmingCharacters(in: .whitespaces)
            }
        }
        return s
    }

    private static func unquoteScalar(_ raw: String) -> String {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.count >= 2 else { return t }
        if t.hasPrefix("\"") && t.hasSuffix("\"") {
            let inner = String(t.dropFirst().dropLast())
            return inner
                .replacingOccurrences(of: "\\\"", with: "\"")
                .replacingOccurrences(of: "\\\\", with: "\\")
                .replacingOccurrences(of: "\\n", with: "\n")
        }
        if t.hasPrefix("'") && t.hasSuffix("'") {
            let inner = String(t.dropFirst().dropLast())
            return inner.replacingOccurrences(of: "''", with: "'")
        }
        return t
    }

    private static func convertProxyDict(_ dict: [String: Any]) -> (name: String, config: ProxyConfigModel)? {
        func str(_ key: String, in map: [String: Any] = dict) -> String? {
            if let s = map[key] as? String {
                let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
                return t.isEmpty || t == "null" || t == "~" ? nil : t
            }
            return nil
        }

        func findCaseInsensitive(_ target: String, in map: [String: Any]) -> String? {
            for (k, v) in map where k.lowercased() == target.lowercased() {
                if let s = v as? String, !s.isEmpty { return s }
            }
            return nil
        }

        func intVal(_ key: String, in map: [String: Any] = dict) -> Int? {
            if let s = str(key, in: map) { return Int(s) }
            if let n = map[key] as? Int { return n }
            return nil
        }

        func boolVal(_ key: String, in map: [String: Any] = dict) -> Bool? {
            guard let s = str(key, in: map)?.lowercased() else { return nil }
            if s == "true" || s == "1" || s == "yes" { return true }
            if s == "false" || s == "0" || s == "no" { return false }
            return nil
        }

        func submap(_ key: String, in map: [String: Any] = dict) -> [String: Any]? {
            return map[key] as? [String: Any]
        }

        func strList(_ key: String, in map: [String: Any] = dict) -> [String] {
            if let arr = map[key] as? [String] { return arr }
            if let s = str(key, in: map) {
                return s.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            }
            return []
        }

        guard let type = str("type")?.lowercased(),
              let rawServer = str("server"),
              let port = intVal("port"),
              (1...65535).contains(port) else {
            return nil
        }

        let host = rawServer.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        guard !host.isEmpty else { return nil }
        let urlHost = host.contains(":") ? "[\(host)]" : host
        let name = str("name") ?? "\(type.uppercased()) \(host):\(port)"
        let encName = name.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed) ?? name

        let network = (str("network") ?? "tcp").lowercased()
        let wsOpts = submap("ws-opts")
        let wsHeaders = wsOpts.flatMap { submap("headers", in: $0) }
        let wsPath = wsOpts.flatMap { str("path", in: $0) }
        let wsHost = wsHeaders.flatMap { findCaseInsensitive("host", in: $0) } ?? wsOpts.flatMap { findCaseInsensitive("host", in: $0) }

        let grpcOpts = submap("grpc-opts")
        let grpcService = grpcOpts.flatMap { str("grpc-service-name", in: $0) }

        let h2Opts = submap("h2-opts")
        let h2Path = h2Opts.flatMap { strList("path", in: $0).first ?? str("path", in: $0) }
        let h2Host = h2Opts.flatMap { strList("host", in: $0).first ?? str("host", in: $0) }

        let realityOpts = submap("reality-opts")
        let realityPubKey = realityOpts.flatMap { str("public-key", in: $0) }
        let realityShortId = realityOpts.flatMap { str("short-id", in: $0) }

        let sni = str("servername") ?? str("sni")
        let fp = str("client-fingerprint")
        let alpn = strList("alpn")
        let insecure = boolVal("skip-cert-verify") == true

        func buildQuery(_ pairs: [(String, String?)]) -> String {
            var items: [URLQueryItem] = []
            for (k, v) in pairs {
                if let v = v, !v.isEmpty {
                    items.append(URLQueryItem(name: k, value: v))
                }
            }
            guard !items.isEmpty else { return "" }
            var comp = URLComponents()
            comp.queryItems = items
            return comp.percentEncodedQuery.map { "?\($0)" } ?? ""
        }

        switch type {
        case "vless":
            guard let uuid = str("uuid") else { return nil }
            let tlsEnabled = (boolVal("tls") == true) || (realityPubKey != nil)
            let security: String = (realityPubKey != nil) ? "reality" : (tlsEnabled ? "tls" : "none")
            let netType = (network == "h2") ? "http" : network
            let tPath = wsPath ?? h2Path
            let tHost = wsHost ?? h2Host
            let q = buildQuery([
                ("encryption", "none"),
                ("security", security),
                ("type", netType),
                ("sni", sni ?? (tlsEnabled ? tHost : nil)),
                ("fp", fp),
                ("flow", str("flow")),
                ("pbk", realityPubKey),
                ("sid", realityShortId),
                ("alpn", alpn.isEmpty ? nil : alpn.joined(separator: ",")),
                ("path", tPath),
                ("host", tHost),
                ("serviceName", grpcService)
            ])
            let encUuid = uuid.addingPercentEncoding(withAllowedCharacters: .urlUserAllowed) ?? uuid
            let uri = "vless://\(encUuid)@\(urlHost):\(port)\(q)#\(encName)"
            return (name, ProxyConfigModel(protocolType: .vless, rawUri: uri, host: host, port: port))

        case "vmess":
            guard let uuid = str("uuid") else { return nil }
            let tlsEnabled = boolVal("tls") == true
            let netType = (network == "http") ? "h2" : network
            let tPath = wsPath ?? grpcService ?? h2Path ?? ""
            let tHost = wsHost ?? h2Host ?? ""
            let vmessObj: [String: Any] = [
                "v": "2",
                "ps": name,
                "add": host,
                "port": String(port),
                "id": uuid,
                "aid": String(intVal("alterId") ?? 0),
                "scy": str("cipher") ?? "auto",
                "net": netType,
                "type": "none",
                "host": tHost,
                "path": tPath,
                "tls": tlsEnabled ? "tls" : "",
                "sni": sni ?? (tlsEnabled ? tHost : ""),
                "alpn": alpn.joined(separator: ","),
                "fp": fp ?? ""
            ]
            guard let jsonData = try? JSONSerialization.data(withJSONObject: vmessObj) else { return nil }
            let uri = "vmess://\(jsonData.base64EncodedString())"
            return (name, ProxyConfigModel(protocolType: .vmess, rawUri: uri, host: host, port: port))

        case "trojan":
            guard let password = str("password") else { return nil }
            let security: String = (realityPubKey != nil) ? "reality" : ((boolVal("tls") == false) ? "none" : "tls")
            let netType = (network == "h2") ? "http" : network
            let tPath = wsPath ?? h2Path
            let tHost = wsHost ?? h2Host
            let q = buildQuery([
                ("security", security),
                ("type", netType),
                ("sni", sni ?? tHost),
                ("fp", fp),
                ("pbk", realityPubKey),
                ("sid", realityShortId),
                ("alpn", alpn.isEmpty ? nil : alpn.joined(separator: ",")),
                ("path", tPath),
                ("host", tHost),
                ("serviceName", grpcService)
            ])
            let encPass = password.addingPercentEncoding(withAllowedCharacters: .urlUserAllowed) ?? password
            let uri = "trojan://\(encPass)@\(urlHost):\(port)\(q)#\(encName)"
            return (name, ProxyConfigModel(protocolType: .trojan, rawUri: uri, host: host, port: port))

        case "ss", "shadowsocks":
            guard let cipher = str("cipher"), let password = str("password") else { return nil }
            guard let credData = "\(cipher):\(password)".data(using: .utf8) else { return nil }
            let b64 = credData.base64EncodedString()
                .replacingOccurrences(of: "+", with: "-")
                .replacingOccurrences(of: "/", with: "_")
                .replacingOccurrences(of: "=", with: "")
            let uri = "ss://\(b64)@\(urlHost):\(port)#\(encName)"
            return (name, ProxyConfigModel(protocolType: .shadowsocks, rawUri: uri, host: host, port: port))

        case "hysteria2", "hy2":
            guard let password = str("password") ?? str("auth") else { return nil }
            let q = buildQuery([
                ("sni", sni),
                ("insecure", insecure ? "1" : nil),
                ("obfs", str("obfs")),
                ("obfs-password", str("obfs-password")),
                ("alpn", alpn.isEmpty ? nil : alpn.joined(separator: ","))
            ])
            let encPass = password.addingPercentEncoding(withAllowedCharacters: .urlUserAllowed) ?? password
            let uri = "hysteria2://\(encPass)@\(urlHost):\(port)\(q)#\(encName)"
            return (name, ProxyConfigModel(protocolType: .hysteria2, rawUri: uri, host: host, port: port))

        case "wireguard", "wg":
            guard let privKey = str("private-key"), let pubKey = str("public-key") else { return nil }
            var addrParts: [String] = []
            if let ip4 = str("ip") { addrParts.append(ip4) }
            if let ip6 = str("ipv6") { addrParts.append(ip6) }
            let reservedList = strList("reserved")
            let q = buildQuery([
                ("publickey", pubKey),
                ("address", addrParts.isEmpty ? nil : addrParts.joined(separator: ",")),
                ("mtu", intVal("mtu").map(String.init)),
                ("reserved", reservedList.isEmpty ? nil : reservedList.joined(separator: ","))
            ])
            let encPriv = privKey.addingPercentEncoding(withAllowedCharacters: .urlUserAllowed) ?? privKey
            let uri = "wireguard://\(encPriv)@\(urlHost):\(port)\(q)#\(encName)"
            return (name, ProxyConfigModel(protocolType: .wireguard, rawUri: uri, host: host, port: port))

        case "socks5":
            let cfg = ProxyConfigModel(
                protocolType: .socks5,
                rawUri: "",
                host: host,
                port: port,
                username: str("username") ?? "",
                password: str("password") ?? "",
                enableUdp: boolVal("udp") ?? true
            )
            return (name, cfg)

        case "http":
            let cfg = ProxyConfigModel(
                protocolType: .http,
                rawUri: "",
                host: host,
                port: port,
                username: str("username") ?? "",
                password: str("password") ?? "",
                enableUdp: false
            )
            return (name, cfg)

        default:
            return nil
        }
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

    public static func isRawIPAddress(_ host: String) -> Bool {
        let clean = host.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        guard !clean.isEmpty else { return false }
        var v4 = in_addr()
        var v6 = in6_addr()
        return clean.withCString { inet_pton(AF_INET, $0, &v4) == 1 } ||
            clean.withCString { inet_pton(AF_INET6, $0, &v6) == 1 }
    }

    private static func ipv4String(fromHostOrder val: UInt32) -> String {
        let b1 = (val >> 24) & 0xFF
        let b2 = (val >> 16) & 0xFF
        let b3 = (val >> 8) & 0xFF
        let b4 = val & 0xFF
        return "\(b1).\(b2).\(b3).\(b4)"
    }

    public static func isLikelySubscriptionURL(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()
        guard lower.hasPrefix("http://") || lower.hasPrefix("https://") else { return false }
        guard !trimmed.contains("\n"), let comp = URLComponents(string: trimmed), let host = comp.host, !host.isEmpty else {
            return false
        }
        if comp.user != nil { return false }
        if let p = comp.port, p != 80 && p != 443 { return false }
        let path = comp.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if path.isEmpty && comp.query == nil { return false }
        if trimmed.contains("#") && path.isEmpty { return false }
        if lower.contains("sub") || lower.contains("token") || lower.contains("subscribe") || lower.contains("client") || lower.contains("clash") || lower.contains(".yaml") || lower.contains(".yml") {
            return true
        }
        return lower.hasPrefix("https://") && !path.isEmpty
    }

    public static func parseAnyProxyUri(_ raw: String) -> (name: String?, config: ProxyConfigModel)? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let lower = trimmed.lowercased()

        func cleanHost(_ h: String) -> String {
            h.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        }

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

        if lower.hasPrefix("vless://") {
            guard let comp = URLComponents(string: trimmed), let host = comp.host, !host.isEmpty else { return nil }
            let port = comp.port ?? 443
            guard (1...65535).contains(port) else { return nil }
            let label = comp.fragment?.removingPercentEncoding
            let cfg = ProxyConfigModel(protocolType: .vless, rawUri: trimmed, host: cleanHost(host), port: port)
            return (label, cfg)
        }

        if lower.hasPrefix("trojan://") {
            guard let comp = URLComponents(string: trimmed), let host = comp.host, !host.isEmpty else { return nil }
            let port = comp.port ?? 443
            guard (1...65535).contains(port) else { return nil }
            let label = comp.fragment?.removingPercentEncoding
            let cfg = ProxyConfigModel(protocolType: .trojan, rawUri: trimmed, host: cleanHost(host), port: port)
            return (label, cfg)
        }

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

    /// Real end-to-end HTTP 204 latency test (ms) through a SOCKS5 (RFC 1928/1929) or HTTP proxy using zero-bloat POSIX sockets.
    public static func probeHttp204ViaProxy(
        proxyHost: String,
        proxyPort: Int,
        isHttpProxy: Bool,
        username: String = "",
        password: String = "",
        timeoutMs: Int = 3500
    ) -> Int? {
        let cleanHost = proxyHost.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        guard !cleanHost.isEmpty, (1...65535).contains(proxyPort) else { return nil }

        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = SOCK_STREAM
        hints.ai_protocol = IPPROTO_TCP
        var res: UnsafeMutablePointer<addrinfo>?
        let portStr = String(proxyPort)
        let gai = cleanHost.withCString { hPtr in
            portStr.withCString { pPtr in
                getaddrinfo(hPtr, pPtr, &hints, &res)
            }
        }
        guard gai == 0, let firstAddr = res else { return nil }
        defer { freeaddrinfo(res) }

        let startNs = DispatchTime.now().uptimeNanoseconds
        let deadlineNs = startNs + UInt64(max(500, timeoutMs)) * 1_000_000

        func remainingMs() -> Int32 {
            let now = DispatchTime.now().uptimeNanoseconds
            if now >= deadlineNs { return 0 }
            return Int32(min(UInt64(Int32.max), (deadlineNs - now) / 1_000_000))
        }

        var connectedFd: Int32 = -1
        var cur: UnsafeMutablePointer<addrinfo>? = firstAddr
        while let ai = cur {
            defer { cur = ai.pointee.ai_next }
            let rem = remainingMs()
            if rem <= 0 { break }

            let fd = socket(ai.pointee.ai_family, ai.pointee.ai_socktype, ai.pointee.ai_protocol)
            if fd < 0 { continue }

            var one: Int32 = 1
            setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
            let flags = fcntl(fd, F_GETFL, 0)
            _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)

            let rc = connect(fd, ai.pointee.ai_addr, ai.pointee.ai_addrlen)
            if rc == 0 {
                _ = fcntl(fd, F_SETFL, flags)
                connectedFd = fd
                break
            }
            if errno == EINPROGRESS {
                var pfd = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
                let pr = poll(&pfd, 1, min(rem, 2200))
                if pr > 0 && (pfd.revents & Int16(POLLOUT)) != 0 {
                    var soErr: Int32 = 0
                    var len = socklen_t(MemoryLayout<Int32>.size)
                    if getsockopt(fd, SOL_SOCKET, SO_ERROR, &soErr, &len) == 0 && soErr == 0 {
                        _ = fcntl(fd, F_SETFL, flags)
                        connectedFd = fd
                        break
                    }
                }
            }
            close(fd)
        }

        guard connectedFd >= 0 else { return nil }
        defer { close(connectedFd) }

        func applySocketTimeout(_ ms: Int32) {
            let clamped = max(250, ms)
            var tv = timeval(tv_sec: Int(clamped / 1000), tv_usec: Int32((clamped % 1000) * 1000))
            setsockopt(connectedFd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
            setsockopt(connectedFd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        }

        func writeAll(_ bytes: [UInt8]) -> Bool {
            applySocketTimeout(remainingMs())
            var sent = 0
            while sent < bytes.count {
                if remainingMs() <= 0 { return false }
                let n = bytes.withUnsafeBytes { rawBuf -> Int in
                    guard let base = rawBuf.baseAddress else { return -1 }
                    return send(connectedFd, base.advanced(by: sent), bytes.count - sent, 0)
                }
                if n <= 0 { return false }
                sent += n
            }
            return true
        }

        func readExact(_ count: Int) -> [UInt8]? {
            applySocketTimeout(remainingMs())
            var out = [UInt8](repeating: 0, count: count)
            var got = 0
            while got < count {
                if remainingMs() <= 0 { return nil }
                let n = out.withUnsafeMutableBytes { rawBuf -> Int in
                    guard let base = rawBuf.baseAddress else { return -1 }
                    return recv(connectedFd, base.advanced(by: got), count - got, 0)
                }
                if n <= 0 { return nil }
                got += n
            }
            return out
        }

        func readFirstHttpStatus() -> Int? {
            applySocketTimeout(remainingMs())
            var buf = [UInt8](repeating: 0, count: 256)
            var total = 0
            while total < 64 {
                if remainingMs() <= 0 { return nil }
                let n = buf.withUnsafeMutableBytes { rawBuf -> Int in
                    guard let base = rawBuf.baseAddress else { return -1 }
                    return recv(connectedFd, base.advanced(by: total), 256 - total, 0)
                }
                if n <= 0 { break }
                total += n
                if let str = String(bytes: buf[0..<total], encoding: .isoLatin1),
                   str.contains("\r\n") || total >= 16 {
                    let firstLine = str.components(separatedBy: "\r\n").first ?? str
                    let parts = firstLine.split(separator: " ")
                    if parts.count >= 2, parts[0].uppercased().hasPrefix("HTTP/"), let code = Int(parts[1]) {
                        return code
                    }
                    break
                }
            }
            return nil
        }

        let targetHost = "cp.cloudflare.com"
        if isHttpProxy {
            var authHeader = ""
            if !username.isEmpty || !password.isEmpty {
                if let d = "\(username):\(password)".data(using: .utf8) {
                    authHeader = "Proxy-Authorization: Basic \(d.base64EncodedString())\r\n"
                }
            }
            let req = "GET http://\(targetHost)/generate_204 HTTP/1.1\r\nHost: \(targetHost)\r\nUser-Agent: Proxyan/5.4\r\n\(authHeader)Connection: close\r\n\r\n"
            guard writeAll(Array(req.utf8)), let code = readFirstHttpStatus(), (200...399).contains(code) else {
                return nil
            }
        } else {
            let hasAuth = !username.isEmpty || !password.isEmpty
            let greeting: [UInt8] = hasAuth ? [0x05, 0x02, 0x00, 0x02] : [0x05, 0x01, 0x00]
            guard writeAll(greeting), let methodResp = readExact(2), methodResp[0] == 0x05 else {
                return nil
            }
            if methodResp[1] == 0x02 {
                let uBytes = Array(username.utf8)
                let pBytes = Array(password.utf8)
                guard uBytes.count <= 255, pBytes.count <= 255 else { return nil }
                var authPkt: [UInt8] = [0x01, UInt8(uBytes.count)]
                authPkt.append(contentsOf: uBytes)
                authPkt.append(UInt8(pBytes.count))
                authPkt.append(contentsOf: pBytes)
                guard writeAll(authPkt), let authResp = readExact(2), authResp[1] == 0x00 else {
                    return nil
                }
            } else if methodResp[1] != 0x00 {
                return nil
            }

            let hostBytes = Array(targetHost.utf8)
            var connReq: [UInt8] = [0x05, 0x01, 0x00, 0x03, UInt8(hostBytes.count)]
            connReq.append(contentsOf: hostBytes)
            connReq.append(contentsOf: [0x00, 0x50]) // port 80
            guard writeAll(connReq), let repHead = readExact(4), repHead[0] == 0x05, repHead[1] == 0x00 else {
                return nil
            }
            switch repHead[3] {
            case 0x01:
                guard readExact(6) != nil else { return nil }
            case 0x04:
                guard readExact(18) != nil else { return nil }
            case 0x03:
                guard let lenByte = readExact(1), readExact(Int(lenByte[0]) + 2) != nil else { return nil }
            default:
                return nil
            }

            let httpReq = "GET /generate_204 HTTP/1.1\r\nHost: \(targetHost)\r\nUser-Agent: Proxyan/5.4\r\nConnection: close\r\n\r\n"
            guard writeAll(Array(httpReq.utf8)), let code = readFirstHttpStatus(), (200...399).contains(code) else {
                return nil
            }
        }

        let elapsedMs = Int((DispatchTime.now().uptimeNanoseconds - startNs) / 1_000_000)
        return max(1, elapsedMs)
    }

    /// Real RFC 5389 STUN UDP round-trip test through the active network/tunnel (verifies UDP/QUIC/Gaming reachability & external UDP IP:Port).
    public static func probeStunUdp(timeoutMs: Int = 2600) -> (rttMs: Int, mappedEndpoint: String)? {
        let stunServers: [(host: String, port: Int)] = [
            ("stun.cloudflare.com", 3478),
            ("stun.l.google.com", 19302)
        ]
        for srv in stunServers {
            if let res = probeSingleStun(host: srv.host, port: srv.port, timeoutMs: timeoutMs) {
                return res
            }
        }
        return nil
    }

    private static func probeSingleStun(host: String, port: Int, timeoutMs: Int) -> (rttMs: Int, mappedEndpoint: String)? {
        var hints = addrinfo()
        hints.ai_family = AF_INET
        hints.ai_socktype = SOCK_DGRAM
        hints.ai_protocol = IPPROTO_UDP
        var res: UnsafeMutablePointer<addrinfo>?
        let portStr = String(port)
        let gai = host.withCString { hPtr in
            portStr.withCString { pPtr in
                getaddrinfo(hPtr, pPtr, &hints, &res)
            }
        }
        guard gai == 0, let ai = res else { return nil }
        defer { freeaddrinfo(res) }

        let fd = socket(ai.pointee.ai_family, ai.pointee.ai_socktype, ai.pointee.ai_protocol)
        guard fd >= 0 else { return nil }
        defer { close(fd) }

        let clamped = max(500, timeoutMs)
        var tv = timeval(tv_sec: Int(clamped / 1000), tv_usec: Int32((clamped % 1000) * 1000))
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

        // Build 20-byte RFC 5389 STUN Binding Request
        var req = [UInt8](repeating: 0, count: 20)
        req[0] = 0x00
        req[1] = 0x01 // Binding Request
        req[2] = 0x00
        req[3] = 0x00 // Length 0
        req[4] = 0x21
        req[5] = 0x12
        req[6] = 0xA4
        req[7] = 0x42 // Magic Cookie
        for i in 8..<20 {
            req[i] = UInt8.random(in: 0...255)
        }

        let startNs = DispatchTime.now().uptimeNanoseconds
        let sent = req.withUnsafeBytes { rawBuf -> Int in
            guard let base = rawBuf.baseAddress else { return -1 }
            return sendto(fd, base, 20, 0, ai.pointee.ai_addr, ai.pointee.ai_addrlen)
        }
        guard sent == 20 else { return nil }

        var resp = [UInt8](repeating: 0, count: 256)
        let got = resp.withUnsafeMutableBytes { rawBuf -> Int in
            guard let base = rawBuf.baseAddress else { return -1 }
            return recv(fd, base, 256, 0)
        }
        guard got >= 20, resp[0] == 0x01, resp[1] == 0x01 else { return nil }
        for i in 8..<20 where resp[i] != req[i] {
            return nil
        }

        let rttMs = max(1, Int((DispatchTime.now().uptimeNanoseconds - startNs) / 1_000_000))
        let msgLen = min(got - 20, (Int(resp[2]) << 8) | Int(resp[3]))
        var offset = 20
        var mappedEndpoint = "UDP OK"

        while offset + 4 <= 20 + msgLen {
            let attrType = (Int(resp[offset]) << 8) | Int(resp[offset + 1])
            let attrLen = (Int(resp[offset + 2]) << 8) | Int(resp[offset + 3])
            let valStart = offset + 4
            if valStart + attrLen <= got {
                if attrType == 0x0020 && attrLen >= 8 && resp[valStart + 1] == 0x01 {
                    // XOR-MAPPED-ADDRESS (IPv4)
                    let xPort = ((Int(resp[valStart + 2]) << 8) | Int(resp[valStart + 3])) ^ 0x2112
                    let b1 = resp[valStart + 4] ^ 0x21
                    let b2 = resp[valStart + 5] ^ 0x12
                    let b3 = resp[valStart + 6] ^ 0xA4
                    let b4 = resp[valStart + 7] ^ 0x42
                    mappedEndpoint = "\(b1).\(b2).\(b3).\(b4):\(xPort)"
                    break
                } else if attrType == 0x0001 && attrLen >= 8 && resp[valStart + 1] == 0x01 {
                    // MAPPED-ADDRESS (IPv4)
                    let mPort = (Int(resp[valStart + 2]) << 8) | Int(resp[valStart + 3])
                    mappedEndpoint = "\(resp[valStart + 4]).\(resp[valStart + 5]).\(resp[valStart + 6]).\(resp[valStart + 7]):\(mPort)"
                }
            }
            let padded = (attrLen + 3) & ~3
            offset = valStart + padded
        }
        return (rttMs, mappedEndpoint)
    }

    // MARK: - v5.6 Privacy, MTU Probe, Schedule & Blocklist Parsers

    public static func isCurrentScheduleActive(
        startMinute: Int,
        endMinute: Int,
        date: Date = Date(),
        calendar: Calendar = .current
    ) -> Bool {
        let comps = calendar.dateComponents([.hour, .minute], from: date)
        let nowMin = (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
        let start = max(0, min(1439, startMinute))
        let end = max(0, min(1439, endMinute))
        if start == end { return true }
        if start < end { return nowMin >= start && nowMin < end }
        // Overnight range (e.g. 23:00 -> 07:00)
        return nowMin >= start || nowMin < end
    }

    /// Real path-MTU probe using UDP `IP_DONTFRAG` binary search (1280...1500) to detect MTU ceiling.
    /// Returns the largest unfragmented payload MTU that did not fail with EMSGSIZE, and recommended TUN MTU (`found - 40` clamped 1280...1460).
    public static func probePathMtu(
        targetHost: String = "1.1.1.1",
        targetPort: Int = 443,
        timeoutMs: Int = 800
    ) -> (detectedMtu: Int, recommendedTunMtu: Int)? {
        var hints = addrinfo()
        hints.ai_family = AF_INET
        hints.ai_socktype = SOCK_DGRAM
        hints.ai_protocol = IPPROTO_UDP
        var res: UnsafeMutablePointer<addrinfo>?
        let portStr = String(targetPort)
        let gai = targetHost.withCString { hPtr in
            portStr.withCString { pPtr in
                getaddrinfo(hPtr, pPtr, &hints, &res)
            }
        }
        guard gai == 0, let ai = res else { return nil }
        defer { freeaddrinfo(res) }

        let fd = socket(ai.pointee.ai_family, ai.pointee.ai_socktype, ai.pointee.ai_protocol)
        guard fd >= 0 else { return nil }
        defer { close(fd) }

        var one: Int32 = 1
        // IP_DONTFRAG = 28 on Darwin (iPadOS/iOS/macOS)
        let setDf = setsockopt(fd, IPPROTO_IP, 28, &one, socklen_t(MemoryLayout<Int32>.size)) == 0

        let payload = [UInt8](repeating: 0x5A, count: 1600)
        func trySend(size: Int) -> Bool? {
            let rc = payload.withUnsafeBytes { buf -> Int in
                guard let base = buf.baseAddress else { return -1 }
                return sendto(fd, base, size, 0, ai.pointee.ai_addr, ai.pointee.ai_addrlen)
            }
            if rc > 0 { return true }
            if errno == EMSGSIZE || errno == EINVAL {
                return false
            }
            return nil
        }

        if !setDf {
            // Fallback: test common VPN/gaming MTU sizes by writability
            let candidates = [1500, 1460, 1420, 1400, 1350, 1280]
            for c in candidates {
                if trySend(size: c - 28) == true {
                    return (c, max(1280, min(1460, c - 40)))
                }
            }
            return (1400, 1360)
        }

        // Binary search largest UDP payload (IP+UDP overhead 28) accepted without EMSGSIZE
        var lo = 1280 - 28
        var hi = 1500 - 28
        // First verify 1500 passes; if yes, no fragmentation issue at 1500
        if trySend(size: 1500 - 28) != false {
            return (1500, 1460)
        }
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if trySend(size: mid) == false {
                hi = mid - 1
            } else {
                lo = mid
            }
        }
        let detected = max(1280, lo + 28)
        let recommended = max(1280, min(1460, detected - 40))
        return (detected, recommended)
    }

    /// Parses Hosts (`0.0.0.0 domain`), AdGuard (`||domain^`), and plain domain lines into Xray `domain:` rules.
    public static func parseHostsBlocklist(_ raw: String, maxDomains: Int = 8000) -> [String] {
        var result: [String] = []
        var seen = Set<String>()
        for rawLine in raw.components(separatedBy: .newlines) {
            var line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty || line.hasPrefix("#") || line.hasPrefix("!") || line.hasPrefix("//") { continue }
            if let hashIdx = line.firstIndex(of: "#") {
                line = String(line[..<hashIdx]).trimmingCharacters(in: .whitespaces)
            }
            if line.isEmpty { continue }
            // Hosts format: 0.0.0.0 ads.example.com / 127.0.0.1 ads.example.com
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            var candidate = line
            if parts.count >= 2 {
                let first = String(parts[0])
                if isRawIPAddress(first.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))) {
                    candidate = String(parts[1])
                }
            }
            if candidate.hasPrefix("||") {
                candidate = String(candidate.dropFirst(2))
                if let caret = candidate.firstIndex(of: "^") { candidate = String(candidate[..<caret]) }
            }
            if candidate.hasPrefix("|") { candidate = String(candidate.dropFirst()) }
            if candidate.hasPrefix("@@") { continue }
            if let slash = candidate.firstIndex(of: "/") { candidate = String(candidate[..<slash]) }
            let lower = candidate.lowercased()
            let cleaned = lower.hasPrefix("*.") ? String(lower.dropFirst(2)) : lower
            guard cleaned.contains("."), !cleaned.contains(" "), cleaned.count >= 4 else { continue }
            if isRawIPAddress(cleaned) { continue }
            let rule = "domain:\(cleaned)"
            if !seen.contains(rule) {
                seen.insert(rule)
                result.append(rule)
                if result.count >= maxDomains { break }
            }
        }
        return result
    }

    /// Masks IPs, proxy links, tokens and SNI domains inside logs when user enables privacy log hiding.
    public static func maskLogSecrets(_ text: String) -> String {
        guard !text.isEmpty else { return text }
        var out = text
        let patterns: [(String, String)] = [
            (#"([a-zA-Z][a-zA-Z0-9+.-]*://)([^@\s]+@)?([^\s/]+)"#, "$1***@***"),
            (#"\b(?:\d{1,3}\.){3}\d{1,3}(?::\d+)?\b"#, "***.***.***.***"),
            (#"\b(?:[0-9a-fA-F]{0,4}:){2,7}[0-9a-fA-F]{0,4}\b"#, "[***:IPv6]"),
            (#"(?i)(token|password|passwd|uuid|sni|key|secret)=([^&\s,;]+)"#, "$1=***")
        ]
        for (pattern, replacement) in patterns {
            if let rx = try? NSRegularExpression(pattern: pattern, options: []) {
                let range = NSRange(out.startIndex..<out.endIndex, in: out)
                out = rx.stringByReplacingMatches(in: out, options: [], range: range, withTemplate: replacement)
            }
        }
        return out
    }
}

public enum SharedStore {
    public static let appGroupId = "group.com.proxyan.client"
    public static let tunnelBundleId = "com.proxyan.client.PacketTunnel"

    private static let keyConfig = "proxyan_ios_config_v4"
    private static let keyProfiles = "proxyan_ios_profiles_v4"
    private static let keySubUrl = "proxyan_ios_sub_url"
    private static let keySubQuota = "proxyan_ios_sub_quota"
    private static let keySubGroups = "proxyan_ios_sub_groups_v51"
    private static let keyLifetimeUp = "proxyan_ios_lifetime_up"
    private static let keyLifetimeDown = "proxyan_ios_lifetime_down"
    private static let keyWidgetSnapshot = "proxyan_ios_widget_snapshot_v54"
    private static let keyCustomBlocklist = "proxyan_ios_custom_blocklist_v56"
    private static let keyAppLockEnabled = "proxyan_ios_app_lock_enabled_v56"
    private static let keyAppLockBiometric = "proxyan_ios_app_lock_biometric_v56"
    private static let keyAppLockPinHash = "proxyan_ios_app_lock_pin_hash_v56"
    private static let keyYoutubeApiKey = "proxyan_ios_youtube_api_key_v57"
    private static let keyMusicFavorites = "proxyan_ios_music_favorites_v57"
    private static let keyMusicRecent = "proxyan_ios_music_recent_v61"
    private static let keyMusicPlaylists = "proxyan_ios_music_playlists_v61"
    private static let keyAppThemeMode = "proxyan_ios_theme_mode_v61"
    private static let keyDailyTrafficMap = "proxyan_ios_daily_traffic_v70"
    private static let logFileName = "proxyan_ios.log"
    private static let accessLogFileName = "xray_access.log"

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

    public static func loadSubscriptionGroups() -> [SubscriptionGroup] {
        ioLock.lock()
        if let data = sharedDefaults.data(forKey: keySubGroups),
           let groups = try? JSONDecoder().decode([SubscriptionGroup].self, from: data) {
            ioLock.unlock()
            return groups
        }
        let legacyUrl = (sharedDefaults.string(forKey: keySubUrl) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let legacyQuota: SubscriptionQuota? = {
            guard let d = sharedDefaults.data(forKey: keySubQuota) else { return nil }
            return try? JSONDecoder().decode(SubscriptionQuota.self, from: d)
        }()
        ioLock.unlock()

        if !legacyUrl.isEmpty {
            let hostName = URLComponents(string: legacyUrl)?.host ?? "Gói Sub 1"
            let migrated = [SubscriptionGroup(name: hostName, url: legacyUrl, quota: legacyQuota, nodeCount: 0)]
            saveSubscriptionGroups(migrated)
            return migrated
        }
        return []
    }

    public static func saveSubscriptionGroups(_ groups: [SubscriptionGroup]) {
        guard let data = try? JSONEncoder().encode(groups) else { return }
        ioLock.lock()
        sharedDefaults.set(data, forKey: keySubGroups)
        if let first = groups.first {
            sharedDefaults.set(first.url, forKey: keySubUrl)
            if let q = first.quota, let qData = try? JSONEncoder().encode(q) {
                sharedDefaults.set(qData, forKey: keySubQuota)
            }
        }
        ioLock.unlock()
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

    public static func exportBackupData(
        config: ProxyConfigModel,
        profiles: [SavedProxyProfile],
        subscriptionGroups: [SubscriptionGroup]
    ) -> Data? {
        let payload = ProxyanBackupPayload(
            config: config,
            profiles: profiles,
            subscriptionGroups: subscriptionGroups,
            youtubeApiKey: youtubeApiKey.isEmpty ? nil : youtubeApiKey
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? encoder.encode(payload)
    }

    public static func importBackupData(_ data: Data) throws -> ProxyanBackupPayload {
        let payload = try JSONDecoder().decode(ProxyanBackupPayload.self, from: data)
        guard !payload.profiles.isEmpty || !payload.subscriptionGroups.isEmpty else {
            throw NSError(
                domain: "com.proxyan.client",
                code: 30,
                userInfo: [NSLocalizedDescriptionKey: "File sao lưu không chứa máy chủ hoặc gói Sub nào"]
            )
        }
        saveConfig(payload.config)
        if !payload.profiles.isEmpty {
            saveProfiles(payload.profiles)
        }
        saveSubscriptionGroups(payload.subscriptionGroups)
        if let savedKey = payload.youtubeApiKey?.trimmingCharacters(in: .whitespacesAndNewlines), !savedKey.isEmpty {
            youtubeApiKey = savedKey
        }
        return payload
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
        // v7.0: record into daily traffic history (last 30 days)
        let dayKey = dayKeyFormatter.string(from: Date())
        var dayMap = (sharedDefaults.dictionary(forKey: keyDailyTrafficMap) as? [String: Int64]) ?? [:]
        let prevDay = UInt64(max(0, dayMap[dayKey] ?? 0))
        dayMap[dayKey] = Int64(bitPattern: prevDay &+ deltaUp &+ deltaDown)
        if dayMap.count > 35 {
            let sortedKeys = dayMap.keys.sorted()
            for oldK in sortedKeys.prefix(dayMap.count - 30) { dayMap.removeValue(forKey: oldK) }
        }
        sharedDefaults.set(dayMap, forKey: keyDailyTrafficMap)
        ioLock.unlock()
    }

    private static let dayKeyFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()

    public static func todayTrafficBytes() -> UInt64 {
        ioLock.lock()
        defer { ioLock.unlock() }
        let dayKey = dayKeyFormatter.string(from: Date())
        let dayMap = (sharedDefaults.dictionary(forKey: keyDailyTrafficMap) as? [String: Int64]) ?? [:]
        return UInt64(max(0, dayMap[dayKey] ?? 0))
    }

    public static func lastDaysTrafficBytes(_ days: Int) -> UInt64 {
        ioLock.lock()
        defer { ioLock.unlock() }
        let dayMap = (sharedDefaults.dictionary(forKey: keyDailyTrafficMap) as? [String: Int64]) ?? [:]
        let cal = Calendar.current
        var total: UInt64 = 0
        for offset in 0..<max(1, days) {
            if let d = cal.date(byAdding: .day, value: -offset, to: Date()) {
                let k = dayKeyFormatter.string(from: d)
                total &+= UInt64(max(0, dayMap[k] ?? 0))
            }
        }
        return total
    }

    public static func resetLifetimeTraffic() {
        ioLock.lock()
        sharedDefaults.set(Int64(0), forKey: keyLifetimeUp)
        sharedDefaults.set(Int64(0), forKey: keyLifetimeDown)
        sharedDefaults.removeObject(forKey: keyDailyTrafficMap)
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
        let result = tail.joined(separator: "\n")
        return loadConfig().hideLogSecrets ? NetworkDiagnostics.maskLogSecrets(result) : result
    }

    public static func loadCustomBlocklist() -> String {
        ioLock.lock()
        defer { ioLock.unlock() }
        return sharedDefaults.string(forKey: keyCustomBlocklist) ?? ""
    }

    public static func saveCustomBlocklist(_ raw: String) {
        ioLock.lock()
        sharedDefaults.set(raw, forKey: keyCustomBlocklist)
        ioLock.unlock()
    }

    public static func customBlocklistRuleCount() -> Int {
        return NetworkDiagnostics.parseHostsBlocklist(loadCustomBlocklist()).count
    }

    public static var appLockEnabled: Bool {
        get { ioLock.lock(); defer { ioLock.unlock() }; return sharedDefaults.bool(forKey: keyAppLockEnabled) }
        set { ioLock.lock(); sharedDefaults.set(newValue, forKey: keyAppLockEnabled); ioLock.unlock() }
    }

    public static var appLockBiometricEnabled: Bool {
        get { ioLock.lock(); defer { ioLock.unlock() }; return sharedDefaults.bool(forKey: keyAppLockBiometric) }
        set { ioLock.lock(); sharedDefaults.set(newValue, forKey: keyAppLockBiometric); ioLock.unlock() }
    }

    public static var appLockPinHash: String {
        get { ioLock.lock(); defer { ioLock.unlock() }; return sharedDefaults.string(forKey: keyAppLockPinHash) ?? "" }
        set { ioLock.lock(); sharedDefaults.set(newValue, forKey: keyAppLockPinHash); ioLock.unlock() }
    }

    // MARK: - v7.1 iOS Keychain Vault (survives uninstall & fresh IPA reinstall via TrollStore)

    private static let keychainService = "com.proxyan.client.vault"
    private static let keychainAccessGroup = "TROLLTROLL.com.proxyan.client"

    private static func keychainSave(account: String, data: Data?) {
        func write(withGroup: Bool) -> OSStatus {
            var baseQuery: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: keychainService,
                kSecAttrAccount as String: account
            ]
            if withGroup {
                baseQuery[kSecAttrAccessGroup as String] = keychainAccessGroup
            }
            SecItemDelete(baseQuery as CFDictionary)
            guard let data = data, !data.isEmpty else { return errSecSuccess }
            var addQuery = baseQuery
            addQuery[kSecValueData as String] = data
            addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            return SecItemAdd(addQuery as CFDictionary, nil)
        }
        let status = write(withGroup: true)
        if status != errSecSuccess {
            _ = write(withGroup: false)
        }
    }

    private static func keychainLoad(account: String) -> Data? {
        func read(withGroup: Bool) -> Data? {
            var query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: keychainService,
                kSecAttrAccount as String: account,
                kSecReturnData as String: true,
                kSecMatchLimit as String: kSecMatchLimitOne
            ]
            if withGroup {
                query[kSecAttrAccessGroup as String] = keychainAccessGroup
            }
            var item: CFTypeRef?
            let status = SecItemCopyMatching(query as CFDictionary, &item)
            guard status == errSecSuccess, let data = item as? Data, !data.isEmpty else { return nil }
            return data
        }
        return read(withGroup: true) ?? read(withGroup: false)
    }

    public static var youtubeApiKey: String {
        get {
            ioLock.lock()
            let local = (sharedDefaults.string(forKey: keyYoutubeApiKey) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            ioLock.unlock()
            if !local.isEmpty {
                // Mirror existing key into Keychain once so future uninstall+reinstall preserves it automatically
                if keychainLoad(account: "youtube_api_key") == nil, let d = local.data(using: .utf8) {
                    keychainSave(account: "youtube_api_key", data: d)
                }
                return local
            }
            if let data = keychainLoad(account: "youtube_api_key"),
               let restored = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
               !restored.isEmpty {
                ioLock.lock()
                sharedDefaults.set(restored, forKey: keyYoutubeApiKey)
                ioLock.unlock()
                return restored
            }
            return ""
        }
        set {
            let clean = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            ioLock.lock()
            sharedDefaults.set(clean, forKey: keyYoutubeApiKey)
            ioLock.unlock()
            keychainSave(account: "youtube_api_key", data: clean.isEmpty ? nil : clean.data(using: .utf8))
        }
    }

    public static func loadMusicFavorites() -> [MusicTrack] {
        ioLock.lock()
        let localData = sharedDefaults.data(forKey: keyMusicFavorites)
        ioLock.unlock()
        if let data = localData,
           let list = try? JSONDecoder().decode([MusicTrack].self, from: data),
           !list.isEmpty {
            return list
        }
        if let kcData = keychainLoad(account: "music_favorites"),
           let list = try? JSONDecoder().decode([MusicTrack].self, from: kcData),
           !list.isEmpty {
            ioLock.lock()
            sharedDefaults.set(kcData, forKey: keyMusicFavorites)
            ioLock.unlock()
            return list
        }
        return []
    }

    public static func saveMusicFavorites(_ tracks: [MusicTrack]) {
        guard let data = try? JSONEncoder().encode(tracks) else { return }
        ioLock.lock()
        sharedDefaults.set(data, forKey: keyMusicFavorites)
        ioLock.unlock()
        if data.count <= 65536 {
            keychainSave(account: "music_favorites", data: tracks.isEmpty ? nil : data)
        }
    }

    public static func loadMusicRecent() -> [MusicTrack] {
        ioLock.lock()
        defer { ioLock.unlock() }
        guard let data = sharedDefaults.data(forKey: keyMusicRecent),
              let list = try? JSONDecoder().decode([MusicTrack].self, from: data) else {
            return []
        }
        return list
    }

    public static func recordMusicRecent(_ track: MusicTrack) {
        var list = loadMusicRecent()
        list.removeAll { $0.id == track.id }
        list.insert(track, at: 0)
        if list.count > 30 { list = Array(list.prefix(30)) }
        guard let data = try? JSONEncoder().encode(list) else { return }
        ioLock.lock()
        sharedDefaults.set(data, forKey: keyMusicRecent)
        ioLock.unlock()
    }

    public static func loadMusicPlaylists() -> [MusicPlaylist] {
        ioLock.lock()
        let localData = sharedDefaults.data(forKey: keyMusicPlaylists)
        ioLock.unlock()
        if let data = localData,
           let list = try? JSONDecoder().decode([MusicPlaylist].self, from: data),
           !list.isEmpty {
            return list
        }
        if let kcData = keychainLoad(account: "music_playlists"),
           let list = try? JSONDecoder().decode([MusicPlaylist].self, from: kcData),
           !list.isEmpty {
            ioLock.lock()
            sharedDefaults.set(kcData, forKey: keyMusicPlaylists)
            ioLock.unlock()
            return list
        }
        return []
    }

    public static func saveMusicPlaylists(_ lists: [MusicPlaylist]) {
        guard let data = try? JSONEncoder().encode(lists) else { return }
        ioLock.lock()
        sharedDefaults.set(data, forKey: keyMusicPlaylists)
        ioLock.unlock()
        if data.count <= 65536 {
            keychainSave(account: "music_playlists", data: lists.isEmpty ? nil : data)
        }
    }

    public static var appThemeMode: AppThemeMode {
        get {
            ioLock.lock()
            defer { ioLock.unlock() }
            let raw = sharedDefaults.string(forKey: keyAppThemeMode) ?? "midnight"
            return AppThemeMode(rawValue: raw) ?? .midnight
        }
        set {
            ioLock.lock()
            sharedDefaults.set(newValue.rawValue, forKey: keyAppThemeMode)
            ioLock.unlock()
        }
    }

    // MARK: - v6.1 Cross-Platform AES-256-GCM Encrypted Backup (iOS <-> Android)

    private static func deriveBackupKey(password: String, salt: Data) -> SymmetricKey {
        var hash = Data(SHA256.hash(data: salt + Data(password.utf8)))
        for _ in 0..<4096 {
            hash = Data(SHA256.hash(data: hash + salt))
        }
        return SymmetricKey(data: hash)
    }

    public static func isEncryptedBackup(_ raw: String) -> Bool {
        guard let d = raw.trimmingCharacters(in: .whitespacesAndNewlines).data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else {
            return false
        }
        return (obj["proxyan_encrypted"] as? Bool) == true
    }

    public static func encryptBackupJson(_ plainJson: String, password: String) throws -> String {
        let pwd = password.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !pwd.isEmpty else {
            throw NSError(domain: "com.proxyan.client", code: 90, userInfo: [NSLocalizedDescriptionKey: "Vui lòng nhập mật khẩu mã hóa."])
        }
        var saltBytes = [UInt8](repeating: 0, count: 16)
        _ = SecRandomCopyBytes(kSecRandomDefault, saltBytes.count, &saltBytes)
        let salt = Data(saltBytes)
        let key = deriveBackupKey(password: pwd, salt: salt)
        let sealed = try AES.GCM.seal(Data(plainJson.utf8), using: key)
        let nonceData = Data(sealed.nonce)
        let combinedCipherAndTag = sealed.ciphertext + sealed.tag
        let envelope: [String: Any] = [
            "proxyan_encrypted": true,
            "v": 1,
            "salt": salt.base64EncodedString(),
            "iv": nonceData.base64EncodedString(),
            "data": combinedCipherAndTag.base64EncodedString()
        ]
        let outData = try JSONSerialization.data(withJSONObject: envelope, options: [.prettyPrinted])
        return String(data: outData, encoding: .utf8) ?? "{}"
    }

    public static func decryptBackupJson(_ encryptedJson: String, password: String) throws -> String {
        guard let d = encryptedJson.trimmingCharacters(in: .whitespacesAndNewlines).data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let saltB64 = obj["salt"] as? String,
              let ivB64 = obj["iv"] as? String,
              let dataB64 = obj["data"] as? String,
              let salt = Data(base64Encoded: saltB64),
              let iv = Data(base64Encoded: ivB64),
              let combined = Data(base64Encoded: dataB64),
              combined.count > 16 else {
            throw NSError(domain: "com.proxyan.client", code: 91, userInfo: [NSLocalizedDescriptionKey: "File sao lưu mã hóa không hợp lệ."])
        }
        let key = deriveBackupKey(password: password.trimmingCharacters(in: .whitespacesAndNewlines), salt: salt)
        let nonce = try AES.GCM.Nonce(data: iv)
        let ct = combined.prefix(combined.count - 16)
        let tag = combined.suffix(16)
        let box = try AES.GCM.SealedBox(nonce: nonce, ciphertext: ct, tag: tag)
        let plain = try AES.GCM.open(box, using: key)
        guard let str = String(data: plain, encoding: .utf8) else {
            throw NSError(domain: "com.proxyan.client", code: 92, userInfo: [NSLocalizedDescriptionKey: "Không giải mã được nội dung UTF-8."])
        }
        return str
    }

    public static let defaultAdFreeRadioStations: [MusicTrack] = [
        MusicTrack(id: "radio_groove", title: "Groove Salad — Chill / Ambient", channel: "SomaFM • Không quảng cáo 24/7", streamUrl: "https://ice1.somafm.com/groovesalad-128-mp3", isLiveRadio: true),
        MusicTrack(id: "radio_lofi", title: "Lush — Lofi & Mellow Vocals", channel: "SomaFM • Không quảng cáo 24/7", streamUrl: "https://ice1.somafm.com/lush-128-mp3", isLiveRadio: true),
        MusicTrack(id: "radio_synth", title: "Vaporwaves — Synthwave / Focus", channel: "SomaFM • Không quảng cáo 24/7", streamUrl: "https://ice1.somafm.com/vaporwaves-128-mp3", isLiveRadio: true),
        MusicTrack(id: "radio_drone", title: "Deep Space One — Học tập & Ngủ", channel: "SomaFM • Không quảng cáo 24/7", streamUrl: "https://ice1.somafm.com/deepspaceone-128-mp3", isLiveRadio: true),
        MusicTrack(id: "radio_jazz", title: "Sonic Universe — Jazz / Nu-Jazz", channel: "SomaFM • Không quảng cáo 24/7", streamUrl: "https://ice1.somafm.com/sonicuniverse-128-mp3", isLiveRadio: true),
        MusicTrack(id: "radio_pop", title: "PopTron — Indie Pop / Electro", channel: "SomaFM • Không quảng cáo 24/7", streamUrl: "https://ice1.somafm.com/poptron-128-mp3", isLiveRadio: true)
    ]

    public static var trafficAccessLogPath: String? {
        if let groupUrl = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupId) {
            return groupUrl.appendingPathComponent(accessLogFileName).path
        }
        return FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?
            .appendingPathComponent(accessLogFileName).path
    }

    public static func clearTrafficRecords() {
        guard let path = trafficAccessLogPath else { return }
        try? "".write(toFile: path, atomically: true, encoding: .utf8)
    }

    public static func readTrafficRecords(maxItems: Int = 80) -> [TrafficRecord] {
        guard let path = trafficAccessLogPath,
              FileManager.default.fileExists(atPath: path),
              let data = try? Data(contentsOf: URL(fileURLWithPath: path)) else {
            return []
        }
        // Keep file bounded so memory stays tiny
        let sliceData: Data
        if data.count > 96 * 1024 {
            sliceData = data.suffix(64 * 1024)
            try? sliceData.write(to: URL(fileURLWithPath: path), options: .atomic)
        } else {
            sliceData = data
        }
        guard let raw = String(data: sliceData, encoding: .utf8) else { return [] }
        return parseXrayAccessLog(raw, maxItems: maxItems)
    }

    public static func parseXrayAccessLog(_ raw: String, maxItems: Int = 80) -> [TrafficRecord] {
        var records: [TrafficRecord] = []
        let lines = raw.split(separator: "\n", omittingEmptySubsequences: true)
        for lineSub in lines.reversed() {
            let line = String(lineSub)
            guard let accRange = line.range(of: "accepted ") else { continue }
            // Example: 2026/01/02 12:34:56.123456 from 127.0.0.1:51234 accepted tcp:example.com:443 [socks-in -> proxy]
            let timePart = line.split(separator: " ").dropFirst().first.map { String($0.prefix(8)) } ?? ""
            let afterAcc = String(line[accRange.upperBound...])
            guard let spaceIdx = afterAcc.firstIndex(of: " ") else { continue }
            let target = String(afterAcc[..<spaceIdx])
            let targetParts = target.split(separator: ":", maxSplits: 1)
            let proto: String
            let hostPort: String
            if targetParts.count == 2 && (targetParts[0] == "tcp" || targetParts[0] == "udp") {
                proto = String(targetParts[0]).uppercased()
                hostPort = String(targetParts[1])
            } else {
                proto = "TCP"
                hostPort = target
            }
            var host = hostPort
            var port = ""
            if let lastColon = hostPort.lastIndex(of: ":") {
                host = String(hostPort[..<lastColon]).trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
                port = String(hostPort[hostPort.index(after: lastColon)...])
            }
            var outbound = "proxy"
            if let arrow = afterAcc.range(of: "-> ") {
                let tail = afterAcc[arrow.upperBound...]
                outbound = String(tail.prefix(while: { $0 != "]" && $0 != " " && $0 != "\r" }))
            } else if let arrow2 = afterAcc.range(of: ">> ") {
                let tail = afterAcc[arrow2.upperBound...]
                outbound = String(tail.prefix(while: { $0 != "]" && $0 != " " && $0 != "\r" }))
            }
            if host.isEmpty || host == "127.0.0.1" { continue }
            records.append(TrafficRecord(time: timePart, host: host, port: port, proto: proto, outboundTag: outbound))
            if records.count >= maxItems { break }
        }
        return records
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

    public static func loadWidgetSnapshot() -> WidgetStatusSnapshot {
        ioLock.lock()
        let raw = sharedDefaults.data(forKey: keyWidgetSnapshot)
        ioLock.unlock()
        if let data = raw,
           let snap = try? JSONDecoder().decode(WidgetStatusSnapshot.self, from: data) {
            return snap
        }
        let cfg = loadConfig()
        let profs = loadProfiles()
        let match = profs.first(where: {
            $0.config.protocolType == cfg.protocolType &&
            (($0.config.protocolType.usesXrayCore && !$0.config.rawUri.isEmpty) ? ($0.config.rawUri == cfg.rawUri) : ($0.config.host == cfg.host && $0.config.port == cfg.port))
        })
        return WidgetStatusSnapshot(
            isConnected: false,
            serverName: match?.displayFlagAndName ?? "🌐 \(cfg.protocolType.badge) \(cfg.host)",
            protocolBadge: cfg.protocolType.badge,
            endpoint: "\(cfg.host):\(cfg.port)",
            routingLabel: cfg.routingMode.shortLabel
        )
    }

    public static func saveWidgetSnapshot(_ snapshot: WidgetStatusSnapshot) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        ioLock.lock()
        sharedDefaults.set(data, forKey: keyWidgetSnapshot)
        ioLock.unlock()
    }

    public static func syncWidgetState(
        isConnected: Bool? = nil,
        config: ProxyConfigModel? = nil,
        publicIp: String? = nil,
        country: String? = nil
    ) {
        let prev = loadWidgetSnapshot()
        let cfg = config ?? loadConfig()
        let profs = loadProfiles()
        let match = profs.first(where: {
            $0.config.protocolType == cfg.protocolType &&
            (($0.config.protocolType.usesXrayCore && !$0.config.rawUri.isEmpty) ? ($0.config.rawUri == cfg.rawUri) : ($0.config.host == cfg.host && $0.config.port == cfg.port))
        })
        var dpiParts: [String] = []
        let cleanNodeSni = cfg.nodeSpoofSni.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanNodeSni.isEmpty {
            dpiParts.append("SNI:\(cleanNodeSni)")
        } else if cfg.enableSpoofSni && !cfg.spoofSni.trimmingCharacters(in: .whitespaces).isEmpty {
            dpiParts.append("SNI:\(cfg.spoofSni.trimmingCharacters(in: .whitespaces))")
        } else if cfg.autoSpoofSni {
            dpiParts.append("AutoSpoof")
        }
        if cfg.enableTlsFragment {
            dpiParts.append("Frag")
        }
        let next = WidgetStatusSnapshot(
            isConnected: isConnected ?? prev.isConnected,
            serverName: match?.displayFlagAndName ?? "🌐 \(cfg.protocolType.badge) \(cfg.host)",
            protocolBadge: cfg.protocolType.badge,
            endpoint: "\(cfg.host):\(cfg.port)",
            routingLabel: cfg.routingMode.shortLabel,
            publicIp: publicIp ?? prev.publicIp,
            country: country ?? prev.country,
            dpiBadge: dpiParts.joined(separator: "•"),
            updatedAtEpoch: Date().timeIntervalSince1970
        )
        saveWidgetSnapshot(next)
    }
}

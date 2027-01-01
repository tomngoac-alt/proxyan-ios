import Darwin
import Foundation
import LibXray

/// Thread-safe Swift bridge to official XTLS/libXray (Xray-core v26) via CGoInvoke / CGoFree.
/// Note: libXray iOS runtime already enforces GOMEMLIMIT=30MB, GOGC=10, and 1s FreeOSMemory.
public enum XrayBridge {
    private static let cgoLock = NSLock()
    private static let initOnce: Void = {
        setenv("GOGC", "30", 1)
        setenv("GOMEMLIMIT", "30MiB", 1)
    }()

    /// Max configs accepted by XTLS/libXray pingBatch per call
    public static let maxPingBatchConfigs = 5

    public static func configureLowMemory() {
        _ = initOnce
    }

    /// Global & Vietnamese ad/tracker blocklist (runs before VN bypass so ads on .vn sites are also blocked).
    /// Excludes deep-link/auth domains so shopping & banking apps never break.
    private static let adDomainBlocklist: [String] = [
        "domain:doubleclick.net",
        "domain:googlesyndication.com",
        "domain:googleadservices.com",
        "domain:adservice.google.com",
        "domain:ads.youtube.com",
        "domain:adnxs.com",
        "domain:criteo.com",
        "domain:taboola.com",
        "domain:outbrain.com",
        "domain:scorecardresearch.com",
        "domain:popads.net",
        "domain:adcolony.com",
        "domain:mopub.com",
        "domain:amazon-adsystem.com",
        "domain:app-measurement.com",
        "domain:adsrvr.org",
        "domain:unityads.unity3d.com",
        "domain:applovin.com",
        "domain:vungle.com",
        "domain:ironsrc.com",
        "domain:chartboost.com",
        "domain:inmobi.com",
        "domain:propellerads.com",
        "domain:exoclick.com",
        "domain:juicyads.com",
        "domain:adtima.vn",
        "domain:admicro.vn",
        "domain:ants.vn",
        "domain:eclick.vn",
        "domain:novanet.vn",
        "domain:ambientdigitalgroup.com"
    ]

    /// Ultra-lightweight (<10 KB RAM, zero geosite.dat) Vietnamese direct-routing rules:
    /// `domain:vn` covers all `.vn`, `.com.vn`, `.gov.vn` (VNeID/DVC), `.edu.vn`, `.net.vn`,
    /// plus major VN banking, e-wallet, messaging, news, OTT & e-commerce services on `.com`/`.net`/`.me`/`.io`.
    private static let vnDirectDomainRules: [String] = [
        "domain:vn",
        "domain:zalo.me",
        "domain:zaloapp.com",
        "domain:znews.vn",
        "domain:mservice.io",
        "domain:techcombank.com",
        "domain:vnexpress.net",
        "domain:vnecdn.net",
        "domain:fptplay.net",
        "domain:coccoc.com",
        "domain:shopeemobile.com",
        "domain:tikicdn.com",
        "domain:xanhsm.com",
        "domain:ahamove.com"
    ]

    /// Equivalent exception patterns for native iOS `NEProxySettings.exceptionList` (HTTP mode).
    public static let httpModeVnExceptionDomains: [String] = [
        "*.vn",
        "zalo.me", "*.zalo.me",
        "zaloapp.com", "*.zaloapp.com",
        "znews.vn", "*.znews.vn",
        "mservice.io", "*.mservice.io",
        "techcombank.com", "*.techcombank.com",
        "vnexpress.net", "*.vnexpress.net",
        "vnecdn.net", "*.vnecdn.net",
        "fptplay.net", "*.fptplay.net",
        "coccoc.com", "*.coccoc.com",
        "shopeemobile.com", "*.shopeemobile.com",
        "tikicdn.com", "*.tikicdn.com",
        "xanhsm.com", "*.xanhsm.com",
        "ahamove.com", "*.ahamove.com"
    ]

    public static func invoke(method: String, payload: [String: Any]? = nil) -> (success: Bool, data: Any?, error: String?) {
        configureLowMemory()
        var req: [String: Any] = [
            "apiVersion": 3,
            "method": method
        ]
        if let payload = payload {
            req["payload"] = payload
        }
        guard let reqData = try? JSONSerialization.data(withJSONObject: req),
              let reqStr = String(data: reqData, encoding: .utf8) else {
            return (false, nil, "Lỗi mã hóa yêu cầu JSON")
        }

        cgoLock.lock()
        let rawResponse: String = reqStr.withCString { cStr in
            guard let ptr = CGoInvoke(UnsafeMutablePointer(mutating: cStr)) else {
                return "{\"success\":false,\"error\":\"CGoInvoke returned nil\"}"
            }
            defer { CGoFree(ptr) }
            return String(cString: ptr)
        }
        cgoLock.unlock()

        guard let respData = rawResponse.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: respData) as? [String: Any] else {
            return (false, nil, "Phản hồi LibXray không hợp lệ")
        }

        let ok = (obj["success"] as? Bool) ?? false
        let err = obj["error"] as? String
        return (ok, obj["data"], err)
    }

    public static func xrayVersion() -> String {
        let res = invoke(method: "xrayVersion")
        if res.success, let dict = res.data as? [String: Any], let ver = dict["version"] as? String {
            return ver
        }
        return "Xray-core"
    }

    public static func isXrayRunning() -> Bool {
        let res = invoke(method: "getXrayState")
        if res.success, let dict = res.data as? [String: Any], let running = dict["running"] as? Bool {
            return running
        }
        return false
    }

    public static func resetConnections() {
        _ = invoke(method: "resetConnections")
    }

    /// Converts user-configured DNS list into Xray-core remote DoH URLs (TCP/443 over proxy — works even when UDP is blocked).
    public static func buildRemoteDohServers(from rawList: [String]) -> [String] {
        let cleaned = rawList.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let source = cleaned.isEmpty ? ["1.1.1.1", "8.8.8.8"] : cleaned
        let dohMap: [String: String] = [
            "1.1.1.1": "https://1.1.1.1/dns-query",
            "1.0.0.1": "https://1.0.0.1/dns-query",
            "1.1.1.2": "https://1.1.1.2/dns-query",
            "8.8.8.8": "https://8.8.8.8/dns-query",
            "8.8.4.4": "https://8.8.4.4/dns-query",
            "9.9.9.9": "https://9.9.9.9/dns-query",
            "149.112.112.112": "https://149.112.112.112/dns-query"
        ]
        var result: [String] = []
        for srv in source {
            let lower = srv.lowercased()
            if lower.hasPrefix("https://") || lower.hasPrefix("tcp://") || lower.hasPrefix("udp://") {
                if !result.contains(srv) { result.append(srv) }
            } else if let mapped = dohMap[srv] {
                if !result.contains(mapped) { result.append(mapped) }
            } else {
                // Keep custom raw IP DNS, avoid +local so it routes remotely via proxy
                let clean = lower.replacingOccurrences(of: "udp+local://", with: "")
                    .replacingOccurrences(of: "udp://", with: "")
                if !result.contains(clean) { result.append(clean) }
            }
        }
        return result.isEmpty ? ["https://1.1.1.1/dns-query", "https://8.8.8.8/dns-query"] : result
    }

    private static func extractPrimaryProxyOutbound(from dataDict: [String: Any]) -> [String: Any]? {
        guard let outbounds = dataDict["outbounds"] as? [[String: Any]], !outbounds.isEmpty else {
            return nil
        }
        let nonProxyTags: Set<String> = ["freedom", "blackhole", "dns", "loopback", "loadbalancer"]
        if let first = outbounds.first(where: { ob in
            let proto = ((ob["protocol"] as? String) ?? "").lowercased()
            return !nonProxyTags.contains(proto)
        }) {
            return first
        }
        return outbounds[0]
    }

    private static func tuneOutboundSockopt(_ proxyOutbound: inout [String: Any]) {
        var streamSettings = (proxyOutbound["streamSettings"] as? [String: Any]) ?? [:]
        var sockopt = (streamSettings["sockopt"] as? [String: Any]) ?? [:]
        sockopt["tcpNoDelay"] = true
        sockopt["tcpKeepAliveIdle"] = 45
        sockopt["tcpKeepAliveInterval"] = 15
        streamSettings["sockopt"] = sockopt
        proxyOutbound["streamSettings"] = streamSettings
    }

    /// Converts a share link into a full Xray JSON config with local SOCKS5 inbound (127.0.0.1:socksPort),
    /// remote DoH DNS via proxy (dns-out), bootstrap host resolution (IPv4 + pure IPv6 fallback),
    /// optional ad blocking, Smart VN bypass mode, user bypass domains, LAN bypass, and UDP policy.
    public static func buildXrayConfig(
        fromShareLink link: String,
        socksPort: Int = 10808,
        httpPort: Int = 10809,
        dnsServers: [String] = ["1.1.1.1", "8.8.8.8"],
        bypassLan: Bool = true,
        bypassDomains: [String] = [],
        enableUdp: Bool = true,
        blockAds: Bool = true,
        routingMode: RoutingMode = .global,
        bootstrapHost: String? = nil,
        bootstrapIPs: [String] = [],
        isIPv6OnlyServer: Bool = false
    ) -> Result<String, Error> {
        let conv = invoke(method: "convertShareLinksToXrayJson", payload: ["text": link])
        guard conv.success, let dataDict = conv.data as? [String: Any],
              var proxyOutbound = extractPrimaryProxyOutbound(from: dataDict) else {
            let msg = conv.error ?? "Không thể phân tích link cấu hình"
            return .failure(NSError(domain: "com.proxyan.client", code: 10, userInfo: [NSLocalizedDescriptionKey: msg]))
        }

        proxyOutbound["tag"] = "proxy"
        tuneOutboundSockopt(&proxyOutbound)

        let domainStrategy = isIPv6OnlyServer ? "UseIP" : "UseIPv4"

        let directOutbound: [String: Any] = [
            "tag": "direct",
            "protocol": "freedom",
            "settings": ["domainStrategy": domainStrategy]
        ]
        let blockOutbound: [String: Any] = [
            "tag": "block",
            "protocol": "blackhole",
            "settings": [:]
        ]
        let dnsOutbound: [String: Any] = [
            "tag": "dns-out",
            "protocol": "dns",
            "settings": [:]
        ]

        let socksInbound: [String: Any] = [
            "tag": "socks-in",
            "listen": "127.0.0.1",
            "port": socksPort,
            "protocol": "socks",
            "settings": [
                "auth": "noauth",
                "udp": true
            ],
            "sniffing": [
                "enabled": true,
                "destOverride": ["http", "tls", "quic"],
                "routeOnly": false
            ]
        ]

        var rules: [[String: Any]] = []

        // 1. Optional lightweight ad/tracker blocking (runs BEFORE VN bypass so ads on .vn sites are also blocked)
        if blockAds {
            rules.append([
                "type": "field",
                "domain": adDomainBlocklist,
                "outboundTag": "block"
            ])
        }

        // 2. Smart VN Bypass + User bypass domains -> direct
        var domainRules: [String] = []
        if routingMode == .bypassVN {
            domainRules.append(contentsOf: vnDirectDomainRules)
        }
        for raw in bypassDomains {
            let item = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !item.isEmpty else { continue }
            let rule: String
            if item.hasPrefix("*.") {
                let base = String(item.dropFirst(2))
                guard !base.isEmpty else { continue }
                rule = "domain:\(base)"
            } else if item.hasPrefix(".") {
                let base = String(item.dropFirst(1))
                guard !base.isEmpty else { continue }
                rule = "domain:\(base)"
            } else if item.contains("://"), let host = URLComponents(string: item)?.host {
                rule = "domain:\(host)"
            } else {
                rule = "domain:\(item)"
            }
            if !domainRules.contains(rule) {
                domainRules.append(rule)
            }
        }
        if !domainRules.isEmpty {
            rules.append([
                "type": "field",
                "domain": domainRules,
                "outboundTag": "direct"
            ])
        }

        // 3. LAN bypass -> direct
        if bypassLan {
            rules.append([
                "type": "field",
                "ip": ["10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16", "127.0.0.0/8", "::1/128", "fc00::/7", "fe80::/10"],
                "outboundTag": "direct"
            ])
        }

        // 4. Intercept DNS queries from TUN/SOCKS5 and answer via Xray remote DoH (fast + no UDP loop)
        rules.append([
            "type": "field",
            "inboundTag": ["socks-in"],
            "port": "53",
            "outboundTag": "dns-out"
        ])
        rules.append([
            "type": "field",
            "inboundTag": ["socks-in"],
            "protocol": ["dns"],
            "outboundTag": "dns-out"
        ])

        // 5. Enforce optional UDP blocking AFTER DNS interception
        if !enableUdp {
            rules.append([
                "type": "field",
                "inboundTag": ["socks-in"],
                "network": "udp",
                "outboundTag": "block"
            ])
        }

        let remoteDns = buildRemoteDohServers(from: dnsServers)
        var dnsDict: [String: Any] = [
            "servers": remoteDns,
            "queryStrategy": domainStrategy,
            "enableParallelQuery": true
        ]
        // Bootstrap host mapping prevents circular DNS deadlock for domain-based proxy servers
        if let host = bootstrapHost?.trimmingCharacters(in: .whitespacesAndNewlines),
           !host.isEmpty,
           bootstrapIPs.isEmpty == false {
            var ipOnlyHost = host
            if ipOnlyHost.hasPrefix("[") && ipOnlyHost.hasSuffix("]") {
                ipOnlyHost = String(ipOnlyHost.dropFirst().dropLast())
            }
            var testV4 = in_addr()
            var testV6 = in6_addr()
            let isV4 = ipOnlyHost.withCString { inet_pton(AF_INET, $0, &testV4) == 1 }
            let isV6 = ipOnlyHost.withCString { inet_pton(AF_INET6, $0, &testV6) == 1 }
            if !isV4 && !isV6 {
                dnsDict["hosts"] = [ipOnlyHost: bootstrapIPs]
            }
        }

        let fullConfig: [String: Any] = [
            "log": ["loglevel": "none"],
            "policy": [
                "levels": [
                    "0": [
                        "handshake": 4,
                        "connIdle": 180,
                        "uplinkOnly": 1,
                        "downlinkOnly": 2,
                        "bufferSize": 4
                    ]
                ]
            ],
            "dns": dnsDict,
            "inbounds": [socksInbound],
            "outbounds": [proxyOutbound, directOutbound, blockOutbound, dnsOutbound],
            "routing": [
                "domainStrategy": "AsIs",
                "rules": rules
            ]
        ]

        guard let jsonData = try? JSONSerialization.data(withJSONObject: fullConfig),
              let jsonStr = String(data: jsonData, encoding: .utf8) else {
            return .failure(NSError(domain: "com.proxyan.client", code: 12, userInfo: [NSLocalizedDescriptionKey: "Lỗi tạo Xray JSON"]))
        }
        return .success(jsonStr)
    }

    public static func runXray(xrayJson: String) -> Error? {
        let res = invoke(method: "runXray", payload: ["xrayJson": xrayJson])
        if res.success { return nil }
        return NSError(
            domain: "com.proxyan.client",
            code: 20,
            userInfo: [NSLocalizedDescriptionKey: res.error ?? "Xray-core không thể khởi chạy"]
        )
    }

    public static func stopXray() {
        _ = invoke(method: "stopXray")
    }

    /// Validates a share link via LibXray. Returns nil if valid, or an error description.
    public static func validateShareLink(_ link: String) -> String? {
        let conv = invoke(method: "convertShareLinksToXrayJson", payload: ["text": link])
        if conv.success, let dataDict = conv.data as? [String: Any],
           extractPrimaryProxyOutbound(from: dataDict) != nil {
            return nil
        }
        return conv.error ?? "Link cấu hình không hợp lệ hoặc định dạng chưa được hỗ trợ"
    }

    /// Real end-to-end HTTPS 204 delay test using XTLS/libXray `pingBatch` (up to 5 nodes per single Xray instance).
    /// Returns array aligned with input links; `nil` means failed/timeout.
    public static func pingBatch(
        shareLinks: [String],
        timeoutSec: Int = 4,
        url: String = "https://www.gstatic.com/generate_204"
    ) -> [Int?] {
        guard !shareLinks.isEmpty else { return [] }
        var allResults: [Int?] = Array(repeating: nil, count: shareLinks.count)

        var prepared: [(index: Int, cfgStr: String)] = []
        for (idx, link) in shareLinks.enumerated() {
            let trimmed = link.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let conv = invoke(method: "convertShareLinksToXrayJson", payload: ["text": trimmed])
            guard conv.success, let dataDict = conv.data as? [String: Any],
                  var proxyOutbound = extractPrimaryProxyOutbound(from: dataDict) else {
                continue
            }
            proxyOutbound["tag"] = "proxy"
            tuneOutboundSockopt(&proxyOutbound)
            let pingCfg: [String: Any] = [
                "log": ["loglevel": "none"],
                "outbounds": [proxyOutbound]
            ]
            if let cfgData = try? JSONSerialization.data(withJSONObject: pingCfg),
               let cfgStr = String(data: cfgData, encoding: .utf8) {
                prepared.append((idx, cfgStr))
            }
        }

        var offset = 0
        while offset < prepared.count {
            let end = min(offset + maxPingBatchConfigs, prepared.count)
            let slice = Array(prepared[offset..<end])
            let batchConfigs = slice.map { ["xrayJson": $0.cfgStr, "outboundTag": "proxy"] }

            let res = invoke(method: "pingBatch", payload: [
                "configs": batchConfigs,
                "timeout": timeoutSec,
                "url": url,
                "warm": false
            ])

            if res.success,
               let data = res.data as? [String: Any],
               let results = data["results"] as? [[String: Any]] {
                for (i, first) in results.enumerated() where i < slice.count {
                    let targetIdx = slice[i].index
                    if (first["success"] as? Bool) == true, let delay = first["delay"] as? Int, delay >= 0 {
                        allResults[targetIdx] = max(1, delay)
                    } else if let delayNum = first["delay"] as? NSNumber, first["success"] as? Bool == true {
                        let d = delayNum.intValue
                        allResults[targetIdx] = max(1, d)
                    } else {
                        allResults[targetIdx] = nil
                    }
                }
            }
            offset = end
        }
        return allResults
    }

    /// Single-node wrapper around batch ping (backward-compatible API).
    public static func pingRealDelay(shareLink: String, timeoutSec: Int = 4, url: String = "https://www.gstatic.com/generate_204") -> Int? {
        return pingBatch(shareLinks: [shareLink], timeoutSec: timeoutSec, url: url).first ?? nil
    }
}

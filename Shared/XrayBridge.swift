import Darwin
import Foundation
import LibXray

/// Thread-safe Swift bridge to official XTLS/libXray (Xray-core v26) via CGoInvoke / CGoFree.
/// Applies strict Go GC tuning for iPhone 7 Plus / iOS 15 NetworkExtension 50 MB RAM limit.
public enum XrayBridge {
    private static let initOnce: Void = {
        setenv("GOGC", "50", 1)
        setenv("GOMEMLIMIT", "32MiB", 1)
    }()

    public static func configureLowMemory() {
        _ = initOnce
    }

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

        let rawResponse: String = reqStr.withCString { cStr in
            guard let ptr = CGoInvoke(UnsafeMutablePointer(mutating: cStr)) else {
                return "{\"success\":false,\"error\":\"CGoInvoke returned nil\"}"
            }
            defer { CGoFree(ptr) }
            return String(cString: ptr)
        }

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

    /// Uses official XTLS share-link parser to convert any VLESS/VMess/Trojan/SS/SOCKS link into a full Xray JSON config
    /// with local SOCKS5 (127.0.0.1:socksPort) + HTTP (127.0.0.1:httpPort) inbounds.
    public static func buildXrayConfig(
        fromShareLink link: String,
        socksPort: Int = 10808,
        httpPort: Int = 10809,
        dnsServers: [String] = ["1.1.1.1", "8.8.8.8"],
        bypassLan: Bool = true
    ) -> Result<String, Error> {
        let conv = invoke(method: "convertShareLinksToXrayJson", payload: ["text": link])
        guard conv.success, let dataDict = conv.data as? [String: Any] else {
            let msg = conv.error ?? "Không thể phân tích link cấu hình"
            return .failure(NSError(domain: "com.proxyan.client", code: 10, userInfo: [NSLocalizedDescriptionKey: msg]))
        }

        guard var outbounds = dataDict["outbounds"] as? [[String: Any]], !outbounds.isEmpty else {
            return .failure(NSError(domain: "com.proxyan.client", code: 11, userInfo: [NSLocalizedDescriptionKey: "Link không chứa outbound hợp lệ"]))
        }

        var proxyOutbound = outbounds[0]
        proxyOutbound["tag"] = "proxy"
        // Enable TCP_NODELAY & fast keepalive on outbound socket to eliminate micro-stutters
        var streamSettings = (proxyOutbound["streamSettings"] as? [String: Any]) ?? [:]
        var sockopt = (streamSettings["sockopt"] as? [String: Any]) ?? [:]
        sockopt["tcpNoDelay"] = true
        sockopt["tcpKeepAliveIdle"] = 60
        streamSettings["sockopt"] = sockopt
        proxyOutbound["streamSettings"] = streamSettings

        let directOutbound: [String: Any] = [
            "tag": "direct",
            "protocol": "freedom",
            "settings": ["domainStrategy": "UseIPv4"]
        ]
        let blockOutbound: [String: Any] = [
            "tag": "block",
            "protocol": "blackhole",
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
                "routeOnly": true
            ]
        ]

        let httpInbound: [String: Any] = [
            "tag": "http-in",
            "listen": "127.0.0.1",
            "port": httpPort,
            "protocol": "http",
            "settings": [:]
        ]

        var rules: [[String: Any]] = []
        if bypassLan {
            rules.append([
                "type": "field",
                "ip": ["10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16", "127.0.0.0/8"],
                "outboundTag": "direct"
            ])
        }

        let cleanDns = dnsServers.isEmpty ? ["1.1.1.1", "8.8.8.8"] : dnsServers
        let fullConfig: [String: Any] = [
            "log": ["loglevel": "none"],
            "policy": [
                "levels": [
                    "0": [
                        "handshake": 4,
                        "connIdle": 120,
                        "uplinkOnly": 1,
                        "downlinkOnly": 2,
                        "bufferSize": 4
                    ]
                ]
            ],
            "dns": [
                "servers": cleanDns,
                "queryStrategy": "UseIPv4"
            ],
            "inbounds": [socksInbound],
            "outbounds": [proxyOutbound, directOutbound, blockOutbound],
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

    /// Real end-to-end HTTPS 204 proxy delay test via Xray-core `pingBatch` (just like Shadowrocket / Happ).
    public static func pingRealDelay(shareLink: String, timeoutSec: Int = 4, url: String = "https://www.gstatic.com/generate_204") -> Int? {
        let conv = invoke(method: "convertShareLinksToXrayJson", payload: ["text": shareLink])
        guard conv.success, let dataDict = conv.data as? [String: Any],
              var outbounds = dataDict["outbounds"] as? [[String: Any]], !outbounds.isEmpty else {
            return nil
        }
        var proxyOutbound = outbounds[0]
        proxyOutbound["tag"] = "proxy"
        // Enable TCP_NODELAY & fast keepalive on outbound socket to eliminate micro-stutters
        var streamSettings = (proxyOutbound["streamSettings"] as? [String: Any]) ?? [:]
        var sockopt = (streamSettings["sockopt"] as? [String: Any]) ?? [:]
        sockopt["tcpNoDelay"] = true
        sockopt["tcpKeepAliveIdle"] = 60
        streamSettings["sockopt"] = sockopt
        proxyOutbound["streamSettings"] = streamSettings
        let pingCfg: [String: Any] = [
            "log": ["loglevel": "none"],
            "outbounds": [proxyOutbound]
        ]
        guard let cfgData = try? JSONSerialization.data(withJSONObject: pingCfg),
              let cfgStr = String(data: cfgData, encoding: .utf8) else {
            return nil
        }

        let res = invoke(method: "pingBatch", payload: [
            "configs": [["xrayJson": cfgStr, "outboundTag": "proxy"]],
            "timeout": timeoutSec,
            "url": url,
            "warm": false
        ])

        guard res.success,
              let data = res.data as? [String: Any],
              let results = data["results"] as? [[String: Any]],
              let first = results.first,
              (first["success"] as? Bool) == true,
              let delay = first["delay"] as? Int, delay > 0 else {
            return nil
        }
        return delay
    }
}

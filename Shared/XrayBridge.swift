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

    /// Aggressive blocklist (v5.6): extra trackers, telemetry, malware, phishing & shady VN ad networks.
    private static let aggressiveAdBlocklist: [String] = [
        "domain:googletagmanager.com",
        "domain:google-analytics.com",
        "domain:analytics.google.com",
        "domain:ssl.google-analytics.com",
        "domain:stats.g.doubleclick.net",
        "domain:adservice.google.com.vn",
        "domain:pagead2.googlesyndication.com",
        "domain:tpc.googlesyndication.com",
        "domain:syndication.twitter.com",
        "domain:ads.twitter.com",
        "domain:an.facebook.com",
        "domain:connect.facebook.net",
        "domain:ads.facebook.com",
        "domain:ads.linkedin.com",
        "domain:ads.pinterest.com",
        "domain:ads.tiktok.com",
        "domain:analytics.tiktok.com",
        "domain:log-api.tiktok.com",
        "domain:mon.tiktokv.com",
        "domain:applog.musical.ly",
        "domain:ads.bing.com",
        "domain:ads.yahoo.com",
        "domain:advertising.com",
        "domain:adtechus.com",
        "domain:pubmatic.com",
        "domain:rubiconproject.com",
        "domain:openx.net",
        "domain:casalemedia.com",
        "domain:indexww.com",
        "domain:33across.com",
        "domain:sharethrough.com",
        "domain:spotxchange.com",
        "domain:teads.tv",
        "domain:smartadserver.com",
        "domain:adform.net",
        "domain:flashtalking.com",
        "domain:serving-sys.com",
        "domain:advertising.yahoo.com",
        "domain:adsafeprotected.com",
        "domain:moatads.com",
        "domain:doubleverify.com",
        "domain:quantserve.com",
        "domain:quantcount.com",
        "domain:bluekai.com",
        "domain:demdex.net",
        "domain:omtrdc.net",
        "domain:everesttech.net",
        "domain:krxd.net",
        "domain:adsrvr.org",
        "domain:mathtag.com",
        "domain:simpli.fi",
        "domain:turn.com",
        "domain:tapad.com",
        "domain:zedo.com",
        "domain:adroll.com",
        "domain:bidswitch.net",
        "domain:contextweb.com",
        "domain:gumgum.com",
        "domain:lijit.com",
        "domain:media.net",
        "domain:mgid.com",
        "domain:revcontent.com",
        "domain:zergnet.com",
        "domain:bidvertiser.com",
        "domain:adcash.com",
        "domain:adsterra.com",
        "domain:clickadu.com",
        "domain:hilltopads.net",
        "domain:trafficjunky.net",
        "domain:trafficstars.com",
        "domain:exoClick.com",
        "domain:ad-maven.com",
        "domain:popcash.net",
        "domain:adf.ly",
        "domain:shorte.st",
        "domain:ouo.io",
        "domain:criteo.net",
        "domain:criteo.com",
        "domain:metrika.yandex.ru",
        "domain:an.yandex.ru",
        "domain:ads.yandex.com",
        "domain:mc.yandex.ru",
        "domain:applovin.com",
        "domain:applvn.com",
        "domain:adjust.com",
        "domain:appsflyer.com",
        "domain:kochava.com",
        "domain:branch.io",
        "domain:singular.net",
        "domain:tenjin.io",
        "domain:amplitude.com",
        "domain:mixpanel.com",
        "domain:segment.com",
        "domain:segment.io",
        "domain:braze.com",
        "domain:appboy.com",
        "domain:onesignal.com",
        "domain:urbanairship.com",
        "domain:flurry.com",
        "domain:yahoo-mbflurry.com",
        "domain:crashlytics.com",
        "domain:firebase-settings.crashlytics.com",
        "domain:settings.crashlytics.com",
        "domain:app-measurement.com",
        "domain:analytics.google.com",
        "domain:firebaselogging.googleapis.com",
        "domain:adtrace.io",
        "domain:adsmoloco.com",
        "domain:inmobi.com",
        "domain:smaato.net",
        "domain:startappservice.com",
        "domain:tapjoy.com",
        "domain:vungle.net",
        "domain:supersonicads.com",
        "domain:fyber.com",
        "domain:inner-active.mobi",
        "domain:aerserv.com",
        "domain:adcolony.com",
        "domain:adcolony.com.vn",
        "domain:mobilecore.com",
        "domain:inmobia.io",
        "domain:phunware.com",
        "domain:millennialmedia.com",
        "domain:mydas.mobi",
        "domain:adflex.vn",
        "domain:adsplay.net",
        "domain:advertisingvietnam.com",
        "domain:eclickads.com",
        "domain:ads.nghenhinvietnam.vn",
        "domain:ambientdigital.com.vn",
        "domain:admatrix.vn",
        "domain:media247.vn",
        "domain:cleverads.vn",
        "domain:adskeeper.co.uk",
        "domain:mgid.com.vn",
        "domain:oclasrv.com",
        "domain:onclickads.net",
        "domain:onclkds.com",
        "domain:popmyads.com",
        "domain:gainmoneyfast.com",
        "domain:pushnami.com",
        "domain:onesignal.com",
        "domain:pushcrew.com",
        "domain:vwo.com",
        "domain:optimizely.com",
        "domain:hotjar.com",
        "domain:mouseflow.com",
        "domain:fullstory.com",
        "domain:inspectlet.com",
        "domain:clarity.ms",
        "domain:newrelic.com",
        "domain:datadoghq.com",
        "domain:bugsnag.com",
        "domain:sentry-cdn.com",
        "domain:coinhive.com",
        "domain:coin-hive.com",
        "domain:cryptoloot.pro",
        "domain:webminepool.com",
        "domain:minero.cc",
        "domain:adfoc.us",
        "domain:linkbucks.com",
        "domain:efreedom.top",
        "domain:androidads.net",
        "domain:androidpornads.com",
        "domain:adulthubads.com",
        "domain:trafficbank.net",
        "domain:clksite.com",
        "domain:juicyads.com",
        "domain:adultforce.com",
        "domain:xmlporn.com"
    ]

    /// Ultra-lightweight (<10 KB RAM, zero geosite.dat) Vietnamese direct-routing rules.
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
        "domain:ahamove.com",
        "domain:vingroup.net",
        "domain:vinfastauto.com",
        "domain:vietjetair.com",
        "domain:vietnamairlines.com",
        "domain:garenanow.com",
        "domain:vnggames.com",
        "domain:zingplay.com"
    ]

    /// v5.7 Multi-Node Service Routing domain sets
    public static let aiServiceDomains: [String] = [
        "domain:openai.com",
        "domain:chatgpt.com",
        "domain:oaistatic.com",
        "domain:oaiusercontent.com",
        "domain:anthropic.com",
        "domain:claude.ai",
        "domain:gemini.google.com",
        "domain:generativelanguage.googleapis.com",
        "domain:aistudio.google.com",
        "domain:perplexity.ai",
        "domain:copilot.microsoft.com",
        "domain:grok.com",
        "domain:x.ai"
    ]

    public static let mediaServiceDomains: [String] = [
        "domain:youtube.com",
        "domain:youtu.be",
        "domain:googlevideo.com",
        "domain:ytimg.com",
        "domain:ggpht.com",
        "domain:tiktok.com",
        "domain:tiktokv.com",
        "domain:tiktokcdn.com",
        "domain:musical.ly",
        "domain:netflix.com",
        "domain:nflxvideo.net",
        "domain:nflxso.net",
        "domain:spotify.com",
        "domain:scdn.co"
    ]

    public static let socialServiceDomains: [String] = [
        "domain:telegram.org",
        "domain:t.me",
        "domain:tdesktop.com",
        "domain:discord.com",
        "domain:discord.gg",
        "domain:discordapp.com",
        "domain:discordapp.net",
        "domain:facebook.com",
        "domain:fbcdn.net",
        "domain:instagram.com",
        "domain:cdninstagram.com",
        "domain:x.com",
        "domain:twitter.com",
        "domain:twimg.com",
        "domain:reddit.com"
    ]

    private static func buildSecondaryOutbound(
        profile: SavedProxyProfile,
        tag: String,
        autoSpoofSni: Bool,
        enableSpoofSni: Bool,
        spoofSni: String,
        spoofMode: SpoofSniMode,
        customVerifyCertNames: String,
        enableTlsFragment: Bool,
        fragmentPackets: String,
        fragmentLength: String,
        fragmentInterval: String,
        fragmentMaxSplit: String,
        enableMux: Bool,
        muxConcurrency: Int,
        enableUdpNoise: Bool,
        udpNoiseLength: String,
        gamingMode: Bool
    ) -> [String: Any]? {
        let pCfg = profile.config
        var ob: [String: Any]
        if pCfg.protocolType.usesXrayCore {
            let trimmed = pCfg.rawUri.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            let conv = invoke(method: "convertShareLinksToXrayJson", payload: ["text": trimmed])
            guard conv.success, let dataDict = conv.data as? [String: Any],
                  let primary = extractPrimaryProxyOutbound(from: dataDict) else {
                return nil
            }
            ob = primary
        } else {
            guard !pCfg.host.isEmpty, (1...65535).contains(pCfg.port) else { return nil }
            var server: [String: Any] = ["address": pCfg.host, "port": pCfg.port]
            if !pCfg.username.isEmpty || !pCfg.password.isEmpty {
                server["users"] = [["user": pCfg.username, "pass": pCfg.password]]
            }
            ob = [
                "protocol": pCfg.protocolType == .http ? "http" : "socks",
                "settings": ["servers": [server]]
            ]
        }
        ob["tag"] = tag
        if pCfg.protocolType.usesXrayCore {
            tuneAndApplyMagicDpi(
                &ob,
                rawShareLink: pCfg.rawUri,
                fallbackHost: pCfg.host,
                nodeSpoofSni: pCfg.nodeSpoofSni,
                autoSpoofSni: autoSpoofSni,
                enableSpoofSni: enableSpoofSni,
                spoofSni: spoofSni,
                spoofMode: spoofMode,
                customVerifyCertNames: customVerifyCertNames,
                enableTlsFragment: enableTlsFragment,
                fragmentPackets: fragmentPackets,
                fragmentLength: fragmentLength,
                fragmentInterval: fragmentInterval,
                fragmentMaxSplit: fragmentMaxSplit,
                enableMux: enableMux,
                muxConcurrency: muxConcurrency,
                enableUdpNoise: enableUdpNoise,
                udpNoiseLength: udpNoiseLength,
                gamingMode: gamingMode
            )
        }
        return ob
    }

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
        "ahamove.com", "*.ahamove.com",
        "vingroup.net", "*.vingroup.net",
        "vinfastauto.com", "*.vinfastauto.com",
        "vietjetair.com", "*.vietjetair.com",
        "vietnamairlines.com", "*.vietnamairlines.com",
        "garenanow.com", "*.garenanow.com",
        "vnggames.com", "*.vnggames.com"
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

    public static func cleanDomainInput(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !s.isEmpty else { return "" }
        if s.contains("://"), let host = URLComponents(string: s)?.host {
            s = host
        } else {
            if let slashIdx = s.firstIndex(of: "/") {
                s = String(s[..<slashIdx])
            }
            if let colonIdx = s.firstIndex(of: ":"), !s.contains("[") {
                s = String(s[..<colonIdx])
            }
        }
        if s.hasPrefix("*.") {
            s = String(s.dropFirst(2))
        } else if s.hasPrefix(".") {
            s = String(s.dropFirst(1))
        }
        return s.trimmingCharacters(in: CharacterSet(charactersIn: "[] "))
    }

    private static func isValidIpOrCidr(_ raw: String) -> String? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        let parts = s.split(separator: "/", omittingEmptySubsequences: false)
        if parts.count == 1 {
            let clean = String(parts[0]).trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
            return NetworkDiagnostics.isRawIPAddress(clean) ? clean : nil
        } else if parts.count == 2 {
            let ipPart = String(parts[0]).trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
            guard let prefix = Int(parts[1]), NetworkDiagnostics.isRawIPAddress(ipPart) else { return nil }
            let maxPrefix = ipPart.contains(":") ? 128 : 32
            guard (0...maxPrefix).contains(prefix) else { return nil }
            return "\(ipPart)/\(prefix)"
        }
        return nil
    }

    /// Parses user routing rules supporting plain domains, `keyword:`, `*wildcard*`, `full:`, `regexp:`, raw IPs, and CIDRs (`1.2.3.0/24`).
    public static func parseSmartRoutingTargets(_ rawItems: [String]) -> (domains: [String], ips: [String]) {
        var domains: [String] = []
        var ips: [String] = []

        for raw in rawItems {
            let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !t.isEmpty else { continue }
            let lower = t.lowercased()

            if lower.hasPrefix("ip:") {
                let val = String(t.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                if let validIp = isValidIpOrCidr(val), !ips.contains(validIp) {
                    ips.append(validIp)
                }
                continue
            }
            if let validIp = isValidIpOrCidr(t) {
                if !ips.contains(validIp) { ips.append(validIp) }
                continue
            }
            if lower.hasPrefix("keyword:") {
                let kw = String(lower.dropFirst("keyword:".count)).trimmingCharacters(in: .whitespaces)
                if !kw.isEmpty {
                    let r = "keyword:\(kw)"
                    if !domains.contains(r) { domains.append(r) }
                }
                continue
            }
            if lower.hasPrefix("full:") {
                let d = cleanDomainInput(String(lower.dropFirst("full:".count)))
                if !d.isEmpty {
                    let r = "full:\(d)"
                    if !domains.contains(r) { domains.append(r) }
                }
                continue
            }
            if lower.hasPrefix("regexp:") {
                let rx = String(t.dropFirst("regexp:".count)).trimmingCharacters(in: .whitespaces)
                if !rx.isEmpty {
                    let r = "regexp:\(rx)"
                    if !domains.contains(r) { domains.append(r) }
                }
                continue
            }
            if lower.hasPrefix("domain:") {
                let d = cleanDomainInput(String(lower.dropFirst("domain:".count)))
                if !d.isEmpty {
                    let r = "domain:\(d)"
                    if !domains.contains(r) { domains.append(r) }
                }
                continue
            }
            if lower.hasPrefix("*") && lower.hasSuffix("*") && lower.count >= 3 {
                let kw = String(lower.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
                if !kw.isEmpty {
                    let r = "keyword:\(kw)"
                    if !domains.contains(r) { domains.append(r) }
                }
                continue
            }

            let cleaned = cleanDomainInput(t)
            guard !cleaned.isEmpty else { continue }
            if let validIp = isValidIpOrCidr(cleaned) {
                if !ips.contains(validIp) { ips.append(validIp) }
            } else {
                let rule = "domain:\(cleaned)"
                if !domains.contains(rule) { domains.append(rule) }
            }
        }
        return (domains, ips)
    }

    public static func buildRemoteDohServers(from rawList: [String], mode: DnsPrivacyMode = .auto) -> [String] {
        let cleaned = rawList.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let source = cleaned.isEmpty ? ["1.1.1.1", "8.8.8.8"] : cleaned
        let dohMap: [String: String] = [
            "1.1.1.1": "https://1.1.1.1/dns-query",
            "1.0.0.1": "https://1.0.0.1/dns-query",
            "1.1.1.2": "https://1.1.1.2/dns-query",
            "8.8.8.8": "https://8.8.8.8/dns-query",
            "8.8.4.4": "https://8.8.4.4/dns-query",
            "9.9.9.9": "https://9.9.9.9/dns-query",
            "149.112.112.112": "https://149.112.112.112/dns-query",
            "94.140.14.14": "https://dns.adguard-dns.com/dns-query",
            "94.140.15.15": "https://dns.adguard-dns.com/dns-query"
        ]
        let doqMap: [String: String] = [
            "1.1.1.1": "quic+local://1.1.1.1",
            "1.0.0.1": "quic+local://1.0.0.1",
            "8.8.8.8": "quic+local://8.8.8.8",
            "8.8.4.4": "quic+local://8.8.4.4",
            "9.9.9.9": "quic+local://9.9.9.9",
            "149.112.112.112": "quic+local://149.112.112.112"
        ]

        func extractHost(_ srv: String) -> String {
            var s = srv.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if let r = s.range(of: "://") { s = String(s[r.upperBound...]) }
            if let slash = s.firstIndex(of: "/") { s = String(s[..<slash]) }
            if let colon = s.firstIndex(of: ":"), !s.contains("[") { s = String(s[..<colon]) }
            return s.trimmingCharacters(in: CharacterSet(charactersIn: "[] "))
        }

        var result: [String] = []
        for srv in source {
            let lower = srv.lowercased()
            let cleanHost = extractHost(srv)
            switch mode {
            case .plain:
                let target = cleanHost.isEmpty ? srv : cleanHost
                if !result.contains(target) { result.append(target) }
            case .doq:
                if lower.hasPrefix("quic+local://") || lower.hasPrefix("quic://") {
                    if !result.contains(srv) { result.append(srv) }
                } else if let mapped = doqMap[cleanHost] {
                    if !result.contains(mapped) { result.append(mapped) }
                } else if !cleanHost.isEmpty {
                    let q = "quic+local://\(cleanHost)"
                    if !result.contains(q) { result.append(q) }
                }
            case .doh:
                if lower.hasPrefix("https://") || lower.hasPrefix("https+local://") {
                    if !result.contains(srv) { result.append(srv) }
                } else if let mapped = dohMap[cleanHost] {
                    if !result.contains(mapped) { result.append(mapped) }
                } else if !cleanHost.isEmpty {
                    let h = "https://\(cleanHost)/dns-query"
                    if !result.contains(h) { result.append(h) }
                }
            case .auto:
                if lower.hasPrefix("https://") || lower.hasPrefix("tcp://") || lower.hasPrefix("udp://") || lower.hasPrefix("quic+local://") {
                    if !result.contains(srv) { result.append(srv) }
                } else if let mapped = dohMap[srv] {
                    if !result.contains(mapped) { result.append(mapped) }
                } else {
                    let clean = lower.replacingOccurrences(of: "udp+local://", with: "")
                        .replacingOccurrences(of: "udp://", with: "")
                    if !result.contains(clean) { result.append(clean) }
                }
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

    private static func extractOutboundTargetAddress(_ proxyOutbound: [String: Any], fallback: String) -> String {
        if let settings = proxyOutbound["settings"] as? [String: Any] {
            if let vnext = settings["vnext"] as? [[String: Any]],
               let addr = vnext.first?["address"] as? String, !addr.isEmpty {
                return addr
            }
            if let servers = settings["servers"] as? [[String: Any]],
               let addr = servers.first?["address"] as? String, !addr.isEmpty {
                return addr
            }
            if let addr = settings["address"] as? String, !addr.isEmpty {
                return addr
            }
        }
        return fallback
    }

    // MARK: - Magic V2Ray / v2rayNG Share Link Extra Parameters (`?spoof=`, `?fm=`, `?finalmask=`)

    private static func extractMagicLinkExtras(from rawLink: String) -> (spoofDomain: String?, finalMask: [String: Any]?) {
        let trimmed = rawLink.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return (nil, nil) }

        func parseFinalMaskAny(_ val: Any?) -> [String: Any]? {
            if let dict = val as? [String: Any], !dict.isEmpty {
                return dict
            }
            if let str = val as? String {
                let s = str.trimmingCharacters(in: .whitespacesAndNewlines)
                guard s.hasPrefix("{"), let d = s.data(using: .utf8),
                      let dict = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                      !dict.isEmpty else {
                    return nil
                }
                return dict
            }
            return nil
        }

        if trimmed.lowercased().hasPrefix("vmess://") {
            let b64 = String(trimmed.dropFirst("vmess://".count))
            if let d = NetworkDiagnostics.decodeBase64Flexible(b64),
               let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
                let sp = (obj["spoof"] as? String).map(cleanDomainInput)
                let fm = parseFinalMaskAny(obj["fm"] ?? obj["finalmask"])
                return ((sp?.isEmpty == false) ? sp : nil, fm)
            }
            return (nil, nil)
        }

        guard let comp = URLComponents(string: trimmed), let items = comp.queryItems else {
            return (nil, nil)
        }
        var sp: String? = nil
        var fm: [String: Any]? = nil
        for item in items {
            let k = item.name.lowercased()
            if k == "spoof", let v = item.value {
                let cleaned = cleanDomainInput(v)
                if !cleaned.isEmpty { sp = cleaned }
            } else if (k == "fm" || k == "finalmask"), fm == nil, let v = item.value {
                fm = parseFinalMaskAny(v)
            }
        }
        return (sp, fm)
    }

    /// Merges a `FinalMaskObject` (`tcp`, `udp`, `quicParams`) into `streamSettings["finalmask"]`
    /// while preserving protocol-generated masks (such as Hysteria2 salamander UDP obfs).
    private static func mergeFinalMask(into streamSettings: inout [String: Any], adding mask: [String: Any]) {
        guard !mask.isEmpty else { return }
        var current = (streamSettings["finalmask"] as? [String: Any]) ?? [:]

        for arrKey in ["tcp", "udp"] {
            if let addArr = mask[arrKey] as? [[String: Any]], !addArr.isEmpty {
                var curArr = (current[arrKey] as? [[String: Any]]) ?? []
                curArr.append(contentsOf: addArr)
                current[arrKey] = curArr
            }
        }
        if let qp = mask["quicParams"] as? [String: Any], !qp.isEmpty {
            var curQp = (current["quicParams"] as? [String: Any]) ?? [:]
            for (k, v) in qp { curQp[k] = v }
            current["quicParams"] = curQp
        }
        for (k, v) in mask where k != "tcp" && k != "udp" && k != "quicParams" {
            current[k] = v
        }
        if !current.isEmpty {
            streamSettings["finalmask"] = current
        }
    }

    /// Parses comma-separated `Int32Range` tokens like `"50-100"` or `"1-3, 10-20, 50-100"`.
    private static func parseFragmentRangeArray(_ raw: String, fallback: String, ensureLastNonZero: Bool) -> [String] {
        var valid: [String] = []
        for token in raw.split(separator: ",") {
            let t = token.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !t.isEmpty else { continue }
            let parts = t.split(separator: "-", omittingEmptySubsequences: false)
            if parts.count == 1, Int(parts[0]) != nil {
                valid.append(t)
            } else if parts.count == 2, let a = Int(parts[0]), let b = Int(parts[1]), a >= 0, b >= a {
                valid.append(t)
            }
        }
        if valid.isEmpty {
            valid = [fallback]
        }
        // Xray-core v26 rejects a fragment mask whose last length element can evaluate to 0
        if ensureLastNonZero, let last = valid.last {
            let firstNum = Int(last.split(separator: "-").first ?? "1") ?? 1
            if firstNum <= 0 {
                valid.append(fallback)
            }
        }
        return valid
    }

    /// Applies Magic V2Ray-compatible Anti-DPI & Spoof SNI settings using native Xray-core v26 primitives:
    /// - Scrubs removed Xray v26 `allowInsecure` / `verifyPeerCertInNames`
    /// - Applies Link `?spoof=` / Manual Spoof SNI / Auto Spoof SNI + `verifyPeerCertByName`
    /// - Applies Link `?fm=` / `?finalmask=` and `finalmask.tcp` Firewall Fragment (`packets`, `lengths`, `delays`, `maxSplit`)
    private static func tuneAndApplyMagicDpi(
        _ proxyOutbound: inout [String: Any],
        rawShareLink: String = "",
        fallbackHost: String = "",
        nodeSpoofSni: String = "",
        autoSpoofSni: Bool = false,
        enableSpoofSni: Bool = false,
        spoofSni: String = "",
        spoofMode: SpoofSniMode = .tlsRecordSplit,
        customVerifyCertNames: String = "",
        enableTlsFragment: Bool = false,
        fragmentPackets: String = "tlshello",
        fragmentLength: String = "50-100",
        fragmentInterval: String = "10-20",
        fragmentMaxSplit: String = "",
        enableMux: Bool = false,
        muxConcurrency: Int = 8,
        enableUdpNoise: Bool = false,
        udpNoiseLength: String = "16-64",
        gamingMode: Bool = false
    ) {
        let proto = ((proxyOutbound["protocol"] as? String) ?? "").lowercased()
        var streamSettings = (proxyOutbound["streamSettings"] as? [String: Any]) ?? [:]
        let security = ((streamSettings["security"] as? String) ?? "").lowercased()
        let network = ((streamSettings["network"] as? String) ?? "tcp").lowercased()

        // 1. Scrub removed Xray v26 `allowInsecure` and migrate array `verifyPeerCertInNames`
        if var tlsSettings = streamSettings["tlsSettings"] as? [String: Any] {
            tlsSettings.removeValue(forKey: "allowInsecure")
            if let oldArr = tlsSettings.removeValue(forKey: "verifyPeerCertInNames") as? [String], !oldArr.isEmpty {
                if tlsSettings["verifyPeerCertByName"] == nil {
                    tlsSettings["verifyPeerCertByName"] = oldArr.joined(separator: ",")
                }
            }
            streamSettings["tlsSettings"] = tlsSettings
        }

        // 2. Extract Magic V2Ray / v2rayNG per-link extras (`?spoof=`, `?fm=`, `?finalmask=`)
        let linkExtras = extractMagicLinkExtras(from: rawShareLink)
        if let linkMask = linkExtras.finalMask {
            mergeFinalMask(into: &streamSettings, adding: linkMask)
        }

        let realServerAddr = extractOutboundTargetAddress(proxyOutbound, fallback: fallbackHost)
            .trimmingCharacters(in: CharacterSet(charactersIn: "[] "))

        // 3. Determine active Spoof SNI domain (Priority: Per-node Spoof -> Link `?spoof=` -> Global Spoof -> Auto Spoof)
        var effectiveSpoof = ""
        var usedAutoSpoof = false
        let cleanPerNodeSpoof = cleanDomainInput(nodeSpoofSni)

        if !cleanPerNodeSpoof.isEmpty {
            effectiveSpoof = cleanPerNodeSpoof
        } else if let fromLink = linkExtras.spoofDomain, !fromLink.isEmpty {
            effectiveSpoof = fromLink
        } else if enableSpoofSni {
            effectiveSpoof = cleanDomainInput(spoofSni)
        } else if autoSpoofSni && security == "tls" {
            let tls = (streamSettings["tlsSettings"] as? [String: Any]) ?? [:]
            let origSni = ((tls["serverName"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !realServerAddr.isEmpty,
               !NetworkDiagnostics.isRawIPAddress(realServerAddr),
               !origSni.isEmpty,
               realServerAddr.lowercased() != origSni.lowercased() {
                effectiveSpoof = realServerAddr.lowercased()
                usedAutoSpoof = true
            }
        }

        let trimmedCustomVcn = customVerifyCertNames.trimmingCharacters(in: .whitespacesAndNewlines)

        if !effectiveSpoof.isEmpty {
            if security == "tls" {
                var tlsSettings = (streamSettings["tlsSettings"] as? [String: Any]) ?? [:]
                let origSni = ((tlsSettings["serverName"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let certDomainCandidate = origSni.isEmpty ? realServerAddr : origSni

                tlsSettings["serverName"] = effectiveSpoof

                var trustedNames: [String] = []
                func appendTrusted(_ listStr: String) {
                    for part in listStr.components(separatedBy: CharacterSet(charactersIn: ",;")) {
                        let t = part.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !t.isEmpty && !trustedNames.contains(t) {
                            trustedNames.append(t)
                        }
                    }
                }
                if !trimmedCustomVcn.isEmpty {
                    appendTrusted(trimmedCustomVcn)
                }
                if let existing = tlsSettings["verifyPeerCertByName"] as? String {
                    appendTrusted(existing)
                }
                if !certDomainCandidate.isEmpty && !NetworkDiagnostics.isRawIPAddress(certDomainCandidate) {
                    appendTrusted(certDomainCandidate)
                }
                appendTrusted(effectiveSpoof)
                if !trustedNames.isEmpty {
                    tlsSettings["verifyPeerCertByName"] = trustedNames.joined(separator: ",")
                }
                streamSettings["tlsSettings"] = tlsSettings
            } else if security == "reality" && !usedAutoSpoof {
                var realitySettings = (streamSettings["realitySettings"] as? [String: Any]) ?? [:]
                realitySettings["serverName"] = effectiveSpoof
                streamSettings["realitySettings"] = realitySettings
            }

            // Override HTTP/WS Host header for port-80 non-TLS Bug Host nodes or when explicitly requested
            let shouldOverrideHttpHost = !usedAutoSpoof && ((security.isEmpty || security == "none") || spoofMode == .tlsAndHttpHost)
            if shouldOverrideHttpHost {
                switch network {
                case "ws":
                    var ws = (streamSettings["wsSettings"] as? [String: Any]) ?? [:]
                    ws["host"] = effectiveSpoof
                    var headers = (ws["headers"] as? [String: Any]) ?? [:]
                    headers["Host"] = effectiveSpoof
                    ws["headers"] = headers
                    streamSettings["wsSettings"] = ws
                case "httpupgrade":
                    var hu = (streamSettings["httpupgradeSettings"] as? [String: Any]) ?? [:]
                    hu["host"] = effectiveSpoof
                    streamSettings["httpupgradeSettings"] = hu
                case "xhttp", "splithttp":
                    var xh = (streamSettings["xhttpSettings"] as? [String: Any]) ?? [:]
                    xh["host"] = effectiveSpoof
                    streamSettings["xhttpSettings"] = xh
                case "http", "h2":
                    var h2 = (streamSettings["httpSettings"] as? [String: Any]) ?? [:]
                    h2["host"] = [effectiveSpoof]
                    streamSettings["httpSettings"] = h2
                default:
                    break
                }
            }
        } else if !trimmedCustomVcn.isEmpty && security == "tls" {
            var tlsSettings = (streamSettings["tlsSettings"] as? [String: Any]) ?? [:]
            tlsSettings["verifyPeerCertByName"] = trimmedCustomVcn
            streamSettings["tlsSettings"] = tlsSettings
        }

        // 4. Firewall Fragment (Anti-DPI) via native Xray-core v26 `streamSettings.finalmask.tcp`
        let isTcpTransport = (proto != "wireguard" && proto != "hysteria2" && network != "quic" && network != "kcp" && network != "mkcp")
        let existingTcpMasks = ((streamSettings["finalmask"] as? [String: Any])?["tcp"] as? [[String: Any]]) ?? []
        let alreadyHasFragmentMask = existingTcpMasks.contains { (($0["type"] as? String) ?? "") == "fragment" }

        if isTcpTransport && !alreadyHasFragmentMask {
            if enableTlsFragment {
                let targetPackets: String = {
                    if fragmentPackets == "1-3" { return "1-3" }
                    return (security == "tls" || security == "reality") ? "tlshello" : "1-3"
                }()
                let lengths = parseFragmentRangeArray(fragmentLength, fallback: "50-100", ensureLastNonZero: true)
                let delays = parseFragmentRangeArray(fragmentInterval, fallback: "10-20", ensureLastNonZero: false)

                var fragSettings: [String: Any] = [
                    "packets": targetPackets,
                    "lengths": lengths,
                    "delays": delays
                ]
                let cleanMaxSplit = fragmentMaxSplit.trimmingCharacters(in: .whitespacesAndNewlines)
                if !cleanMaxSplit.isEmpty && cleanMaxSplit != "0" {
                    let parts = cleanMaxSplit.split(separator: "-", omittingEmptySubsequences: false)
                    let validRange = (parts.count == 1 && (Int(parts[0]) ?? 0) > 0) ||
                        (parts.count == 2 && (Int(parts[0]) ?? 0) > 0 && (Int(parts[1]) ?? 0) >= (Int(parts[0]) ?? 0))
                    if validRange {
                        fragSettings["maxSplit"] = cleanMaxSplit
                    }
                }
                mergeFinalMask(into: &streamSettings, adding: [
                    "tcp": [[
                        "type": "fragment",
                        "settings": fragSettings
                    ]]
                ])
            } else if !effectiveSpoof.isEmpty && (spoofMode == .tlsRecordSplit || usedAutoSpoof) && (security == "tls" || security == "reality") {
                // Non-root iOS DPI evasion companion for Spoof SNI: split TLS ClientHello across records
                mergeFinalMask(into: &streamSettings, adding: [
                    "tcp": [[
                        "type": "fragment",
                        "settings": [
                            "packets": "tlshello",
                            "lengths": ["1-3", "50-100"],
                            "delays": ["10-20"]
                        ]
                    ]]
                ])
            }
        }

        // 5. FinalMask UDP Noise (v5.5 — obfuscates QUIC / WireGuard / Hysteria2 / UDP flows against ISP DPI)
        if enableUdpNoise {
            let existingUdpMasks = ((streamSettings["finalmask"] as? [String: Any])?["udp"] as? [[String: Any]]) ?? []
            let alreadyHasNoise = existingUdpMasks.contains { (($0["type"] as? String) ?? "") == "noise" }
            if !alreadyHasNoise {
                let cleanRand = parseFragmentRangeArray(udpNoiseLength, fallback: "16-64", ensureLastNonZero: true).first ?? "16-64"
                mergeFinalMask(into: &streamSettings, adding: [
                    "udp": [[
                        "type": "noise",
                        "settings": [
                            "reset": "30-60",
                            "noise": [[
                                "rand": cleanRand,
                                "randRange": "0-255",
                                "delay": "5-15",
                                "type": "array"
                            ]]
                        ]
                    ]]
                ])
            }
        }

        // 6. Base TCP keepalive tuning (gamingMode boosts responsiveness / lower dead-socket idle)
        var sockopt = (streamSettings["sockopt"] as? [String: Any]) ?? [:]
        sockopt["tcpNoDelay"] = true
        sockopt["tcpKeepAliveIdle"] = gamingMode ? 15 : 45
        sockopt["tcpKeepAliveInterval"] = gamingMode ? 5 : 15
        if gamingMode {
            sockopt["tcpFastOpen"] = true
        }
        streamSettings["sockopt"] = sockopt
        proxyOutbound["streamSettings"] = streamSettings

        // 7. Multiplex (mux.cool + XUDP Full-Cone NAT, safe with VLESS Vision)
        if enableMux {
            let muxSupportedProtos: Set<String> = ["vless", "vmess", "trojan", "shadowsocks"]
            let muxIncompatibleNets: Set<String> = ["xhttp", "splithttp", "quic"]
            if muxSupportedProtos.contains(proto) && !muxIncompatibleNets.contains(network) {
                let safeConc = max(1, min(32, muxConcurrency))
                var hasVisionFlow = false
                if let settings = proxyOutbound["settings"] as? [String: Any],
                   let vnext = settings["vnext"] as? [[String: Any]],
                   let users = vnext.first?["users"] as? [[String: Any]],
                   let flow = users.first?["flow"] as? String,
                   !flow.trimmingCharacters(in: .whitespaces).isEmpty {
                    hasVisionFlow = true
                }
                proxyOutbound["mux"] = [
                    "enabled": true,
                    "concurrency": hasVisionFlow ? -1 : safeConc,
                    "xudpConcurrency": gamingMode ? min(safeConc, 4) : safeConc,
                    "xudpProxyUDP443": "allow"
                ]
            }
        }
    }

    public static func buildXrayConfig(
        fromShareLink link: String,
        socksPort: Int = 10808,
        httpPort: Int = 10809,
        dnsServers: [String] = ["1.1.1.1", "8.8.8.8"],
        bypassLan: Bool = true,
        bypassDomains: [String] = [],
        blockedDomains: [String] = [],
        enableUdp: Bool = true,
        blockAds: Bool = true,
        routingMode: RoutingMode = .global,
        nodeSpoofSni: String = "",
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
        enableMux: Bool = false,
        muxConcurrency: Int = 8,
        enableUdpNoise: Bool = false,
        udpNoiseLength: String = "16-64",
        allowDomains: [String] = [],
        customBlocklistRules: [String] = [],
        adBlockLevel: AdBlockLevel = .basic,
        dnsPrivacyMode: DnsPrivacyMode = .auto,
        enableFakeDns: Bool = false,
        gamingMode: Bool = false,
        chainEntryProfile: SavedProxyProfile? = nil,
        serviceAiProfile: SavedProxyProfile? = nil,
        serviceMediaProfile: SavedProxyProfile? = nil,
        serviceSocialProfile: SavedProxyProfile? = nil,
        extraBootstrapHosts: [String: [String]] = [:],
        trafficAccessLogPath: String? = nil,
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

        let domainStrategy = isIPv6OnlyServer ? "UseIP" : "UseIPv4"
        proxyOutbound["tag"] = "proxy"
        tuneAndApplyMagicDpi(
            &proxyOutbound,
            rawShareLink: link,
            fallbackHost: bootstrapHost ?? "",
            nodeSpoofSni: nodeSpoofSni,
            autoSpoofSni: autoSpoofSni,
            enableSpoofSni: enableSpoofSni,
            spoofSni: spoofSni,
            spoofMode: spoofMode,
            customVerifyCertNames: verifyPeerCertByName,
            enableTlsFragment: enableTlsFragment,
            fragmentPackets: fragmentPackets,
            fragmentLength: fragmentLength,
            fragmentInterval: fragmentInterval,
            fragmentMaxSplit: fragmentMaxSplit,
            enableMux: enableMux,
            muxConcurrency: muxConcurrency,
            enableUdpNoise: enableUdpNoise,
            udpNoiseLength: udpNoiseLength,
            gamingMode: gamingMode
        )

        var outboundsList: [[String: Any]] = []
        var extraServiceRules: [[String: Any]] = []

        // v5.7 Proxy Chain (2-hop: Exit `proxy` dials through Entry `chain-entry`)
        var chainEntryOutbound: [String: Any]? = nil
        if let entry = chainEntryProfile,
           entry.config.rawUri != link || entry.config.host != (bootstrapHost ?? "") {
            if let entryOb = buildSecondaryOutbound(
                profile: entry,
                tag: "chain-entry",
                autoSpoofSni: autoSpoofSni,
                enableSpoofSni: enableSpoofSni,
                spoofSni: spoofSni,
                spoofMode: spoofMode,
                customVerifyCertNames: verifyPeerCertByName,
                enableTlsFragment: enableTlsFragment,
                fragmentPackets: fragmentPackets,
                fragmentLength: fragmentLength,
                fragmentInterval: fragmentInterval,
                fragmentMaxSplit: fragmentMaxSplit,
                enableMux: enableMux,
                muxConcurrency: muxConcurrency,
                enableUdpNoise: enableUdpNoise,
                udpNoiseLength: udpNoiseLength,
                gamingMode: gamingMode
            ) {
                proxyOutbound["proxySettings"] = ["tag": "chain-entry"]
                chainEntryOutbound = entryOb
            }
        }

        outboundsList.append(proxyOutbound)
        if let entryOb = chainEntryOutbound {
            outboundsList.append(entryOb)
        }

        // v5.7 Multi-Node Service Routing (AI / Media / Social)
        let serviceBindings: [(SavedProxyProfile?, String, [String])] = [
            (serviceAiProfile, "svc-ai", aiServiceDomains),
            (serviceMediaProfile, "svc-media", mediaServiceDomains),
            (serviceSocialProfile, "svc-social", socialServiceDomains)
        ]
        for (profOpt, tag, domains) in serviceBindings {
            guard let prof = profOpt else { continue }
            if let svcOb = buildSecondaryOutbound(
                profile: prof,
                tag: tag,
                autoSpoofSni: autoSpoofSni,
                enableSpoofSni: enableSpoofSni,
                spoofSni: spoofSni,
                spoofMode: spoofMode,
                customVerifyCertNames: verifyPeerCertByName,
                enableTlsFragment: enableTlsFragment,
                fragmentPackets: fragmentPackets,
                fragmentLength: fragmentLength,
                fragmentInterval: fragmentInterval,
                fragmentMaxSplit: fragmentMaxSplit,
                enableMux: enableMux,
                muxConcurrency: muxConcurrency,
                enableUdpNoise: enableUdpNoise,
                udpNoiseLength: udpNoiseLength,
                gamingMode: gamingMode
            ) {
                outboundsList.append(svcOb)
                extraServiceRules.append([
                    "type": "field",
                    "domain": domains,
                    "outboundTag": tag
                ])
            }
        }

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

        var sniffOverrides = ["http", "tls", "quic"]
        if enableFakeDns { sniffOverrides.append("fakedns") }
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
                "destOverride": sniffOverrides,
                "routeOnly": false
            ]
        ]

        var rules: [[String: Any]] = []

        // 0. Whitelist (allowDomains) ALWAYS direct, even if matched by adblock/blocklist
        let parsedAllowed = parseSmartRoutingTargets(allowDomains)
        if !parsedAllowed.domains.isEmpty {
            rules.append([
                "type": "field",
                "domain": parsedAllowed.domains,
                "outboundTag": "direct"
            ])
        }
        if !parsedAllowed.ips.isEmpty {
            rules.append([
                "type": "field",
                "ip": parsedAllowed.ips,
                "outboundTag": "direct"
            ])
        }

        let parsedBlocked = parseSmartRoutingTargets(blockedDomains)
        var combinedBlockedDomains = parsedBlocked.domains
        if adBlockLevel != .off {
            for adRule in adDomainBlocklist where !combinedBlockedDomains.contains(adRule) {
                combinedBlockedDomains.append(adRule)
            }
            if adBlockLevel == .aggressive {
                for adRule in aggressiveAdBlocklist where !combinedBlockedDomains.contains(adRule) {
                    combinedBlockedDomains.append(adRule)
                }
            }
        }
        for customRule in customBlocklistRules where !combinedBlockedDomains.contains(customRule) {
            combinedBlockedDomains.append(customRule)
        }
        if !combinedBlockedDomains.isEmpty {
            rules.append([
                "type": "field",
                "domain": combinedBlockedDomains,
                "outboundTag": "block"
            ])
        }
        if !parsedBlocked.ips.isEmpty {
            rules.append([
                "type": "field",
                "ip": parsedBlocked.ips,
                "outboundTag": "block"
            ])
        }

        let parsedBypass = parseSmartRoutingTargets(bypassDomains)
        var domainRules: [String] = []
        if routingMode == .bypassVN {
            domainRules.append(contentsOf: vnDirectDomainRules)
        }
        for rule in parsedBypass.domains where !domainRules.contains(rule) {
            domainRules.append(rule)
        }
        if !domainRules.isEmpty {
            rules.append([
                "type": "field",
                "domain": domainRules,
                "outboundTag": "direct"
            ])
        }

        var directIpRules: [String] = parsedBypass.ips
        if routingMode == .bypassVN {
            directIpRules.append(contentsOf: VnCidrRules.ipv4Cidrs)
        }
        if !directIpRules.isEmpty {
            rules.append([
                "type": "field",
                "ip": directIpRules,
                "outboundTag": "direct"
            ])
        }

        if bypassLan {
            rules.append([
                "type": "field",
                "ip": ["10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16", "127.0.0.0/8", "::1/128", "fc00::/7", "fe80::/10"],
                "outboundTag": "direct"
            ])
        }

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

        if !enableUdp {
            rules.append([
                "type": "field",
                "inboundTag": ["socks-in"],
                "network": "udp",
                "outboundTag": "block"
            ])
        }

        if !extraServiceRules.isEmpty {
            rules.append(contentsOf: extraServiceRules)
        }

        let remoteDnsBase = buildRemoteDohServers(from: dnsServers, mode: dnsPrivacyMode)
        var remoteDns = remoteDnsBase
        if enableFakeDns {
            remoteDns.insert("fakedns", at: 0)
        }
        var dnsDict: [String: Any] = [
            "servers": remoteDns,
            "queryStrategy": domainStrategy,
            "enableParallelQuery": true
        ]
        var dnsHosts: [String: Any] = [:]
        if let host = bootstrapHost?.trimmingCharacters(in: .whitespacesAndNewlines),
           !host.isEmpty,
           bootstrapIPs.isEmpty == false {
            let ipOnlyHost = host.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
            if !NetworkDiagnostics.isRawIPAddress(ipOnlyHost) {
                dnsHosts[ipOnlyHost] = bootstrapIPs
            }
        }
        for (h, ips) in extraBootstrapHosts {
            let cleanH = h.trimmingCharacters(in: CharacterSet(charactersIn: "[] "))
            if !cleanH.isEmpty && !ips.isEmpty && !NetworkDiagnostics.isRawIPAddress(cleanH) && dnsHosts[cleanH] == nil {
                dnsHosts[cleanH] = ips
            }
        }
        if !dnsHosts.isEmpty {
            dnsDict["hosts"] = dnsHosts
        }

        let policyLevel: [String: Any] = gamingMode ? [
            "handshake": 2,
            "connIdle": 300,
            "uplinkOnly": 0,
            "downlinkOnly": 0,
            "bufferSize": 4
        ] : [
            "handshake": 4,
            "connIdle": 180,
            "uplinkOnly": 1,
            "downlinkOnly": 2,
            "bufferSize": 4
        ]

        outboundsList.append(contentsOf: [directOutbound, blockOutbound, dnsOutbound])

        var logDict: [String: Any] = ["loglevel": "none"]
        if let accessPath = trafficAccessLogPath, !accessPath.isEmpty {
            logDict = ["loglevel": "warning", "access": accessPath]
        }

        var fullConfig: [String: Any] = [
            "log": logDict,
            "policy": [
                "levels": [
                    "0": policyLevel
                ]
            ],
            "dns": dnsDict,
            "inbounds": [socksInbound],
            "outbounds": outboundsList,
            "routing": [
                "domainStrategy": "AsIs",
                "rules": rules
            ]
        ]
        if enableFakeDns {
            // Non-overlapping pool (TUN uses 198.18.0.0/16 on iOS; 198.19.0.0/16 avoids clash)
            fullConfig["fakedns"] = [
                "ipPool": "198.19.0.0/16",
                "poolSize": 65535
            ]
        }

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

    public static func validateShareLink(_ link: String) -> String? {
        let conv = invoke(method: "convertShareLinksToXrayJson", payload: ["text": link])
        if conv.success, let dataDict = conv.data as? [String: Any],
           extractPrimaryProxyOutbound(from: dataDict) != nil {
            return nil
        }
        return conv.error ?? "Link cấu hình không hợp lệ hoặc định dạng chưa được hỗ trợ"
    }

    /// Real end-to-end HTTPS 204 delay test using XTLS/libXray `pingBatch` (up to 5 nodes per single Xray instance).
    /// Applies active Magic V2Ray Spoof SNI & FinalMask Fragment settings so 4G/DPI-bypassed nodes ping accurately!
    public static func pingBatch(
        shareLinks: [String],
        nodeSpoofSnis: [String] = [],
        timeoutSec: Int = 4,
        url: String = "https://www.gstatic.com/generate_204",
        globalConfig: ProxyConfigModel? = nil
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
            let perNodeSni = idx < nodeSpoofSnis.count ? nodeSpoofSnis[idx] : ""
            proxyOutbound["tag"] = "proxy"
            tuneAndApplyMagicDpi(
                &proxyOutbound,
                rawShareLink: trimmed,
                nodeSpoofSni: perNodeSni,
                autoSpoofSni: globalConfig?.autoSpoofSni ?? false,
                enableSpoofSni: globalConfig?.enableSpoofSni ?? false,
                spoofSni: globalConfig?.spoofSni ?? "",
                spoofMode: globalConfig?.spoofMode ?? .tlsRecordSplit,
                customVerifyCertNames: globalConfig?.verifyPeerCertByName ?? "",
                enableTlsFragment: globalConfig?.enableTlsFragment ?? false,
                fragmentPackets: globalConfig?.fragmentPackets ?? "tlshello",
                fragmentLength: globalConfig?.fragmentLength ?? "50-100",
                fragmentInterval: globalConfig?.fragmentInterval ?? "10-20",
                fragmentMaxSplit: globalConfig?.fragmentMaxSplit ?? "",
                enableMux: globalConfig?.enableMux ?? false,
                muxConcurrency: globalConfig?.muxConcurrency ?? 8,
                enableUdpNoise: globalConfig?.enableUdpNoise ?? false,
                udpNoiseLength: globalConfig?.udpNoiseLength ?? "16-64",
                gamingMode: globalConfig?.gamingMode ?? false
            )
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

    public static func pingRealDelay(
        shareLink: String,
        nodeSpoofSni: String = "",
        timeoutSec: Int = 4,
        url: String = "https://www.gstatic.com/generate_204",
        globalConfig: ProxyConfigModel? = nil
    ) -> Int? {
        return pingBatch(
            shareLinks: [shareLink],
            nodeSpoofSnis: [nodeSpoofSni],
            timeoutSec: timeoutSec,
            url: url,
            globalConfig: globalConfig
        ).first ?? nil
    }
}

import Foundation
import Network

struct PublicIpInfo: Equatable {
    let ip: String
    let country: String
    let isp: String
}

struct SubscriptionFetchOutput {
    let profiles: [SavedProxyProfile]
    let quota: SubscriptionQuota?
    let suggestedName: String
}

enum NetworkChecker {
    private static let pingQueue = DispatchQueue(label: "com.proxyan.client.ping", attributes: .concurrent)

    /// Measures real TCP handshake latency (ms) to the target host:port.
    static func measureTcpPing(host: String, port: Int, timeout: TimeInterval = 3.0, completion: @escaping (Int?) -> Void) {
        let cleanHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        guard !cleanHost.isEmpty, let nwPort = NWEndpoint.Port(rawValue: UInt16(clamping: port)), (1...65535).contains(port) else {
            DispatchQueue.main.async {
                completion(nil)
            }
            return
        }

        let endpointHost = NWEndpoint.Host(cleanHost)
        let conn = NWConnection(host: endpointHost, port: nwPort, using: .tcp)
        let start = DispatchTime.now()
        var finished = false
        let lock = NSLock()

        let finishOnce: (Int?) -> Void = { ms in
            lock.lock()
            defer { lock.unlock() }
            guard !finished else { return }
            finished = true
            conn.cancel()
            DispatchQueue.main.async {
                completion(ms)
            }
        }

        conn.stateUpdateHandler = { state in
            switch state {
            case .ready:
                let nanos = DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds
                let ms = max(1, Int(nanos / 1_000_000))
                finishOnce(ms)
            case .failed, .cancelled:
                finishOnce(nil)
            default:
                break
            }
        }

        conn.start(queue: pingQueue)
        pingQueue.asyncAfter(deadline: .now() + timeout) {
            finishOnce(nil)
        }
    }

    /// Checks public IP, country and ISP over HTTPS through the active VPN/Proxy tunnel.
    static func fetchPublicIp(completion: @escaping (Result<PublicIpInfo, Error>) -> Void) {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 5.5
        cfg.timeoutIntervalForResource = 7.0
        let session = URLSession(configuration: cfg)

        func runFallback(_ prevError: Error?) -> Void {
            guard let fallbackUrl = URL(string: "https://api.ipify.org?format=json") else {
                DispatchQueue.main.async {
                    completion(.failure(prevError ?? URLError(.cannotConnectToHost)))
                }
                return
            }
            var req = URLRequest(url: fallbackUrl)
            req.timeoutInterval = 5.5
            req.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
            session.dataTask(with: req) { fbData, _, fbErr in
                if let fbData = fbData,
                   let json = try? JSONSerialization.jsonObject(with: fbData) as? [String: Any],
                   let ip = json["ip"] as? String, !ip.isEmpty {
                    DispatchQueue.main.async {
                        completion(.success(PublicIpInfo(ip: ip, country: "Online", isp: "")))
                    }
                } else {
                    DispatchQueue.main.async {
                        completion(.failure(fbErr ?? prevError ?? URLError(.timedOut)))
                    }
                }
            }.resume()
        }

        // Primary: ipwho.is (HTTPS, single request returns ip + country + ISP)
        guard let url = URL(string: "https://ipwho.is/") else {
            runFallback(nil)
            return
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 5.5
        req.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        req.setValue("Proxyan-iOS/5.1", forHTTPHeaderField: "User-Agent")

        session.dataTask(with: req) { data, _, error in
            if let data = data,
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let ip = json["ip"] as? String, !ip.isEmpty {
                let cc = (json["country_code"] as? String) ?? ""
                let countryName = (json["country"] as? String) ?? cc
                let isp = ((json["connection"] as? [String: Any])?["isp"] as? String)
                    ?? ((json["connection"] as? [String: Any])?["org"] as? String)
                    ?? ""
                let info = PublicIpInfo(
                    ip: ip,
                    country: cc.isEmpty ? countryName : "\(cc) • \(countryName)",
                    isp: isp
                )
                DispatchQueue.main.async {
                    completion(.success(info))
                }
                return
            }
            runFallback(error)
        }.resume()
    }

    /// Parses `subscription-userinfo: upload=123; download=456; total=789; expire=1700000000`
    static func parseQuotaHeader(_ raw: String?) -> SubscriptionQuota? {
        guard let raw = raw, !raw.isEmpty else { return nil }
        var upload: UInt64?
        var download: UInt64?
        var total: UInt64?
        var expire: TimeInterval?
        for part in raw.split(separator: ";") {
            let kv = part.split(separator: "=", maxSplits: 1)
            guard kv.count == 2 else { continue }
            let key = kv[0].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let val = kv[1].trimmingCharacters(in: .whitespacesAndNewlines)
            switch key {
            case "upload": upload = UInt64(val)
            case "download": download = UInt64(val)
            case "total": total = UInt64(val)
            case "expire":
                if let ts = TimeInterval(val), ts > 0 { expire = ts }
            default: break
            }
        }
        if upload == nil && download == nil && total == nil && expire == nil { return nil }
        return SubscriptionQuota(upload: upload, download: download, total: total, expireEpoch: expire)
    }

    /// Extracts subscription title from `profile-title` header (supports `base64:...`) or URL host.
    private static func extractSuggestedSubName(from response: HTTPURLResponse?, fallbackUrl: URL) -> String {
        if let rawTitle = response?.value(forHTTPHeaderField: "profile-title")?.trimmingCharacters(in: .whitespacesAndNewlines),
           !rawTitle.isEmpty {
            if rawTitle.lowercased().hasPrefix("base64:") {
                let b64 = String(rawTitle.dropFirst("base64:".count))
                if let d = NetworkDiagnostics.decodeBase64Flexible(b64),
                   let s = String(data: d, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !s.isEmpty {
                    return s
                }
            } else {
                return rawTitle
            }
        }
        return fallbackUrl.host ?? "Gói Sub"
    }

    /// Parses raw subscription text (plaintext share links, base64 share links, OR Clash/Mihomo YAML `proxies:`)
    /// into `[SavedProxyProfile]`, stamping optional `subscriptionId` and `groupName`.
    static func parseSubscriptionText(
        _ rawText: String,
        subscriptionId: UUID? = nil,
        groupName: String? = nil
    ) -> [SavedProxyProfile] {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        func stamp(_ items: [SavedProxyProfile]) -> [SavedProxyProfile] {
            guard subscriptionId != nil || groupName != nil else { return items }
            return items.map { item in
                var copy = item
                copy.subscriptionId = subscriptionId
                copy.groupName = groupName
                return copy
            }
        }

        // 1. Direct Clash / Mihomo YAML
        if ClashYamlParser.looksLikeClashYaml(trimmed) {
            let clashProfiles = ClashYamlParser.parseProxies(from: trimmed)
            if !clashProfiles.isEmpty {
                return stamp(clashProfiles)
            }
        }

        // 2. Base64-encoded subscription (could decode to share links OR Clash YAML)
        let decodedText: String
        if !trimmed.contains("://"),
           let b64Data = NetworkDiagnostics.decodeBase64Flexible(trimmed),
           let s = String(data: b64Data, encoding: .utf8) {
            if ClashYamlParser.looksLikeClashYaml(s) {
                let clashProfiles = ClashYamlParser.parseProxies(from: s)
                if !clashProfiles.isEmpty {
                    return stamp(clashProfiles)
                }
            }
            decodedText = s
        } else {
            decodedText = trimmed
        }

        // 3. Line-by-line URI list
        var results: [SavedProxyProfile] = []
        var seenRaw = Set<String>()
        for line in decodedText.components(separatedBy: .newlines) {
            let l = line.trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "\u{FEFF}", with: "")
            guard !l.isEmpty, !l.hasPrefix("#"), !l.hasPrefix("//") else { continue }
            if let parsed = NetworkDiagnostics.parseAnyProxyUri(l) {
                let key = parsed.config.protocolType.rawValue + "|" + parsed.config.host + ":" + String(parsed.config.port) + "|" + parsed.config.rawUri
                if seenRaw.contains(key) { continue }
                seenRaw.insert(key)
                let name = parsed.name ?? "\(parsed.config.protocolType.badge) \(parsed.config.host):\(parsed.config.port)"
                results.append(
                    SavedProxyProfile(
                        name: name,
                        config: parsed.config,
                        subscriptionId: subscriptionId,
                        groupName: groupName
                    )
                )
            }
        }
        return results
    }

    /// Fetches a V2Ray / Happ / Shadowrocket / Clash YAML subscription URL,
    /// automatically falling back to Clash.Meta User-Agent if the server only serves Clash configs.
    static func importSubscription(
        urlString: String,
        subscriptionId: UUID? = nil,
        preferredName: String? = nil,
        completion: @escaping (Result<SubscriptionFetchOutput, Error>) -> Void
    ) {
        let clean = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: clean), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            completion(.failure(URLError(.badURL)))
            return
        }
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 12.0
        cfg.timeoutIntervalForResource = 22.0
        let session = URLSession(configuration: cfg)

        func performFetch(userAgent: String, allowClashRetry: Bool) {
            var req = URLRequest(url: url)
            req.timeoutInterval = 12.0
            req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
            req.setValue("*/*", forHTTPHeaderField: "Accept")

            session.dataTask(with: req) { data, response, error in
                if let error = error {
                    DispatchQueue.main.async { completion(.failure(error)) }
                    return
                }
                guard let data = data, let rawText = String(data: data, encoding: .utf8) else {
                    DispatchQueue.main.async { completion(.failure(URLError(.cannotDecodeContentData))) }
                    return
                }

                let httpResp = response as? HTTPURLResponse
                let quota = parseQuotaHeader(httpResp?.value(forHTTPHeaderField: "subscription-userinfo"))
                let cleanPreferred = preferredName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let finalName = cleanPreferred.isEmpty ? extractSuggestedSubName(from: httpResp, fallbackUrl: url) : cleanPreferred
                let results = parseSubscriptionText(rawText, subscriptionId: subscriptionId, groupName: finalName)

                if results.isEmpty && allowClashRetry {
                    // Retry once with Clash.Meta UA for panels that reject v2rayN UA
                    performFetch(userAgent: "clash.meta/1.18 Proxyan-iOS/5.1", allowClashRetry: false)
                    return
                }

                DispatchQueue.main.async {
                    if results.isEmpty {
                        completion(.failure(NSError(
                            domain: "com.proxyan.client",
                            code: 2,
                            userInfo: [NSLocalizedDescriptionKey: "Không tìm thấy máy chủ hợp lệ nào trong Subscription (đã thử cả V2Ray/Base64 và Clash YAML)"]
                        )))
                    } else {
                        completion(.success(SubscriptionFetchOutput(
                            profiles: results,
                            quota: quota,
                            suggestedName: finalName
                        )))
                    }
                }
            }.resume()
        }

        performFetch(userAgent: "v2rayN/6.0 Proxyan-iOS/5.1", allowClashRetry: true)
    }
}

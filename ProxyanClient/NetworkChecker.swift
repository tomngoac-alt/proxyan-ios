import Foundation
import Network

struct PublicIpInfo: Equatable {
    let ip: String
    let country: String
    let isp: String
}

enum NetworkChecker {
    private static let pingQueue = DispatchQueue(label: "com.proxyan.client.ping", attributes: .concurrent)

    /// Measures real TCP handshake latency (ms) to the target host:port.
    static func measureTcpPing(host: String, port: Int, timeout: TimeInterval = 3.0, completion: @escaping (Int?) -> Void) {
        let cleanHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        guard !cleanHost.isEmpty, let nwPort = NWEndpoint.Port(rawValue: UInt16(clamping: port)), (1...65535).contains(port) else {
            completion(nil)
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
        req.setValue("Proxyan-iOS/5.0", forHTTPHeaderField: "User-Agent")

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

    /// Parses raw subscription text (plaintext or base64) into SavedProxyProfiles.
    static func parseSubscriptionText(_ rawText: String) -> [SavedProxyProfile] {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let decodedText: String
        if !trimmed.contains("://"),
           let b64Data = NetworkDiagnostics.decodeBase64Flexible(trimmed),
           let s = String(data: b64Data, encoding: .utf8) {
            decodedText = s
        } else {
            decodedText = trimmed
        }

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
                results.append(SavedProxyProfile(name: name, config: parsed.config))
            }
        }
        return results
    }

    /// Fetches a Happ/v2Ray-style subscription URL (plain text or base64 list of share links)
    /// and parses subscription-userinfo quota header if present.
    static func importSubscription(
        urlString: String,
        completion: @escaping (Result<([SavedProxyProfile], SubscriptionQuota?), Error>) -> Void
    ) {
        let clean = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: clean), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            completion(.failure(URLError(.badURL)))
            return
        }
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 12.0
        cfg.timeoutIntervalForResource = 20.0
        let session = URLSession(configuration: cfg)

        var req = URLRequest(url: url)
        req.timeoutInterval = 12.0
        // v2rayN UA tells panel servers to return standard base64 share links instead of Clash YAML
        req.setValue("v2rayN/6.0 Proxyan-iOS/5.0", forHTTPHeaderField: "User-Agent")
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
            let quota = parseQuotaHeader((response as? HTTPURLResponse)?.value(forHTTPHeaderField: "subscription-userinfo"))
            let results = parseSubscriptionText(rawText)

            DispatchQueue.main.async {
                if results.isEmpty {
                    let lower = rawText.lowercased()
                    let hint = lower.contains("proxies:") ? " (Đây có vẻ là định dạng Clash YAML — hãy dùng link Sub chuẩn V2Ray/Happ)" : ""
                    completion(.failure(NSError(
                        domain: "com.proxyan.client",
                        code: 2,
                        userInfo: [NSLocalizedDescriptionKey: "Không tìm thấy link VLESS/VMess/Trojan/SS/HY2/WG/SOCKS5/HTTP nào trong Subscription\(hint)"]
                    )))
                } else {
                    completion(.success((results, quota)))
                }
            }
        }.resume()
    }
}

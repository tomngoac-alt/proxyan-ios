import Foundation
import Network

struct PublicIpInfo: Equatable {
    let ip: String
    let country: String
    let isp: String
}

enum NetworkChecker {
    /// Measures real TCP handshake latency (ms) to the target Proxyan IP:Port.
    static func measureTcpPing(host: String, port: Int, timeout: TimeInterval = 3.0, completion: @escaping (Int?) -> Void) {
        let cleanHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanHost.isEmpty, let nwPort = NWEndpoint.Port(rawValue: UInt16(clamping: port)), (1...65535).contains(port) else {
            completion(nil)
            return
        }

        let endpointHost = NWEndpoint.Host(cleanHost)
        let conn = NWConnection(host: endpointHost, port: nwPort, using: .tcp)
        let queue = DispatchQueue(label: "com.example.proxyan.ios.ping")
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

        conn.start(queue: queue)
        queue.asyncAfter(deadline: .now() + timeout) {
            finishOnce(nil)
        }
    }

    /// Checks the current outbound public IP & ISP (through the active VPN/Proxy tunnel).
    static func fetchPublicIp(completion: @escaping (Result<PublicIpInfo, Error>) -> Void) {
        guard let url = URL(string: "http://ip-api.com/json/?fields=status,country,countryCode,isp,query") else {
            return
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 6.0
        req.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData

        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 6.0
        cfg.timeoutIntervalForResource = 8.0
        let session = URLSession(configuration: cfg)

        session.dataTask(with: req) { data, _, error in
            if let data = data,
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let ip = json["query"] as? String, !ip.isEmpty {
                let cc = (json["countryCode"] as? String) ?? ""
                let country = (json["country"] as? String) ?? cc
                let isp = (json["isp"] as? String) ?? ""
                let info = PublicIpInfo(
                    ip: ip,
                    country: cc.isEmpty ? country : "\(cc) • \(country)",
                    isp: isp
                )
                DispatchQueue.main.async {
                    completion(.success(info))
                }
                return
            }

            // Fallback to HTTPS ipify
            guard let fallbackUrl = URL(string: "https://api.ipify.org?format=json") else {
                DispatchQueue.main.async {
                    completion(.failure(error ?? URLError(.cannotConnectToHost)))
                }
                return
            }
            session.dataTask(with: fallbackUrl) { fbData, _, fbErr in
                if let fbData = fbData,
                   let json = try? JSONSerialization.jsonObject(with: fbData) as? [String: Any],
                   let ip = json["ip"] as? String, !ip.isEmpty {
                    DispatchQueue.main.async {
                        completion(.success(PublicIpInfo(ip: ip, country: "Online", isp: "")))
                    }
                } else {
                    DispatchQueue.main.async {
                        completion(.failure(fbErr ?? error ?? URLError(.timedOut)))
                    }
                }
            }.resume()
        }.resume()
    }

    /// Fetches a Happ/v2Ray-style subscription URL (plain text or base64 list of socks5:// or http:// proxy URIs).
    static func importSubscription(urlString: String, completion: @escaping (Result<[SavedProxyProfile], Error>) -> Void) {
        let clean = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: clean) else {
            completion(.failure(URLError(.badURL)))
            return
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 10.0
        req.setValue("Proxyan-iOS/3.0", forHTTPHeaderField: "User-Agent")

        URLSession.shared.dataTask(with: req) { data, _, error in
            if let error = error {
                DispatchQueue.main.async { completion(.failure(error)) }
                return
            }
            guard let data = data, let rawText = String(data: data, encoding: .utf8) else {
                DispatchQueue.main.async { completion(.failure(URLError(.cannotDecodeContentData))) }
                return
            }

            let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
            let decodedText: String
            if !trimmed.contains("://"),
               let b64Data = Data(base64Encoded: trimmed.replacingOccurrences(of: "\n", with: ""), options: .ignoreUnknownCharacters),
               let s = String(data: b64Data, encoding: .utf8) {
                decodedText = s
            } else {
                decodedText = trimmed
            }

            var results: [SavedProxyProfile] = []
            for line in decodedText.components(separatedBy: .newlines) {
                let l = line.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !l.isEmpty, !l.hasPrefix("#") else { continue }
                if let parsed = NetworkDiagnostics.parseProxyUri(l) {
                    let name = parsed.name ?? "\(parsed.config.mode == .socks5Full ? "SOCKS5" : "HTTP") \(parsed.config.host):\(parsed.config.port)"
                    results.append(SavedProxyProfile(name: name, config: parsed.config))
                }
            }

            DispatchQueue.main.async {
                if results.isEmpty {
                    completion(.failure(NSError(
                        domain: "com.proxyan.client",
                        code: 2,
                        userInfo: [NSLocalizedDescriptionKey: "Không tìm thấy link socks5:// hoặc http:// nào trong Subscription"]
                    )))
                } else {
                    completion(.success(results))
                }
            }
        }.resume()
    }
}

import CoreTelephony
import CryptoKit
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

enum ServiceStatusKind: Equatable {
    case ok(Int)       // HTTP reachable with latency in ms
    case restricted    // HTTP 403 / 451 (IP blocked or geo-restricted)
    case unreachable   // Timeout or network error
}

struct ServiceCheckItem: Identifiable, Equatable {
    let id: String
    let name: String
    let status: ServiceStatusKind
}

struct DnsUdpCheckSummary: Equatable {
    let dnsResolverText: String
    let isDnsSafe: Bool
    let udpStatusText: String
    let isUdpOk: Bool
}

struct ScanCandidateItem: Identifiable, Equatable {
    let id: String
    let target: String
    let tag: String
    let latencyMs: Int
}

struct FullDiagnosticsSummary: Equatable {
    let ipv4: String
    let ipv6Status: String
    let isIpv6Leaking: Bool
    let dnsResolverText: String
    let isDnsSafe: Bool
    let udpStatusText: String
    let isUdpOk: Bool
    let mtuText: String
    let recommendedMtu: Int?
    let carrierText: String
    let carrierProfile: CarrierProfileInfo?
    let latencyMs: Int?
}

struct IpQualityReport: Equatable {
    let ip: String
    let country: String
    let isp: String
    let ipTypeLabel: String
    let isCleanResidential: Bool
    let score: Int
    let netflixStatus: String
    let aiSummary: String
    let tiktokStatus: String
    let services: [ServiceCheckItem]
}

/// Zero-buffer streaming speedtest: counts incoming chunk bytes and discards buffers immediately (0 MB RAM spike).
final class DownloadSpeedTester: NSObject, URLSessionDataDelegate {
    typealias ProgressHandler = (_ mbps: Double, _ bytesPerSec: UInt64, _ progress: Double) -> Void
    typealias CompletionHandler = (Result<(mbps: Double, bytesPerSec: UInt64, totalBytes: UInt64), Error>) -> Void

    private let primaryUrl = "https://speed.cloudflare.com/__down?bytes=15000000"
    private let fallbackUrl = "https://cachefly.cachefly.net/10mb.test"
    private let maxDurationSec: Double = 5.0

    private let lock = NSLock()
    private var session: URLSession?
    private var task: URLSessionDataTask?
    private var cutoffWork: DispatchWorkItem?

    private var firstByteTime: DispatchTime?
    private var lastReportTime: DispatchTime = .now()
    private var receivedBytes: UInt64 = 0
    private var didFinish: Bool = false
    private var usingFallback: Bool = false

    private var onProgress: ProgressHandler?
    private var onCompletion: CompletionHandler?

    func start(onProgress: @escaping ProgressHandler, onCompletion: @escaping CompletionHandler) {
        cancel()
        self.onProgress = onProgress
        self.onCompletion = onCompletion
        startAttempt(urlString: primaryUrl, isFallback: false)
    }

    func cancel() {
        lock.lock()
        didFinish = true
        cutoffWork?.cancel()
        cutoffWork = nil
        let oldTask = task
        let oldSession = session
        task = nil
        session = nil
        lock.unlock()

        oldTask?.cancel()
        oldSession?.invalidateAndCancel()
    }

    private func startAttempt(urlString: String, isFallback: Bool) {
        guard let url = URL(string: urlString) else {
            DispatchQueue.main.async { [weak self] in
                self?.onCompletion?(.failure(URLError(.badURL)))
            }
            return
        }

        lock.lock()
        didFinish = false
        usingFallback = isFallback
        firstByteTime = nil
        receivedBytes = 0
        lastReportTime = .now()
        lock.unlock()

        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 6.0
        cfg.timeoutIntervalForResource = maxDurationSec + 4.0
        cfg.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData

        let opQueue = OperationQueue()
        opQueue.maxConcurrentOperationCount = 1
        opQueue.qualityOfService = .userInitiated

        let newSession = URLSession(configuration: cfg, delegate: self, delegateQueue: opQueue)
        var req = URLRequest(url: url)
        req.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        req.setValue("Proxyan-iOS/7.0", forHTTPHeaderField: "User-Agent")

        let dataTask = newSession.dataTask(with: req)

        let timerWork = DispatchWorkItem { [weak self] in
            self?.completeTest(transportError: nil, timedCutoff: true)
        }

        lock.lock()
        self.session = newSession
        self.task = dataTask
        self.cutoffWork = timerWork
        lock.unlock()

        dataTask.resume()
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + maxDurationSec + 0.8, execute: timerWork)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        let chunkLen = UInt64(data.count)
        guard chunkLen > 0 else { return }

        let now = DispatchTime.now()
        var reportSnapshot: (Double, UInt64, Double)? = nil
        var reachedDuration = false

        lock.lock()
        if !didFinish {
            if firstByteTime == nil {
                firstByteTime = now
                lastReportTime = now
            }
            receivedBytes &+= chunkLen

            if let t0 = firstByteTime {
                let elapsed = Double(now.uptimeNanoseconds - t0.uptimeNanoseconds) / 1_000_000_000.0
                let sinceLast = Double(now.uptimeNanoseconds - lastReportTime.uptimeNanoseconds) / 1_000_000_000.0
                if elapsed >= 0.18 && sinceLast >= 0.25 {
                    lastReportTime = now
                    let bps = Double(receivedBytes) / elapsed
                    let mbps = (bps * 8.0) / 1_000_000.0
                    let prog = min(0.98, elapsed / maxDurationSec)
                    reportSnapshot = (mbps, UInt64(max(0, bps)), prog)
                }
                if elapsed >= maxDurationSec {
                    reachedDuration = true
                }
            }
        }
        lock.unlock()

        if let (mbps, bps, prog) = reportSnapshot {
            DispatchQueue.main.async { [weak self] in
                self?.onProgress?(mbps, bps, prog)
            }
        }
        if reachedDuration {
            completeTest(transportError: nil, timedCutoff: true)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        completeTest(transportError: error, timedCutoff: false)
    }

    private func completeTest(transportError: Error?, timedCutoff: Bool) {
        lock.lock()
        guard !didFinish else {
            lock.unlock()
            return
        }
        didFinish = true
        cutoffWork?.cancel()
        cutoffWork = nil
        let bytes = receivedBytes
        let t0 = firstByteTime
        let wasFallback = usingFallback
        let activeTask = task
        let activeSession = session
        task = nil
        session = nil
        lock.unlock()

        activeTask?.cancel()
        activeSession?.invalidateAndCancel()

        if bytes < 16_384 && !wasFallback {
            // Primary CDN blocked or unreachable; try fallback CDN once
            startAttempt(urlString: fallbackUrl, isFallback: true)
            return
        }

        let now = DispatchTime.now()
        if bytes > 0, let start = t0 {
            let elapsed = max(0.15, Double(now.uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000_000.0)
            let bps = Double(bytes) / elapsed
            let mbps = (bps * 8.0) / 1_000_000.0
            DispatchQueue.main.async { [weak self] in
                self?.onProgress?(mbps, UInt64(bps), 1.0)
                self?.onCompletion?(.success((mbps: mbps, bytesPerSec: UInt64(bps), totalBytes: bytes)))
            }
        } else {
            let err = (!timedCutoff ? transportError : nil) ?? NSError(
                domain: "com.proxyan.client",
                code: 40,
                userInfo: [NSLocalizedDescriptionKey: "Không tải được dữ liệu đo tốc độ (kiểm tra kết nối mạng/VPN)"]
            )
            DispatchQueue.main.async { [weak self] in
                self?.onCompletion?(.failure(err))
            }
        }
    }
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

    /// Measures real end-to-end HTTP 204 latency (ms) through a SOCKS5 or HTTP proxy (verifying auth, DNS & Internet reachability).
    static func measureRealProxyPing(
        config: ProxyConfigModel,
        timeoutMs: Int = 3500,
        completion: @escaping (Int?) -> Void
    ) {
        let host = config.host
        let port = config.port
        let isHttp = (config.protocolType == .http)
        let user = config.username
        let pass = config.password
        pingQueue.async {
            let ms = NetworkDiagnostics.probeHttp204ViaProxy(
                proxyHost: host,
                proxyPort: port,
                isHttpProxy: isHttp,
                username: user,
                password: pass,
                timeoutMs: timeoutMs
            )
            DispatchQueue.main.async {
                completion(ms)
            }
        }
    }

    /// Tests unlock status & HTTPS latency to popular international services through the current connection.
    static func checkPopularServices(completion: @escaping ([ServiceCheckItem]) -> Void) {
        let targets: [(id: String, name: String, url: String)] = [
            ("google", "Google", "https://www.gstatic.com/generate_204"),
            ("youtube", "YouTube", "https://www.youtube.com/generate_204"),
            ("tiktok", "TikTok", "https://www.tiktok.com/robots.txt"),
            ("chatgpt", "ChatGPT", "https://chatgpt.com/robots.txt"),
            ("telegram", "Telegram", "https://core.telegram.org/favicon.ico")
        ]

        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 4.5
        cfg.timeoutIntervalForResource = 5.5
        cfg.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        let session = URLSession(configuration: cfg)

        let group = DispatchGroup()
        let lock = NSLock()
        var resultsById: [String: ServiceCheckItem] = [:]

        for target in targets {
            guard let url = URL(string: target.url) else { continue }
            group.enter()
            var req = URLRequest(url: url)
            req.timeoutInterval = 4.5
            req.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
            req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 15_8 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
            req.setValue("bytes=0-63", forHTTPHeaderField: "Range")

            let start = DispatchTime.now()
            session.dataTask(with: req) { _, response, error in
                let nanos = DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds
                let ms = max(1, Int(nanos / 1_000_000))
                let kind: ServiceStatusKind
                if error != nil {
                    kind = .unreachable
                } else if let http = response as? HTTPURLResponse {
                    if http.statusCode == 403 || http.statusCode == 451 {
                        kind = .restricted
                    } else {
                        kind = .ok(ms)
                    }
                } else {
                    kind = .unreachable
                }

                lock.lock()
                resultsById[target.id] = ServiceCheckItem(id: target.id, name: target.name, status: kind)
                lock.unlock()
                group.leave()
            }.resume()
        }

        session.finishTasksAndInvalidate()

        group.notify(queue: .main) {
            let ordered = targets.compactMap { resultsById[$0.id] }
            completion(ordered)
        }
    }

    /// Checks active DNS resolver location (DNS Leak Test via edns.ip-api.com + CF trace fallback) and real RFC 5389 STUN UDP reachability.
    static func checkDnsLeakAndUdp(
        isVpnConnected: Bool,
        routingMode: RoutingMode,
        completion: @escaping (DnsUdpCheckSummary) -> Void
    ) {
        DispatchQueue.global(qos: .userInitiated).async {
            let group = DispatchGroup()
            var dnsText = "Không xác định được máy chủ DNS"
            var dnsSafe = false
            var udpText = "✕ UDP không thông (bị chặn hoặc đang tắt UDP)"
            var udpOk = false

            // 1. DNS Leak Check
            group.enter()
            let randHex = (0..<8).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined()
            let ednsUrlStr = "https://\(randHex).edns.ip-api.com/json"
            let cfg = URLSessionConfiguration.ephemeral
            cfg.timeoutIntervalForRequest = 4.5
            cfg.timeoutIntervalForResource = 5.5
            cfg.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
            let session = URLSession(configuration: cfg)

            func evaluateDns(ip: String, geo: String) {
                let lowerGeo = geo.lowercased()
                let isVnDns = lowerGeo.contains("vietnam") || lowerGeo.contains("viet nam") ||
                    lowerGeo.contains("viettel") || lowerGeo.contains("vnpt") ||
                    lowerGeo.contains("fpt") || lowerGeo.contains("mobifone")
                if isVpnConnected && routingMode == .global && isVnDns {
                    dnsSafe = false
                    dnsText = "⚠ Cảnh báo lộ DNS VN: \(ip) (\(geo))"
                } else {
                    dnsSafe = true
                    dnsText = "✓ DNS: \(ip)\(geo.isEmpty ? "" : " • \(geo)")"
                }
            }

            if let url = URL(string: ednsUrlStr) {
                session.dataTask(with: url) { data, _, _ in
                    if let data = data,
                       let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                       let dnsObj = obj["dns"] as? [String: Any],
                       let ip = dnsObj["ip"] as? String, !ip.isEmpty {
                        let geo = (dnsObj["geo"] as? String) ?? ""
                        evaluateDns(ip: ip, geo: geo)
                        session.finishTasksAndInvalidate()
                        group.leave()
                        return
                    }
                    // Fallback to Cloudflare DoH trace
                    if let fbUrl = URL(string: "https://1.1.1.1/cdn-cgi/trace") {
                        session.dataTask(with: fbUrl) { fbData, _, _ in
                            session.finishTasksAndInvalidate()
                            if let fbData = fbData, let str = String(data: fbData, encoding: .utf8) {
                                var colo = ""
                                var loc = ""
                                for line in str.split(separator: "\n") {
                                    if line.hasPrefix("colo=") { colo = String(line.dropFirst(5)) }
                                    if line.hasPrefix("loc=") { loc = String(line.dropFirst(4)) }
                                }
                                if !colo.isEmpty {
                                    dnsSafe = true
                                    dnsText = "✓ DNS Cloudflare Edge (\(colo)\(loc.isEmpty ? "" : " • \(loc)"))"
                                }
                            }
                            group.leave()
                        }.resume()
                    } else {
                        session.finishTasksAndInvalidate()
                        group.leave()
                    }
                }.resume()
            } else {
                session.finishTasksAndInvalidate()
                group.leave()
            }

            // 2. Real STUN UDP Check
            group.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                if let stun = NetworkDiagnostics.probeStunUdp(timeoutMs: 2600) {
                    udpOk = true
                    udpText = "✓ UDP thông (\(stun.rttMs) ms • \(stun.mappedEndpoint))"
                }
                group.leave()
            }

            group.notify(queue: .main) {
                completion(DnsUdpCheckSummary(
                    dnsResolverText: dnsText,
                    isDnsSafe: dnsSafe,
                    udpStatusText: udpText,
                    isUdpOk: udpOk
                ))
            }
        }
    }

    // MARK: - 4G Bug Host & Cloudflare Clean IP Scanner (v5.5)

    // MARK: - v5.6 One-Tap Diagnostics, Carrier Detection & Blocklist Downloader

    static func detectCarrierOperator(rawIsp: String) -> String {
        var names: [String] = []
        let info = CTTelephonyNetworkInfo()
        if let providers = info.serviceSubscriberCellularProviders {
            for (_, carrier) in providers {
                if let n = carrier.carrierName, !n.isEmpty { names.append(n) }
            }
        }
        if names.isEmpty, let cur = info.serviceCurrentRadioAccessTechnology {
            _ = cur
        }
        if !rawIsp.isEmpty { names.append(rawIsp) }
        return names.joined(separator: " / ")
    }

    static func checkIpv6Leak(isVpnConnected: Bool, completion: @escaping (String, Bool) -> Void) {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 2.8
        cfg.timeoutIntervalForResource = 3.2
        cfg.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        let session = URLSession(configuration: cfg)
        guard let url = URL(string: "https://api6.ipify.org") else {
            DispatchQueue.main.async { completion("✓ Không phát hiện rò rỉ IPv6", false) }
            return
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 2.8
        req.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        session.dataTask(with: req) { data, _, _ in
            session.finishTasksAndInvalidate()
            let ip6 = data.flatMap { String(data: $0, encoding: .utf8) }?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if ip6.contains(":") {
                let leaking = isVpnConnected
                let msg = leaking ? "⚠ Rò rỉ IPv6: \(ip6)" : "ℹ IPv6 mạng thường: \(ip6)"
                DispatchQueue.main.async { completion(msg, leaking) }
            } else {
                DispatchQueue.main.async { completion("✓ IPv6 an toàn (không rò rỉ)", false) }
            }
        }.resume()
    }

    static func runFullDiagnostics(
        isVpnConnected: Bool,
        routingMode: RoutingMode,
        completion: @escaping (FullDiagnosticsSummary) -> Void
    ) {
        DispatchQueue.global(qos: .userInitiated).async {
            let group = DispatchGroup()
            var ipv4Text = "Không lấy được IPv4"
            var ipv6Text = "✓ IPv6 an toàn"
            var ipv6Leak = false
            var dnsText = "Không xác định DNS"
            var dnsSafe = false
            var udpText = "✕ UDP không thông"
            var udpOk = false
            var mtuText = "Chưa dò được MTU"
            var recMtu: Int? = nil
            var carrierText = "Chưa nhận diện được nhà mạng"
            var carrierProfile: CarrierProfileInfo? = nil
            var latencyMs: Int? = nil

            group.enter()
            fetchPublicIp { result in
                if case .success(let info) = result {
                    ipv4Text = "\(info.ip) • \(info.country)"
                    let op = detectCarrierOperator(rawIsp: info.isp)
                    if !op.isEmpty {
                        carrierText = op
                        carrierProfile = CarrierProfileDetector.detect(ispOrOperator: op)
                    }
                }
                group.leave()
            }

            group.enter()
            checkIpv6Leak(isVpnConnected: isVpnConnected) { msg, leaking in
                ipv6Text = msg
                ipv6Leak = leaking
                group.leave()
            }

            group.enter()
            checkDnsLeakAndUdp(isVpnConnected: isVpnConnected, routingMode: routingMode) { summary in
                dnsText = summary.dnsResolverText
                dnsSafe = summary.isDnsSafe
                udpText = summary.udpStatusText
                udpOk = summary.isUdpOk
                group.leave()
            }

            group.enter()
            DispatchQueue.global(qos: .utility).async {
                if let mtuRes = NetworkDiagnostics.probePathMtu() {
                    recMtu = mtuRes.recommendedTunMtu
                    mtuText = "MTU đường truyền ~\(mtuRes.detectedMtu) → khuyến nghị TUN \(mtuRes.recommendedTunMtu)"
                }
                group.leave()
            }

            group.enter()
            measureTcpPing(host: "1.1.1.1", port: 443, timeout: 2.5) { ms in
                latencyMs = ms
                group.leave()
            }

            group.notify(queue: .main) {
                completion(FullDiagnosticsSummary(
                    ipv4: ipv4Text,
                    ipv6Status: ipv6Text,
                    isIpv6Leaking: ipv6Leak,
                    dnsResolverText: dnsText,
                    isDnsSafe: dnsSafe,
                    udpStatusText: udpText,
                    isUdpOk: udpOk,
                    mtuText: mtuText,
                    recommendedMtu: recMtu,
                    carrierText: carrierText,
                    carrierProfile: carrierProfile,
                    latencyMs: latencyMs
                ))
            }
        }
    }

    static func fetchBlocklistFromURL(_ urlString: String, completion: @escaping (Result<(rules: [String], raw: String), Error>) -> Void) {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), url.scheme?.lowercased().hasPrefix("http") == true else {
            DispatchQueue.main.async {
                completion(.failure(NSError(domain: "com.proxyan.client", code: 41, userInfo: [NSLocalizedDescriptionKey: "URL danh sách chặn không hợp lệ"])))
            }
            return
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 12.0
        req.setValue("Proxyan-iOS/7.0", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: req) { data, _, err in
            if let err = err {
                DispatchQueue.main.async { completion(.failure(err)) }
                return
            }
            guard let data = data, data.count < 1_500_000, let raw = String(data: data, encoding: .utf8) else {
                DispatchQueue.main.async {
                    completion(.failure(NSError(domain: "com.proxyan.client", code: 42, userInfo: [NSLocalizedDescriptionKey: "Không đọc được danh sách chặn hoặc file quá lớn"])))
                }
                return
            }
            let rules = NetworkDiagnostics.parseHostsBlocklist(raw)
            DispatchQueue.main.async {
                completion(.success((rules: rules, raw: raw)))
            }
        }.resume()
    }

    static let defaultVnBugHosts: [(host: String, tag: String)] = [
        ("www.speedtest.com", "Speedtest"),
        ("m.tiktok.com", "TikTok"),
        ("v16-webapp.tiktok.com", "TikTok CDN"),
        ("m.youtube.com", "YouTube"),
        ("i.ytimg.com", "YouTube CDN"),
        ("zalo.me", "Zalo"),
        ("chat.zalo.me", "Zalo Chat"),
        ("dl.kgvn.garenanow.com", "Liên Quân"),
        ("cdn.vn.garenanow.com", "Garena CDN"),
        ("m.facebook.com", "Facebook"),
        ("tv360.vn", "Viettel TV360"),
        ("vietteltelecom.vn", "Viettel"),
        ("vnpt.com.vn", "VNPT"),
        ("zingmp3.vn", "ZingMP3"),
        ("shopeemobile.com", "Shopee"),
        ("cdnjs.cloudflare.com", "Cloudflare JS")
    ]

    static let sampleCloudflareCleanIps: [String] = [
        "104.16.132.229", "104.17.112.188", "104.18.22.45", "104.18.38.120",
        "104.19.144.82", "104.21.16.95", "104.21.48.201", "104.26.10.78",
        "172.64.80.1", "172.64.150.42", "172.66.40.115", "172.67.72.164",
        "172.67.180.55", "162.159.36.1", "162.159.135.42", "162.159.152.4",
        "188.114.96.3", "188.114.97.3", "1.1.1.1", "1.0.0.1"
    ]

    /// Measures real TLS 1.2/1.3 SNI handshake latency on port 443 across candidate 4G Bug Hosts.
    static func scanBugHosts(completion: @escaping ([ScanCandidateItem]) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let sem = DispatchSemaphore(value: 6)
            let group = DispatchGroup()
            let lock = NSLock()
            var found: [ScanCandidateItem] = []

            for item in defaultVnBugHosts {
                group.enter()
                sem.wait()
                let tlsOpts = NWProtocolTLS.Options()
                sec_protocol_options_set_tls_server_name(tlsOpts.securityProtocolOptions, item.host)
                let params = NWParameters(tls: tlsOpts)
                let conn = NWConnection(host: NWEndpoint.Host(item.host), port: 443, using: params)
                let start = DispatchTime.now()
                var done = false
                let itemLock = NSLock()

                let finish: (Int?) -> Void = { ms in
                    itemLock.lock()
                    guard !done else {
                        itemLock.unlock()
                        return
                    }
                    done = true
                    itemLock.unlock()
                    conn.cancel()
                    if let ms = ms {
                        lock.lock()
                        found.append(ScanCandidateItem(id: item.host, target: item.host, tag: item.tag, latencyMs: ms))
                        lock.unlock()
                    }
                    sem.signal()
                    group.leave()
                }

                conn.stateUpdateHandler = { st in
                    switch st {
                    case .ready:
                        let ms = max(1, Int((DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000))
                        finish(ms)
                    case .failed, .cancelled:
                        finish(nil)
                    default:
                        break
                    }
                }
                conn.start(queue: pingQueue)
                pingQueue.asyncAfter(deadline: .now() + 2.4) {
                    finish(nil)
                }
            }

            group.notify(queue: .main) {
                completion(found.sorted { $0.latencyMs < $1.latencyMs })
            }
        }
    }

    /// Scans Cloudflare Edge Anycast IPs on port 443 and extracts nearest datacenter `colo` (e.g. SGN, HAN, SIN, HKG).
    static func scanCloudflareCleanIps(completion: @escaping ([ScanCandidateItem]) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let sem = DispatchSemaphore(value: 6)
            let group = DispatchGroup()
            let lock = NSLock()
            var found: [ScanCandidateItem] = []

            for ip in sampleCloudflareCleanIps {
                group.enter()
                sem.wait()
                measureTcpPing(host: ip, port: 443, timeout: 2.0) { ms in
                    guard let ms = ms else {
                        sem.signal()
                        group.leave()
                        return
                    }
                    // Quick HTTP trace on port 80 to identify Cloudflare airport colo (SGN/SIN/HKG...)
                    pingQueue.async {
                        let colo = Self.fetchCloudflareColo(ip: ip, timeoutMs: 1200) ?? "CF:443"
                        lock.lock()
                        found.append(ScanCandidateItem(id: ip, target: ip, tag: colo, latencyMs: ms))
                        lock.unlock()
                        sem.signal()
                        group.leave()
                    }
                }
            }

            group.notify(queue: .main) {
                completion(found.sorted { $0.latencyMs < $1.latencyMs })
            }
        }
    }

    private static func fetchCloudflareColo(ip: String, timeoutMs: Int) -> String? {
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = UInt16(80).bigEndian
        guard ip.withCString({ inet_pton(AF_INET, $0, &addr.sin_addr) == 1 }) else { return nil }

        let fd = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP)
        guard fd >= 0 else { return nil }
        defer { close(fd) }

        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        let flags = fcntl(fd, F_GETFL, 0)
        _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)
        let rc = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        if rc != 0 {
            if errno != EINPROGRESS { return nil }
            var pfd = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
            if poll(&pfd, 1, Int32(timeoutMs)) <= 0 { return nil }
        }
        _ = fcntl(fd, F_SETFL, flags)
        var tv = timeval(tv_sec: 1, tv_usec: 200_000)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

        let req = "GET /cdn-cgi/trace HTTP/1.1\r\nHost: speed.cloudflare.com\r\nUser-Agent: Proxyan/5.5\r\nConnection: close\r\n\r\n"
        let bytes = Array(req.utf8)
        let sent = bytes.withUnsafeBytes { buf -> Int in
            guard let base = buf.baseAddress else { return -1 }
            return send(fd, base, bytes.count, 0)
        }
        guard sent > 0 else { return nil }

        var rbuf = [UInt8](repeating: 0, count: 512)
        let got = rbuf.withUnsafeMutableBytes { buf -> Int in
            guard let base = buf.baseAddress else { return -1 }
            return recv(fd, base, 512, 0)
        }
        guard got > 0, let txt = String(bytes: rbuf[0..<got], encoding: .isoLatin1) else { return nil }
        for line in txt.split(separator: "\n") {
            let clean = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if clean.hasPrefix("colo=") {
                let code = String(clean.dropFirst(5)).trimmingCharacters(in: .whitespaces)
                if !code.isEmpty { return code }
            }
        }
        return nil
    }

    /// Checks public IP, country and ISP over HTTPS through the active VPN/Proxy tunnel.
    static func fetchPublicIp(completion: @escaping (Result<PublicIpInfo, Error>) -> Void) {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 5.5
        cfg.timeoutIntervalForResource = 7.0
        let session = URLSession(configuration: cfg)

        func runFallback(_ prevError: Error?) -> Void {
            guard let fallbackUrl = URL(string: "https://api.ipify.org?format=json") else {
                session.finishTasksAndInvalidate()
                DispatchQueue.main.async {
                    completion(.failure(prevError ?? URLError(.cannotConnectToHost)))
                }
                return
            }
            var req = URLRequest(url: fallbackUrl)
            req.timeoutInterval = 5.5
            req.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
            session.dataTask(with: req) { fbData, _, fbErr in
                session.finishTasksAndInvalidate()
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

        guard let url = URL(string: "https://ipwho.is/") else {
            runFallback(nil)
            return
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 5.5
        req.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        req.setValue("Proxyan-iOS/7.0", forHTTPHeaderField: "User-Agent")

        session.dataTask(with: req) { data, _, error in
            if let data = data,
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let ip = json["ip"] as? String, !ip.isEmpty {
                session.finishTasksAndInvalidate()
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

        if ClashYamlParser.looksLikeClashYaml(trimmed) {
            let clashProfiles = ClashYamlParser.parseProxies(from: trimmed)
            if !clashProfiles.isEmpty {
                return stamp(clashProfiles)
            }
        }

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
                    session.finishTasksAndInvalidate()
                    DispatchQueue.main.async { completion(.failure(error)) }
                    return
                }
                guard let data = data, let rawText = String(data: data, encoding: .utf8) else {
                    session.finishTasksAndInvalidate()
                    DispatchQueue.main.async { completion(.failure(URLError(.cannotDecodeContentData))) }
                    return
                }

                let httpResp = response as? HTTPURLResponse
                let quota = parseQuotaHeader(httpResp?.value(forHTTPHeaderField: "subscription-userinfo"))
                let cleanPreferred = preferredName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let finalName = cleanPreferred.isEmpty ? extractSuggestedSubName(from: httpResp, fallbackUrl: url) : cleanPreferred
                let results = parseSubscriptionText(rawText, subscriptionId: subscriptionId, groupName: finalName)

                if results.isEmpty && allowClashRetry {
                    performFetch(userAgent: "clash.meta/1.18 Proxyan-iOS/5.2", allowClashRetry: false)
                    return
                }

                session.finishTasksAndInvalidate()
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

        performFetch(userAgent: "v2rayN/6.0 Proxyan-iOS/7.0", allowClashRetry: true)
    }

    // MARK: - v5.7 Cloudflare WARP 1-Tap Generator & YouTube Music Data API v3

    static func generateCloudflareWarpProfile(completion: @escaping (Result<SavedProxyProfile, Error>) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let privKey = Curve25519.KeyAgreement.PrivateKey()
            let privB64 = privKey.rawRepresentation.base64EncodedString()
            let pubB64 = privKey.publicKey.rawRepresentation.base64EncodedString()

            let iso = ISO8601DateFormatter()
            iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            let tosStr = iso.string(from: Date())

            guard let url = URL(string: "https://api.cloudflareclient.com/v0a2158/reg") else {
                DispatchQueue.main.async {
                    completion(.failure(NSError(domain: "com.proxyan.client", code: 70, userInfo: [NSLocalizedDescriptionKey: "URL WARP không hợp lệ"])))
                }
                return
            }
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.timeoutInterval = 12.0
            req.setValue("application/json; charset=UTF-8", forHTTPHeaderField: "Content-Type")
            req.setValue("okhttp/3.12.1", forHTTPHeaderField: "User-Agent")
            let bodyDict: [String: Any] = [
                "key": pubB64,
                "install_id": "",
                "fcm_token": "",
                "tos": tosStr,
                "model": "PC",
                "type": "Android",
                "locale": "en_US"
            ]
            req.httpBody = try? JSONSerialization.data(withJSONObject: bodyDict)

            let cfg = URLSessionConfiguration.ephemeral
            cfg.timeoutIntervalForRequest = 12.0
            let session = URLSession(configuration: cfg)
            session.dataTask(with: req) { data, response, err in
                session.finishTasksAndInvalidate()
                if let err = err {
                    DispatchQueue.main.async { completion(.failure(err)) }
                    return
                }
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                guard (200...299).contains(code),
                      let data = data,
                      let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let cfCfg = root["config"] as? [String: Any] else {
                    DispatchQueue.main.async {
                        completion(.failure(NSError(domain: "com.proxyan.client", code: 71, userInfo: [NSLocalizedDescriptionKey: "Cloudflare WARP từ chối đăng ký (HTTP \(code)). Hãy thử lại sau."])))
                    }
                    return
                }
                let iface = cfCfg["interface"] as? [String: Any]
                let addrs = iface?["addresses"] as? [String: Any]
                let v4 = (addrs?["v4"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "172.16.0.2"
                let peers = cfCfg["peers"] as? [[String: Any]]
                let peer0 = peers?.first
                let peerPub = (peer0?["public_key"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "bmXOC+F1FxEMF9dyiK2H5/1SUtzH0JuVo51h2wPfgyo="
                let endpointHostRaw = ((peer0?["endpoint"] as? [String: Any])?["host"] as? String) ?? "engage.cloudflareclient.com:2408"
                let hostParts = endpointHostRaw.split(separator: ":")
                let host = hostParts.first.map(String.init) ?? "engage.cloudflareclient.com"
                let port = (hostParts.count >= 2 ? Int(hostParts[1]) : nil) ?? 2408

                var reservedParam = ""
                if let clientId = cfCfg["client_id"] as? String,
                   let cidData = Data(base64Encoded: clientId),
                   cidData.count >= 3 {
                    reservedParam = "&reserved=\(cidData[0]),\(cidData[1]),\(cidData[2])"
                }

                var allowed = CharacterSet.urlQueryAllowed
                allowed.remove(charactersIn: "+/=&?")
                let encPriv = privB64.addingPercentEncoding(withAllowedCharacters: allowed) ?? privB64
                let encPub = peerPub.addingPercentEncoding(withAllowedCharacters: allowed) ?? peerPub
                let wgUri = "wireguard://\(encPriv)@\(host):\(port)?publickey=\(encPub)&address=\(v4)/32&mtu=1280\(reservedParam)#Cloudflare%20WARP"

                let prof = SavedProxyProfile(
                    name: "☁️ Cloudflare WARP (Free)",
                    config: ProxyConfigModel(
                        protocolType: .wireguard,
                        rawUri: wgUri,
                        host: host,
                        port: port
                    )
                )
                DispatchQueue.main.async { completion(.success(prof)) }
            }.resume()
        }
    }

    static func fetchYoutubeMusic(
        apiKey: String,
        query: String?,
        completion: @escaping (Result<[MusicTrack], Error>) -> Void
    ) {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else {
            DispatchQueue.main.async {
                completion(.failure(NSError(domain: "com.proxyan.client", code: 80, userInfo: [NSLocalizedDescriptionKey: "Chưa nhập YouTube Data API v3 Key."])))
            }
            return
        }
        let qTrim = (query ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        var comps: URLComponents?
        if qTrim.isEmpty {
            comps = URLComponents(string: "https://www.googleapis.com/youtube/v3/videos")
            comps?.queryItems = [
                URLQueryItem(name: "part", value: "snippet"),
                URLQueryItem(name: "chart", value: "mostPopular"),
                URLQueryItem(name: "videoCategoryId", value: "10"),
                URLQueryItem(name: "regionCode", value: "VN"),
                URLQueryItem(name: "maxResults", value: "20"),
                URLQueryItem(name: "key", value: key)
            ]
        } else {
            comps = URLComponents(string: "https://www.googleapis.com/youtube/v3/search")
            comps?.queryItems = [
                URLQueryItem(name: "part", value: "snippet"),
                URLQueryItem(name: "type", value: "video"),
                URLQueryItem(name: "videoCategoryId", value: "10"),
                URLQueryItem(name: "maxResults", value: "20"),
                URLQueryItem(name: "q", value: qTrim),
                URLQueryItem(name: "key", value: key)
            ]
        }
        guard let url = comps?.url else {
            DispatchQueue.main.async {
                completion(.failure(NSError(domain: "com.proxyan.client", code: 81, userInfo: [NSLocalizedDescriptionKey: "URL tìm kiếm YouTube không hợp lệ."])))
            }
            return
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 10.0
        req.setValue("Proxyan-iOS/7.0", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: req) { data, response, err in
            if let err = err {
                DispatchQueue.main.async { completion(.failure(err)) }
                return
            }
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard let data = data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                DispatchQueue.main.async {
                    completion(.failure(NSError(domain: "com.proxyan.client", code: 82, userInfo: [NSLocalizedDescriptionKey: "Không đọc được phản hồi YouTube API (HTTP \(code))."])))
                }
                return
            }
            if let errObj = json["error"] as? [String: Any],
               let msg = errObj["message"] as? String {
                DispatchQueue.main.async {
                    completion(.failure(NSError(domain: "com.proxyan.client", code: code, userInfo: [NSLocalizedDescriptionKey: "YouTube API: \(msg)"])))
                }
                return
            }
            let items = json["items"] as? [[String: Any]] ?? []
            var tracks: [MusicTrack] = []
            for item in items {
                let vid: String
                if let idStr = item["id"] as? String {
                    vid = idStr
                } else if let idDict = item["id"] as? [String: Any], let v = idDict["videoId"] as? String {
                    vid = v
                } else { continue }
                guard !vid.isEmpty, let snip = item["snippet"] as? [String: Any] else { continue }
                let rawTitle = (snip["title"] as? String) ?? "Bài hát"
                let title = rawTitle
                    .replacingOccurrences(of: "&amp;", with: "&")
                    .replacingOccurrences(of: "&quot;", with: "\"")
                    .replacingOccurrences(of: "&#39;", with: "'")
                let channel = (snip["channelTitle"] as? String) ?? "YouTube Music"
                let thumbs = snip["thumbnails"] as? [String: Any]
                let med = (thumbs?["medium"] as? [String: Any])?["url"] as? String
                    ?? (thumbs?["default"] as? [String: Any])?["url"] as? String ?? ""
                tracks.append(MusicTrack(videoId: vid, title: title, channel: channel, thumbnailUrl: med, streamUrl: "", isLiveRadio: false))
            }
            DispatchQueue.main.async { completion(.success(tracks)) }
        }.resume()
    }

    // MARK: - v7.0 Synced Lyrics (LRCLIB), YouTube Playlist Import & IP Cleanliness / Deep Unlock

    static func cleanSongQuery(title: String, artist: String) -> String {
        var s = title
        let noisePatterns = [
            #"\([^\)]*(official|video|mv|lyric|audio|hd|4k|live|ver|remix|prod)[^\)]*\)"#,
            #"\[[^\]]*(official|video|mv|lyric|audio|hd|4k|live|ver|remix)[^\]]*\]"#,
            #"\|.*$"#
        ]
        for pat in noisePatterns {
            if let rx = try? NSRegularExpression(pattern: pat, options: .caseInsensitive) {
                s = rx.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: " ")
            }
        }
        let cleaned = s.replacingOccurrences(of: "  ", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        if !artist.isEmpty && !cleaned.lowercased().contains(artist.lowercased()) && !artist.lowercased().contains("topic") && !artist.lowercased().contains("official") {
            return "\(cleaned) \(artist)"
        }
        return cleaned
    }

    static func fetchLyrics(title: String, artist: String, completion: @escaping (Result<LyricsResult, Error>) -> Void) {
        let q = cleanSongQuery(title: title, artist: artist)
        guard !q.isEmpty,
              var comps = URLComponents(string: "https://lrclib.net/api/search") else {
            DispatchQueue.main.async {
                completion(.failure(NSError(domain: "com.proxyan.client", code: 95, userInfo: [NSLocalizedDescriptionKey: "Tên bài hát không hợp lệ."])))
            }
            return
        }
        comps.queryItems = [URLQueryItem(name: "q", value: q)]
        guard let url = comps.url else { return }
        var req = URLRequest(url: url)
        req.timeoutInterval = 8.0
        req.setValue("Proxyan-iOS/7.0", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: req) { data, _, err in
            if let err = err {
                DispatchQueue.main.async { completion(.failure(err)) }
                return
            }
            guard let data = data,
                  let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
                  !arr.isEmpty else {
                DispatchQueue.main.async {
                    completion(.failure(NSError(domain: "com.proxyan.client", code: 96, userInfo: [NSLocalizedDescriptionKey: "Không tìm thấy lời bài hát cho \"\(q)\"."])))
                }
                return
            }
            let best = arr.first(where: { !(($0["syncedLyrics"] as? String) ?? "").isEmpty }) ?? arr[0]
            let synced = (best["syncedLyrics"] as? String) ?? ""
            let plain = (best["plainLyrics"] as? String) ?? ""
            let trackTitle = (best["trackName"] as? String) ?? title
            if !synced.isEmpty {
                let parsed = LyricsResult.parseLrc(synced, sourceTrack: trackTitle)
                DispatchQueue.main.async { completion(.success(parsed)) }
            } else if !plain.isEmpty {
                let res = LyricsResult(lines: [], plainText: plain, isSynced: false, sourceTrack: trackTitle)
                DispatchQueue.main.async { completion(.success(res)) }
            } else {
                DispatchQueue.main.async {
                    completion(.failure(NSError(domain: "com.proxyan.client", code: 97, userInfo: [NSLocalizedDescriptionKey: "Bài này là nhạc không lời hoặc chưa có lời."])))
                }
            }
        }.resume()
    }

    static func extractYoutubePlaylistId(from input: String) -> String? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let comps = URLComponents(string: trimmed),
           let listId = comps.queryItems?.first(where: { $0.name.lowercased() == "list" })?.value,
           !listId.isEmpty {
            return listId
        }
        if !trimmed.contains("/") && !trimmed.contains(" ") && trimmed.count >= 12 {
            return trimmed
        }
        return nil
    }

    static func fetchYoutubePlaylist(apiKey: String, playlistUrlOrId: String, completion: @escaping (Result<[MusicTrack], Error>) -> Void) {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else {
            DispatchQueue.main.async {
                completion(.failure(NSError(domain: "com.proxyan.client", code: 98, userInfo: [NSLocalizedDescriptionKey: "Hãy nhập YouTube Data API v3 Key trước."])))
            }
            return
        }
        guard let pid = extractYoutubePlaylistId(from: playlistUrlOrId),
              var comps = URLComponents(string: "https://www.googleapis.com/youtube/v3/playlistItems") else {
            DispatchQueue.main.async {
                completion(.failure(NSError(domain: "com.proxyan.client", code: 99, userInfo: [NSLocalizedDescriptionKey: "Link hoặc ID Playlist YouTube không hợp lệ (cần chứa ?list=...)."])))
            }
            return
        }
        comps.queryItems = [
            URLQueryItem(name: "part", value: "snippet"),
            URLQueryItem(name: "maxResults", value: "30"),
            URLQueryItem(name: "playlistId", value: pid),
            URLQueryItem(name: "key", value: key)
        ]
        guard let url = comps.url else { return }
        var req = URLRequest(url: url)
        req.timeoutInterval = 10.0
        req.setValue("Proxyan-iOS/7.0", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: req) { data, response, err in
            if let err = err {
                DispatchQueue.main.async { completion(.failure(err)) }
                return
            }
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard let data = data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                DispatchQueue.main.async {
                    completion(.failure(NSError(domain: "com.proxyan.client", code: code, userInfo: [NSLocalizedDescriptionKey: "Lỗi đọc Playlist YouTube (HTTP \(code))."])))
                }
                return
            }
            if let errObj = json["error"] as? [String: Any], let msg = errObj["message"] as? String {
                DispatchQueue.main.async {
                    completion(.failure(NSError(domain: "com.proxyan.client", code: code, userInfo: [NSLocalizedDescriptionKey: "YouTube API: \(msg)"])))
                }
                return
            }
            let items = json["items"] as? [[String: Any]] ?? []
            var tracks: [MusicTrack] = []
            for item in items {
                guard let snip = item["snippet"] as? [String: Any],
                      let resId = snip["resourceId"] as? [String: Any],
                      let vid = resId["videoId"] as? String, !vid.isEmpty else { continue }
                let rawTitle = (snip["title"] as? String) ?? "Bài hát"
                if rawTitle == "Deleted video" || rawTitle == "Private video" { continue }
                let title = rawTitle.replacingOccurrences(of: "&amp;", with: "&").replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&#39;", with: "'")
                let ch = (snip["videoOwnerChannelTitle"] as? String) ?? (snip["channelTitle"] as? String) ?? "YouTube Music"
                let thumbs = snip["thumbnails"] as? [String: Any]
                let thumb = (thumbs?["medium"] as? [String: Any])?["url"] as? String ?? ""
                tracks.append(MusicTrack(videoId: vid, title: title, channel: ch, thumbnailUrl: thumb))
            }
            DispatchQueue.main.async { completion(.success(tracks)) }
        }.resume()
    }

    static func checkIpQualityAndUnlock(completion: @escaping (IpQualityReport) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let group = DispatchGroup()
            var ip = "--"
            var country = "--"
            var isp = "--"
            var isCleanRes = true
            var ipTypeLabel = "🏠 Residential / ISP Sạch"
            var baseScore = 88

            let dcKeywords = ["amazon", "aws", "google cloud", "digitalocean", "vultr", "linode", "akamai", "ovh", "hetzner", "oracle", "azure", "microsoft", "alibaba", "tencent", "contabo", "choopa", "cloudflare", "datacamp", "m247", "leaseweb", "hosting", "datacenter", "vps", "server", "cloud"]

            group.enter()
            fetchPublicIp { res in
                if case .success(let info) = res {
                    ip = info.ip
                    country = info.country
                    isp = info.isp
                    let lower = info.isp.lowercased()
                    if dcKeywords.contains(where: { lower.contains($0) }) {
                        isCleanRes = false
                        ipTypeLabel = "🖥 Datacenter / VPS IP"
                        baseScore = 62
                    } else if !lower.isEmpty {
                        isCleanRes = true
                        ipTypeLabel = "🏠 Residential / ISP Sạch"
                        baseScore = 92
                    }
                }
                group.leave()
            }

            let targets: [(id: String, name: String, url: String)] = [
                ("chatgpt", "ChatGPT", "https://chatgpt.com/robots.txt"),
                ("claude", "Claude AI", "https://claude.ai/robots.txt"),
                ("gemini", "Gemini AI", "https://gemini.google.com/robots.txt"),
                ("youtube", "YouTube", "https://www.youtube.com/generate_204"),
                ("tiktok", "TikTok", "https://www.tiktok.com/robots.txt"),
                ("telegram", "Telegram", "https://core.telegram.org/favicon.ico")
            ]
            var results = [ServiceCheckItem?](repeating: nil, count: targets.count)
            let lock = NSLock()
            let cfg = URLSessionConfiguration.ephemeral
            cfg.timeoutIntervalForRequest = 4.5
            cfg.timeoutIntervalForResource = 5.0
            let session = URLSession(configuration: cfg)

            for (idx, t) in targets.enumerated() {
                group.enter()
                guard let url = URL(string: t.url) else { group.leave(); continue }
                var req = URLRequest(url: url)
                req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
                let start = DispatchTime.now()
                session.dataTask(with: req) { _, resp, _ in
                    let ms = max(1, Int((DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000))
                    let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                    let st: ServiceStatusKind = (code == 403 || code == 451) ? .restricted : ((200...499).contains(code) ? .ok(ms) : .unreachable)
                    lock.lock()
                    results[idx] = ServiceCheckItem(id: t.id, name: t.name, status: st)
                    lock.unlock()
                    group.leave()
                }.resume()
            }

            // Netflix Full Region vs Originals-Only check
            var netflixStatus = "✕ Chặn Netflix"
            group.enter()
            func probeCode(_ u: String, done: @escaping (Int) -> Void) {
                guard let url = URL(string: u) else { done(0); return }
                var req = URLRequest(url: url)
                req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
                session.dataTask(with: req) { _, resp, _ in
                    done((resp as? HTTPURLResponse)?.statusCode ?? 0)
                }.resume()
            }
            probeCode("https://www.netflix.com/title/80018499") { codeFull in
                if codeFull == 200 || codeFull == 301 || codeFull == 302 {
                    netflixStatus = "✓ Netflix Full (Mở khoá vùng)"
                    group.leave()
                } else {
                    probeCode("https://www.netflix.com/title/81280792") { codeOrig in
                        netflixStatus = (codeOrig == 200 || codeOrig == 301 || codeOrig == 302) ? "⚠ Netflix Chỉ Originals" : "✕ Netflix bị chặn"
                        group.leave()
                    }
                }
            }

            group.notify(queue: .main) {
                session.finishTasksAndInvalidate()
                let ordered = results.enumerated().map { idx, item in
                    item ?? ServiceCheckItem(id: targets[idx].id, name: targets[idx].name, status: .unreachable)
                }
                let okAi = ordered.prefix(3).filter { if case .ok = $0.status { return true }; return false }.map { $0.name }
                let aiSummary = okAi.isEmpty ? "✕ AI bị hạn chế" : "✓ Mở: \(okAi.joined(separator: ", "))"
                let tt = ordered.first(where: { $0.id == "tiktok" })
                let ttStatus: String
                if let tt = tt, case .ok(let ms) = tt.status {
                    ttStatus = "✓ TikTok Thông (\(ms) ms • \(country))"
                } else {
                    ttStatus = "⚠ TikTok hạn chế / không thông"
                }
                let bonus = (netflixStatus.hasPrefix("✓") ? 6 : 0) + (okAi.count >= 2 ? 4 : -10)
                let finalScore = max(10, min(100, baseScore + bonus))
                completion(IpQualityReport(
                    ip: ip,
                    country: country,
                    isp: isp,
                    ipTypeLabel: ipTypeLabel,
                    isCleanResidential: isCleanRes,
                    score: finalScore,
                    netflixStatus: netflixStatus,
                    aiSummary: aiSummary,
                    tiktokStatus: ttStatus,
                    services: ordered
                ))
            }
        }
    }
}

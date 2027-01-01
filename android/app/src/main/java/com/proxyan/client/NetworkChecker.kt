package com.proxyan.client

import android.os.Handler
import android.os.Looper
import android.util.Base64
import org.json.JSONObject
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.InetSocketAddress
import java.net.Socket
import java.net.URL
import java.util.Locale
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean

data class PublicIpInfo(val ip: String, val country: String, val isp: String)
data class SubscriptionFetchOutput(val profiles: List<SavedProxyProfile>, val quota: SubscriptionQuota?, val suggestedName: String)

sealed class ServiceStatus {
    data class Ok(val ms: Int) : ServiceStatus()
    object Restricted : ServiceStatus()
    object Unreachable : ServiceStatus()
}

data class ServiceCheckItem(val id: String, val name: String, val status: ServiceStatus)

object NetworkChecker {
    private val mainHandler = Handler(Looper.getMainLooper())
    private val ioPool = Executors.newCachedThreadPool()

    private fun runOnMain(block: () -> Unit) {
        if (Looper.myLooper() == Looper.getMainLooper()) block() else mainHandler.post(block)
    }

    fun measureTcpPing(host: String, port: Int, timeoutMs: Int = 3000, callback: (Int?) -> Unit) {
        val cleanHost = host.trim().trim('[', ']', ' ')
        if (cleanHost.isEmpty() || port !in 1..65535) {
            runOnMain { callback(null) }
            return
        }
        ioPool.execute {
            var sock: Socket? = null
            val msResult: Int? = try {
                sock = Socket()
                try { ProxyVpnService.protectSocket(sock) } catch (_: Throwable) {}
                val start = System.nanoTime()
                sock.connect(InetSocketAddress(cleanHost, port), timeoutMs)
                val ms = ((System.nanoTime() - start) / 1_000_000L).toInt()
                maxOf(1, ms)
            } catch (_: Throwable) {
                null
            } finally {
                try { sock?.close() } catch (_: Throwable) {}
            }
            runOnMain { callback(msResult) }
        }
    }

    fun probeHttp204ViaProxySync(cfg: ProxyConfigModel, timeoutMs: Int = 3500, protect: Boolean = true): Int? {
        val cleanHost = cfg.host.trim().trim('[', ']', ' ')
        if (cleanHost.isEmpty() || cfg.port !in 1..65535) return null
        val targetHost = "cp.cloudflare.com"
        val startNs = System.nanoTime()
        var sock: Socket? = null
        return try {
            sock = Socket()
            if (protect) {
                try { ProxyVpnService.protectSocket(sock) } catch (_: Throwable) {}
            }
            sock.tcpNoDelay = true
            sock.soTimeout = maxOf(800, timeoutMs)
            sock.connect(InetSocketAddress(cleanHost, cfg.port), minOf(timeoutMs, 2400))
            val out = sock.getOutputStream()
            val inp = sock.getInputStream()

            fun readExact(len: Int): ByteArray? {
                val buf = ByteArray(len)
                var got = 0
                while (got < len) {
                    val n = inp.read(buf, got, len - got)
                    if (n <= 0) return null
                    got += n
                }
                return buf
            }

            fun readHttpStatusCode(): Int? {
                val buf = ByteArray(256)
                var total = 0
                while (total < 64) {
                    val n = inp.read(buf, total, buf.size - total)
                    if (n <= 0) break
                    total += n
                    val s = String(buf, 0, total, Charsets.ISO_8859_1)
                    if (s.contains("\r\n") || total >= 16) {
                        val firstLine = s.substringBefore("\r\n")
                        val parts = firstLine.split(" ").filter { it.isNotEmpty() }
                        if (parts.size >= 2 && parts[0].uppercase(Locale.US).startsWith("HTTP/")) {
                            return parts[1].toIntOrNull()
                        }
                        break
                    }
                }
                return null
            }

            if (cfg.protocolType == ProxyProtocol.HTTP) {
                val authHeader = if (cfg.username.isNotEmpty() || cfg.password.isNotEmpty()) {
                    val b64 = Base64.encodeToString("${cfg.username}:${cfg.password}".toByteArray(Charsets.UTF_8), Base64.NO_WRAP)
                    "Proxy-Authorization: Basic $b64\r\n"
                } else ""
                val req = "GET http://$targetHost/generate_204 HTTP/1.1\r\nHost: $targetHost\r\nUser-Agent: Proxyan-Android/5.4\r\n${authHeader}Connection: close\r\n\r\n"
                out.write(req.toByteArray(Charsets.UTF_8))
                out.flush()
                val code = readHttpStatusCode() ?: return null
                if (code !in 200..399) return null
            } else {
                val hasAuth = cfg.username.isNotEmpty() || cfg.password.isNotEmpty()
                val greeting = if (hasAuth) byteArrayOf(0x05, 0x02, 0x00, 0x02) else byteArrayOf(0x05, 0x01, 0x00)
                out.write(greeting)
                out.flush()
                val methodResp = readExact(2) ?: return null
                if (methodResp[0].toInt() != 0x05) return null
                when (methodResp[1].toInt() and 0xFF) {
                    0x00 -> {}
                    0x02 -> {
                        val uBytes = cfg.username.toByteArray(Charsets.UTF_8)
                        val pBytes = cfg.password.toByteArray(Charsets.UTF_8)
                        if (uBytes.size > 255 || pBytes.size > 255) return null
                        val authPkt = ByteArray(3 + uBytes.size + pBytes.size)
                        authPkt[0] = 0x01
                        authPkt[1] = uBytes.size.toByte()
                        System.arraycopy(uBytes, 0, authPkt, 2, uBytes.size)
                        authPkt[2 + uBytes.size] = pBytes.size.toByte()
                        System.arraycopy(pBytes, 0, authPkt, 3 + uBytes.size, pBytes.size)
                        out.write(authPkt)
                        out.flush()
                        val authResp = readExact(2) ?: return null
                        if (authResp[1].toInt() != 0x00) return null
                    }
                    else -> return null
                }

                val hBytes = targetHost.toByteArray(Charsets.UTF_8)
                val connReq = ByteArray(7 + hBytes.size)
                connReq[0] = 0x05
                connReq[1] = 0x01
                connReq[2] = 0x00
                connReq[3] = 0x03
                connReq[4] = hBytes.size.toByte()
                System.arraycopy(hBytes, 0, connReq, 5, hBytes.size)
                connReq[5 + hBytes.size] = 0x00
                connReq[6 + hBytes.size] = 0x50 // port 80
                out.write(connReq)
                out.flush()

                val repHead = readExact(4) ?: return null
                if (repHead[0].toInt() != 0x05 || repHead[1].toInt() != 0x00) return null
                when (repHead[3].toInt() and 0xFF) {
                    0x01 -> readExact(6) ?: return null
                    0x04 -> readExact(18) ?: return null
                    0x03 -> {
                        val lenB = readExact(1) ?: return null
                        readExact((lenB[0].toInt() and 0xFF) + 2) ?: return null
                    }
                    else -> return null
                }

                val httpReq = "GET /generate_204 HTTP/1.1\r\nHost: $targetHost\r\nUser-Agent: Proxyan-Android/5.4\r\nConnection: close\r\n\r\n"
                out.write(httpReq.toByteArray(Charsets.UTF_8))
                out.flush()
                val code = readHttpStatusCode() ?: return null
                if (code !in 200..399) return null
            }

            maxOf(1, ((System.nanoTime() - startNs) / 1_000_000L).toInt())
        } catch (_: Throwable) {
            null
        } finally {
            try { sock?.close() } catch (_: Throwable) {}
        }
    }

    fun measureRealProxyPing(cfg: ProxyConfigModel, timeoutMs: Int = 3500, callback: (Int?) -> Unit) {
        val snap = cfg.copyConfig()
        ioPool.execute {
            val ms = probeHttp204ViaProxySync(snap, timeoutMs = timeoutMs, protect = true)
            runOnMain { callback(ms) }
        }
    }

    fun fetchPublicIp(callback: (Result<PublicIpInfo>) -> Unit) {
        ioPool.execute {
            fun httpsGet(urlStr: String, timeoutMs: Int = 6000): String? {
                var conn: HttpURLConnection? = null
                return try {
                    conn = (URL(urlStr).openConnection() as HttpURLConnection).apply {
                        requestMethod = "GET"
                        connectTimeout = timeoutMs
                        readTimeout = timeoutMs
                        setRequestProperty("User-Agent", "Proxyan-Android/5.4")
                        setRequestProperty("Accept", "application/json,text/plain,*/*")
                    }
                    if (conn.responseCode in 200..299) {
                        conn.inputStream.bufferedReader().use { it.readText() }
                    } else null
                } catch (_: Throwable) {
                    null
                } finally {
                    try { conn?.disconnect() } catch (_: Throwable) {}
                }
            }

            try {
                val body1 = httpsGet("https://ipwho.is/")
                if (body1 != null) {
                    try {
                        val json = JSONObject(body1)
                        val ip = json.optString("ip", "")
                        if (ip.isNotEmpty()) {
                            val cc = json.optString("country_code", "")
                            val countryName = json.optString("country", cc)
                            val connObj = json.optJSONObject("connection")
                            val isp = connObj?.optString("isp", "")?.ifEmpty { connObj.optString("org", "") } ?: ""
                            val info = PublicIpInfo(ip, if (cc.isEmpty()) countryName else "$cc • $countryName", isp)
                            runOnMain { callback(Result.success(info)) }
                            return@execute
                        }
                    } catch (_: Throwable) {
                    }
                }
                val body2 = httpsGet("https://api.ipify.org?format=json")
                if (body2 != null) {
                    val ip = JSONObject(body2).optString("ip", "")
                    if (ip.isNotEmpty()) {
                        runOnMain { callback(Result.success(PublicIpInfo(ip, "Online", ""))) }
                        return@execute
                    }
                }
                runOnMain { callback(Result.failure(Exception("Không lấy được IP công khai"))) }
            } catch (t: Throwable) {
                runOnMain { callback(Result.failure(t)) }
            }
        }
    }

    fun checkPopularServices(callback: (List<ServiceCheckItem>) -> Unit) {
        val targets = listOf(
            Triple("google", "Google", "https://www.gstatic.com/generate_204"),
            Triple("youtube", "YouTube", "https://www.youtube.com/generate_204"),
            Triple("tiktok", "TikTok", "https://www.tiktok.com/robots.txt"),
            Triple("chatgpt", "ChatGPT", "https://chatgpt.com/robots.txt"),
            Triple("telegram", "Telegram", "https://core.telegram.org/favicon.ico")
        )
        ioPool.execute {
            val latch = CountDownLatch(targets.size)
            val results = arrayOfNulls<ServiceCheckItem>(targets.size)
            for ((idx, target) in targets.withIndex()) {
                Thread {
                    val (id, name, urlStr) = target
                    var conn: HttpURLConnection? = null
                    val start = System.nanoTime()
                    val status: ServiceStatus = try {
                        conn = (URL(urlStr).openConnection() as HttpURLConnection).apply {
                            requestMethod = "GET"
                            connectTimeout = 4500
                            readTimeout = 4500
                            instanceFollowRedirects = false
                            setRequestProperty("User-Agent", "Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 Chrome/120.0 Mobile Safari/537.36")
                            setRequestProperty("Range", "bytes=0-63")
                        }
                        val code = conn.responseCode
                        val ms = maxOf(1, ((System.nanoTime() - start) / 1_000_000L).toInt())
                        when {
                            code == 403 || code == 451 -> ServiceStatus.Restricted
                            code in 200..499 -> ServiceStatus.Ok(ms)
                            else -> ServiceStatus.Unreachable
                        }
                    } catch (_: Throwable) {
                        ServiceStatus.Unreachable
                    } finally {
                        try { conn?.disconnect() } catch (_: Throwable) {}
                    }
                    results[idx] = ServiceCheckItem(id, name, status)
                    latch.countDown()
                }.start()
            }
            try { latch.await(7, TimeUnit.SECONDS) } catch (_: Throwable) {}
            val ordered = targets.mapIndexed { i, t -> results[i] ?: ServiceCheckItem(t.first, t.second, ServiceStatus.Unreachable) }
            runOnMain { callback(ordered) }
        }
    }

    fun parseQuotaHeader(raw: String?): SubscriptionQuota? {
        if (raw.isNullOrEmpty()) return null
        var upload: Long? = null
        var download: Long? = null
        var total: Long? = null
        var expire: Double? = null
        for (part in raw.split(";")) {
            val kv = part.split("=", limit = 2)
            if (kv.size != 2) continue
            val key = kv[0].trim().lowercase(Locale.US)
            val value = kv[1].trim()
            when (key) {
                "upload" -> upload = value.toLongOrNull()
                "download" -> download = value.toLongOrNull()
                "total" -> total = value.toLongOrNull()
                "expire" -> value.toDoubleOrNull()?.let { if (it > 0) expire = it }
            }
        }
        if (upload == null && download == null && total == null && expire == null) return null
        return SubscriptionQuota(upload = upload, download = download, total = total, expireEpoch = expire)
    }

    private fun extractSuggestedSubName(response: HttpURLConnection?, fallbackUrl: URL): String {
        val rawTitle = try { response?.getHeaderField("profile-title")?.trim() } catch (_: Throwable) { null }
        if (!rawTitle.isNullOrEmpty()) {
            if (rawTitle.lowercase(Locale.US).startsWith("base64:")) {
                val b64 = rawTitle.substring("base64:".length)
                val decoded = NetworkDiagnostics.decodeBase64Flexible(b64)?.toString(Charsets.UTF_8)?.trim()
                if (!decoded.isNullOrEmpty()) return decoded
            } else {
                return rawTitle
            }
        }
        return fallbackUrl.host ?: "Gói Sub"
    }

    fun parseSubscriptionText(
        rawText: String,
        subscriptionId: String? = null,
        groupName: String? = null
    ): List<SavedProxyProfile> {
        val trimmed = rawText.trim()
        if (trimmed.isEmpty()) return emptyList()

        fun stamp(items: List<SavedProxyProfile>): List<SavedProxyProfile> {
            if (subscriptionId == null && groupName == null) return items
            return items.map { it.copy(subscriptionId = subscriptionId, groupName = groupName) }
        }

        if (ClashYamlParser.looksLikeClashYaml(trimmed)) {
            val clash = ClashYamlParser.parseProxies(trimmed)
            if (clash.isNotEmpty()) return stamp(clash)
        }

        var decodedText = trimmed
        if (!trimmed.contains("://")) {
            val decoded = NetworkDiagnostics.decodeBase64Flexible(trimmed)?.toString(Charsets.UTF_8)
            if (decoded != null) {
                if (ClashYamlParser.looksLikeClashYaml(decoded)) {
                    val clash = ClashYamlParser.parseProxies(decoded)
                    if (clash.isNotEmpty()) return stamp(clash)
                }
                decodedText = decoded
            }
        }

        val results = mutableListOf<SavedProxyProfile>()
        val seen = mutableSetOf<String>()
        for (rawLine in decodedText.split("\n", "\r")) {
            val l = rawLine.trim().replace("\uFEFF", "")
            if (l.isEmpty() || l.startsWith("#") || l.startsWith("//")) continue
            val parsed = NetworkDiagnostics.parseAnyProxyUri(l) ?: continue
            val cfg = parsed.second
            val key = "${cfg.protocolType.raw}|${cfg.host}:${cfg.port}|${cfg.rawUri}"
            if (seen.contains(key)) continue
            seen.add(key)
            val name = parsed.first ?: "${cfg.protocolType.badge} ${cfg.host}:${cfg.port}"
            results.add(SavedProxyProfile(name = name, config = cfg, subscriptionId = subscriptionId, groupName = groupName))
        }
        return results
    }

    fun importSubscription(
        urlString: String,
        subscriptionId: String? = null,
        preferredName: String? = null,
        callback: (Result<SubscriptionFetchOutput>) -> Unit
    ) {
        val clean = urlString.trim()
        val url = try { URL(clean) } catch (_: Throwable) {
            runOnMain { callback(Result.failure(Exception("URL Subscription không hợp lệ"))) }
            return
        }
        if (url.protocol.lowercase(Locale.US) != "http" && url.protocol.lowercase(Locale.US) != "https") {
            runOnMain { callback(Result.failure(Exception("URL Subscription không hợp lệ"))) }
            return
        }
        ioPool.execute {
            fun fetchOnce(ua: String): Triple<String?, SubscriptionQuota?, String> {
                var conn: HttpURLConnection? = null
                return try {
                    conn = (url.openConnection() as HttpURLConnection).apply {
                        requestMethod = "GET"
                        connectTimeout = 12000
                        readTimeout = 20000
                        instanceFollowRedirects = true
                        setRequestProperty("User-Agent", ua)
                        setRequestProperty("Accept", "*/*")
                    }
                    val code = conn.responseCode
                    val stream: InputStream = if (code in 200..299) conn.inputStream else conn.errorStream ?: return Triple(null, null, url.host ?: "Gói Sub")
                    val text = stream.bufferedReader().use { it.readText() }
                    val quota = parseQuotaHeader(conn.getHeaderField("subscription-userinfo"))
                    val cleanPreferred = preferredName?.trim() ?: ""
                    val finalName = if (cleanPreferred.isEmpty()) extractSuggestedSubName(conn, url) else cleanPreferred
                    Triple(text, quota, finalName)
                } catch (_: Throwable) {
                    Triple(null, null, preferredName?.trim() ?: (url.host ?: "Gói Sub"))
                } finally {
                    try { conn?.disconnect() } catch (_: Throwable) {}
                }
            }

            try {
                val first = fetchOnce("v2rayN/6.0 Proxyan-Android/5.4")
                var text = first.first
                var quota = first.second
                val finalName = first.third
                var results = if (text != null) parseSubscriptionText(text, subscriptionId, finalName) else emptyList()
                if (results.isEmpty()) {
                    val second = fetchOnce("clash.meta/1.18 Proxyan-Android/5.4")
                    val secondText = second.first
                    if (secondText != null) {
                        text = secondText
                        quota = second.second ?: quota
                        results = parseSubscriptionText(secondText, subscriptionId, finalName)
                    }
                }
                if (results.isEmpty()) {
                    runOnMain {
                        callback(Result.failure(Exception("Không tìm thấy máy chủ hợp lệ nào trong Subscription (đã thử cả V2Ray/Base64 và Clash YAML)")))
                    }
                } else {
                    runOnMain {
                        callback(Result.success(SubscriptionFetchOutput(results, quota, finalName)))
                    }
                }
            } catch (t: Throwable) {
                runOnMain { callback(Result.failure(t)) }
            }
        }
    }
}

class DownloadSpeedTester {
    private val primaryUrl = "https://speed.cloudflare.com/__down?bytes=15000000"
    private val fallbackUrl = "https://cachefly.cachefly.net/10mb.test"
    private val maxDurationSec = 5.0

    private val finished = AtomicBoolean(false)
    private val mainHandler = Handler(Looper.getMainLooper())
    @Volatile private var activeConn: HttpURLConnection? = null

    fun start(
        onProgress: (mbps: Double, bytesPerSec: Long, progress: Double) -> Unit,
        onCompletion: (Result<Triple<Double, Long, Long>>) -> Unit
    ) {
        cancel()
        finished.set(false)
        Thread {
            val res = runAttempt(primaryUrl, onProgress)
            if (res.first < 16384 && !finished.get()) {
                val fb = runAttempt(fallbackUrl, onProgress)
                mainHandler.post { onCompletion(fb.second) }
            } else {
                mainHandler.post { onCompletion(res.second) }
            }
        }.start()
    }

    private fun runAttempt(
        urlStr: String,
        onProgress: (Double, Long, Double) -> Unit
    ): Pair<Long, Result<Triple<Double, Long, Long>>> {
        var conn: HttpURLConnection? = null
        var bytes = 0L
        var firstByteNs = 0L
        var lastReportNs = 0L
        return try {
            conn = (URL(urlStr).openConnection() as HttpURLConnection).apply {
                requestMethod = "GET"
                connectTimeout = 6000
                readTimeout = 6000
                setRequestProperty("User-Agent", "Proxyan-Android/5.4")
                setRequestProperty("Cache-Control", "no-cache")
            }
            activeConn = conn
            val code = conn.responseCode
            if (code !in 200..299) return bytes to Result.failure(Exception("HTTP $code"))
            val buf = ByteArray(16 * 1024)
            conn.inputStream.use { input ->
                while (!finished.get()) {
                    val n = input.read(buf)
                    if (n <= 0) break
                    val now = System.nanoTime()
                    if (firstByteNs == 0L) {
                        firstByteNs = now
                        lastReportNs = now
                    }
                    bytes += n
                    val elapsed = (now - firstByteNs) / 1_000_000_000.0
                    if (elapsed >= 0.18 && (now - lastReportNs) / 1_000_000_000.0 >= 0.25) {
                        lastReportNs = now
                        val bps = bytes / elapsed
                        val mbps = bps * 8.0 / 1_000_000.0
                        val prog = minOf(0.98, elapsed / maxDurationSec)
                        mainHandler.post { onProgress(mbps, bps.toLong(), prog) }
                    }
                    if (elapsed >= maxDurationSec || finished.get()) break
                }
            }
            val elapsed = if (firstByteNs > 0L) maxOf(0.15, (System.nanoTime() - firstByteNs) / 1_000_000_000.0) else 0.0
            if (bytes > 16384 && elapsed > 0) {
                val bps = bytes / elapsed
                val mbps = bps * 8.0 / 1_000_000.0
                mainHandler.post { onProgress(mbps, bps.toLong(), 1.0) }
                bytes to Result.success(Triple(mbps, bps.toLong(), bytes))
            } else {
                bytes to Result.failure(Exception("Không tải được dữ liệu đo tốc độ (kiểm tra kết nối mạng/VPN)"))
            }
        } catch (t: Throwable) {
            if (bytes > 16384 && firstByteNs > 0L) {
                val elapsed = maxOf(0.15, (System.nanoTime() - firstByteNs) / 1_000_000_000.0)
                val bps = bytes / elapsed
                val mbps = bps * 8.0 / 1_000_000.0
                mainHandler.post { onProgress(mbps, bps.toLong(), 1.0) }
                bytes to Result.success(Triple(mbps, bps.toLong(), bytes))
            } else {
                bytes to Result.failure(t)
            }
        } finally {
            try { conn?.disconnect() } catch (_: Throwable) {}
            activeConn = null
        }
    }

    fun cancel() {
        finished.set(true)
        try { activeConn?.disconnect() } catch (_: Throwable) {}
        activeConn = null
    }
}

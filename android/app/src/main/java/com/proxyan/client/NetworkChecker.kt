package com.proxyan.client

import android.os.Handler
import android.os.Looper
import android.util.Base64
import org.json.JSONObject
import java.io.InputStream
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.HttpURLConnection
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.Socket
import java.net.URL
import java.security.SecureRandom
import java.util.Collections
import java.util.Locale
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import javax.net.ssl.SNIHostName
import javax.net.ssl.SSLParameters
import javax.net.ssl.SSLSocket
import javax.net.ssl.SSLSocketFactory

data class PublicIpInfo(val ip: String, val country: String, val isp: String)
data class SubscriptionFetchOutput(val profiles: List<SavedProxyProfile>, val quota: SubscriptionQuota?, val suggestedName: String)
data class DnsUdpCheckSummary(val dnsResolverText: String, val isDnsSafe: Boolean, val udpStatusText: String, val isUdpOk: Boolean)
data class ScanCandidateItem(val target: String, val tag: String, val latencyMs: Int)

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
                val req = "GET http://$targetHost/generate_204 HTTP/1.1\r\nHost: $targetHost\r\nUser-Agent: Proxyan-Android/5.5\r\n${authHeader}Connection: close\r\n\r\n"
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

                val httpReq = "GET /generate_204 HTTP/1.1\r\nHost: $targetHost\r\nUser-Agent: Proxyan-Android/5.5\r\nConnection: close\r\n\r\n"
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
                        setRequestProperty("User-Agent", "Proxyan-Android/5.5")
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

    // MARK: - DNS Leak & Real RFC 5389 STUN UDP Test (v5.5)

    fun probeStunUdpSync(timeoutMs: Int = 2600): Pair<Int, String>? {
        val servers = listOf("stun.cloudflare.com" to 3478, "stun.l.google.com" to 19302)
        val rng = SecureRandom()
        for ((host, port) in servers) {
            var ds: DatagramSocket? = null
            try {
                val addr = InetAddress.getByName(host)
                ds = DatagramSocket()
                ds.soTimeout = maxOf(600, timeoutMs)
                val req = ByteArray(20)
                req[0] = 0x00; req[1] = 0x01 // Binding Request
                req[2] = 0x00; req[3] = 0x00 // Length 0
                req[4] = 0x21; req[5] = 0x12; req[6] = 0xA4.toByte(); req[7] = 0x42 // Magic Cookie
                val txId = ByteArray(12)
                rng.nextBytes(txId)
                System.arraycopy(txId, 0, req, 8, 12)

                val startNs = System.nanoTime()
                ds.send(DatagramPacket(req, req.size, addr, port))
                val respBuf = ByteArray(256)
                val respPkt = DatagramPacket(respBuf, respBuf.size)
                ds.receive(respPkt)
                val got = respPkt.length
                if (got < 20 || respBuf[0].toInt() != 0x01 || respBuf[1].toInt() != 0x01) continue
                var txMatch = true
                for (i in 0 until 12) {
                    if (respBuf[8 + i] != txId[i]) {
                        txMatch = false
                        break
                    }
                }
                if (!txMatch) continue
                val rttMs = maxOf(1, ((System.nanoTime() - startNs) / 1_000_000L).toInt())
                val msgLen = minOf(got - 20, ((respBuf[2].toInt() and 0xFF) shl 8) or (respBuf[3].toInt() and 0xFF))
                var offset = 20
                var mapped = "UDP OK"
                while (offset + 4 <= 20 + msgLen) {
                    val aType = ((respBuf[offset].toInt() and 0xFF) shl 8) or (respBuf[offset + 1].toInt() and 0xFF)
                    val aLen = ((respBuf[offset + 2].toInt() and 0xFF) shl 8) or (respBuf[offset + 3].toInt() and 0xFF)
                    val vStart = offset + 4
                    if (vStart + aLen <= got) {
                        if (aType == 0x0020 && aLen >= 8 && (respBuf[vStart + 1].toInt() and 0xFF) == 0x01) {
                            val xPort = (((respBuf[vStart + 2].toInt() and 0xFF) shl 8) or (respBuf[vStart + 3].toInt() and 0xFF)) xor 0x2112
                            val b1 = (respBuf[vStart + 4].toInt() and 0xFF) xor 0x21
                            val b2 = (respBuf[vStart + 5].toInt() and 0xFF) xor 0x12
                            val b3 = (respBuf[vStart + 6].toInt() and 0xFF) xor 0xA4
                            val b4 = (respBuf[vStart + 7].toInt() and 0xFF) xor 0x42
                            mapped = "$b1.$b2.$b3.$b4:$xPort"
                            break
                        } else if (aType == 0x0001 && aLen >= 8 && (respBuf[vStart + 1].toInt() and 0xFF) == 0x01) {
                            val mPort = ((respBuf[vStart + 2].toInt() and 0xFF) shl 8) or (respBuf[vStart + 3].toInt() and 0xFF)
                            val b1 = respBuf[vStart + 4].toInt() and 0xFF
                            val b2 = respBuf[vStart + 5].toInt() and 0xFF
                            val b3 = respBuf[vStart + 6].toInt() and 0xFF
                            val b4 = respBuf[vStart + 7].toInt() and 0xFF
                            mapped = "$b1.$b2.$b3.$b4:$mPort"
                        }
                    }
                    offset = vStart + ((aLen + 3) and -4)
                }
                return rttMs to mapped
            } catch (_: Throwable) {
            } finally {
                try { ds?.close() } catch (_: Throwable) {}
            }
        }
        return null
    }

    fun checkDnsLeakAndUdp(
        isVpnConnected: Boolean,
        routingMode: RoutingMode,
        callback: (DnsUdpCheckSummary) -> Unit
    ) {
        ioPool.execute {
            val latch = CountDownLatch(2)
            var dnsText = "Không xác định được máy chủ DNS"
            var dnsSafe = false
            var udpText = "✕ UDP không thông (bị chặn hoặc đang tắt UDP)"
            var udpOk = false

            Thread {
                try {
                    val rng = SecureRandom()
                    val rndBytes = ByteArray(8)
                    rng.nextBytes(rndBytes)
                    val hex = rndBytes.joinToString("") { "%02x".format(it) }
                    var resolved = false
                    var conn: HttpURLConnection? = null
                    try {
                        conn = (URL("https://$hex.edns.ip-api.com/json").openConnection() as HttpURLConnection).apply {
                            requestMethod = "GET"
                            connectTimeout = 4500
                            readTimeout = 4500
                            setRequestProperty("User-Agent", "Proxyan-Android/5.5")
                        }
                        if (conn.responseCode in 200..299) {
                            val body = conn.inputStream.bufferedReader().use { it.readText() }
                            val dnsObj = JSONObject(body).optJSONObject("dns")
                            val ip = dnsObj?.optString("ip", "") ?: ""
                            val geo = dnsObj?.optString("geo", "") ?: ""
                            if (ip.isNotEmpty()) {
                                val lower = geo.lowercase(Locale.US)
                                val isVn = lower.contains("vietnam") || lower.contains("viet nam") ||
                                    lower.contains("viettel") || lower.contains("vnpt") ||
                                    lower.contains("fpt") || lower.contains("mobifone")
                                if (isVpnConnected && routingMode == RoutingMode.GLOBAL && isVn) {
                                    dnsSafe = false
                                    dnsText = "⚠ Cảnh báo lộ DNS VN: $ip ($geo)"
                                } else {
                                    dnsSafe = true
                                    dnsText = "✓ DNS: $ip${if (geo.isEmpty()) "" else " • $geo"}"
                                }
                                resolved = true
                            }
                        }
                    } catch (_: Throwable) {
                    } finally {
                        try { conn?.disconnect() } catch (_: Throwable) {}
                    }

                    if (!resolved) {
                        var fbConn: HttpURLConnection? = null
                        try {
                            fbConn = (URL("https://1.1.1.1/cdn-cgi/trace").openConnection() as HttpURLConnection).apply {
                                requestMethod = "GET"
                                connectTimeout = 4000
                                readTimeout = 4000
                            }
                            if (fbConn.responseCode in 200..299) {
                                val txt = fbConn.inputStream.bufferedReader().use { it.readText() }
                                var colo = ""
                                var loc = ""
                                for (l in txt.split("\n")) {
                                    if (l.startsWith("colo=")) colo = l.substring(5).trim()
                                    if (l.startsWith("loc=")) loc = l.substring(4).trim()
                                }
                                if (colo.isNotEmpty()) {
                                    dnsSafe = true
                                    dnsText = "✓ DNS Cloudflare Edge ($colo${if (loc.isEmpty()) "" else " • $loc"})"
                                }
                            }
                        } catch (_: Throwable) {
                        } finally {
                            try { fbConn?.disconnect() } catch (_: Throwable) {}
                        }
                    }
                } finally {
                    latch.countDown()
                }
            }.start()

            Thread {
                try {
                    val stun = probeStunUdpSync(2600)
                    if (stun != null) {
                        udpOk = true
                        udpText = "✓ UDP thông (${stun.first} ms • ${stun.second})"
                    }
                } finally {
                    latch.countDown()
                }
            }.start()

            try { latch.await(6, TimeUnit.SECONDS) } catch (_: Throwable) {}
            runOnMain { callback(DnsUdpCheckSummary(dnsText, dnsSafe, udpText, udpOk)) }
        }
    }

    // MARK: - 4G Bug Host & Cloudflare Clean IP Scanner (v5.5)

    private val defaultVnBugHosts = listOf(
        "www.speedtest.com" to "Speedtest",
        "m.tiktok.com" to "TikTok",
        "v16-webapp.tiktok.com" to "TikTok CDN",
        "m.youtube.com" to "YouTube",
        "i.ytimg.com" to "YouTube CDN",
        "zalo.me" to "Zalo",
        "chat.zalo.me" to "Zalo Chat",
        "dl.kgvn.garenanow.com" to "Liên Quân",
        "cdn.vn.garenanow.com" to "Garena CDN",
        "m.facebook.com" to "Facebook",
        "tv360.vn" to "Viettel TV360",
        "vietteltelecom.vn" to "Viettel",
        "vnpt.com.vn" to "VNPT",
        "zingmp3.vn" to "ZingMP3",
        "shopeemobile.com" to "Shopee",
        "cdnjs.cloudflare.com" to "Cloudflare JS"
    )

    private val sampleCloudflareCleanIps = listOf(
        "104.16.132.229", "104.17.112.188", "104.18.22.45", "104.18.38.120",
        "104.19.144.82", "104.21.16.95", "104.21.48.201", "104.26.10.78",
        "172.64.80.1", "172.64.150.42", "172.66.40.115", "172.67.72.164",
        "172.67.180.55", "162.159.36.1", "162.159.135.42", "162.159.152.4",
        "188.114.96.3", "188.114.97.3", "1.1.1.1", "1.0.0.1"
    )

    fun scanBugHosts(callback: (List<ScanCandidateItem>) -> Unit) {
        ioPool.execute {
            val found = Collections.synchronizedList(mutableListOf<ScanCandidateItem>())
            val pool = Executors.newFixedThreadPool(6)
            val latch = CountDownLatch(defaultVnBugHosts.size)
            val sslFactory = SSLSocketFactory.getDefault() as SSLSocketFactory

            for ((host, tag) in defaultVnBugHosts) {
                pool.execute {
                    var rawSock: Socket? = null
                    var sslSock: SSLSocket? = null
                    try {
                        rawSock = Socket()
                        try { ProxyVpnService.protectSocket(rawSock) } catch (_: Throwable) {}
                        rawSock.soTimeout = 2400
                        val startNs = System.nanoTime()
                        rawSock.connect(InetSocketAddress(host, 443), 2200)
                        sslSock = (sslFactory.createSocket(rawSock, host, 443, true) as SSLSocket).apply {
                            soTimeout = 2400
                            try {
                                val params: SSLParameters = sslParameters
                                params.serverNames = listOf(SNIHostName(host))
                                sslParameters = params
                            } catch (_: Throwable) {
                            }
                        }
                        sslSock.startHandshake()
                        val ms = maxOf(1, ((System.nanoTime() - startNs) / 1_000_000L).toInt())
                        found.add(ScanCandidateItem(host, tag, ms))
                    } catch (_: Throwable) {
                    } finally {
                        try { sslSock?.close() } catch (_: Throwable) {}
                        try { rawSock?.close() } catch (_: Throwable) {}
                        latch.countDown()
                    }
                }
            }
            try { latch.await(8, TimeUnit.SECONDS) } catch (_: Throwable) {}
            pool.shutdownNow()
            val sorted = found.toList().sortedBy { it.latencyMs }
            runOnMain { callback(sorted) }
        }
    }

    fun scanCloudflareCleanIps(callback: (List<ScanCandidateItem>) -> Unit) {
        ioPool.execute {
            val found = Collections.synchronizedList(mutableListOf<ScanCandidateItem>())
            val pool = Executors.newFixedThreadPool(6)
            val latch = CountDownLatch(sampleCloudflareCleanIps.size)

            for (ip in sampleCloudflareCleanIps) {
                pool.execute {
                    var sock443: Socket? = null
                    try {
                        sock443 = Socket()
                        try { ProxyVpnService.protectSocket(sock443) } catch (_: Throwable) {}
                        val startNs = System.nanoTime()
                        sock443.connect(InetSocketAddress(ip, 443), 2000)
                        val ms = maxOf(1, ((System.nanoTime() - startNs) / 1_000_000L).toInt())
                        try { sock443.close() } catch (_: Throwable) {}
                        sock443 = null

                        val colo = fetchCloudflareColoDirect(ip) ?: "CF:443"
                        found.add(ScanCandidateItem(ip, colo, ms))
                    } catch (_: Throwable) {
                    } finally {
                        try { sock443?.close() } catch (_: Throwable) {}
                        latch.countDown()
                    }
                }
            }
            try { latch.await(8, TimeUnit.SECONDS) } catch (_: Throwable) {}
            pool.shutdownNow()
            val sorted = found.toList().sortedBy { it.latencyMs }
            runOnMain { callback(sorted) }
        }
    }

    private fun fetchCloudflareColoDirect(ip: String): String? {
        var s: Socket? = null
        return try {
            s = Socket()
            try { ProxyVpnService.protectSocket(s) } catch (_: Throwable) {}
            s.soTimeout = 1300
            s.connect(InetSocketAddress(ip, 80), 1200)
            val req = "GET /cdn-cgi/trace HTTP/1.1\r\nHost: speed.cloudflare.com\r\nUser-Agent: Proxyan-Android/5.5\r\nConnection: close\r\n\r\n"
            s.getOutputStream().write(req.toByteArray(Charsets.UTF_8))
            s.getOutputStream().flush()
            val buf = ByteArray(512)
            val n = s.getInputStream().read(buf)
            if (n > 0) {
                val txt = String(buf, 0, n, Charsets.ISO_8859_1)
                for (line in txt.split("\n")) {
                    val clean = line.trim()
                    if (clean.startsWith("colo=")) {
                        val c = clean.substring(5).trim()
                        if (c.isNotEmpty()) return c
                    }
                }
            }
            null
        } catch (_: Throwable) {
            null
        } finally {
            try { s?.close() } catch (_: Throwable) {}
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
                val first = fetchOnce("v2rayN/6.0 Proxyan-Android/5.5")
                var text = first.first
                var quota = first.second
                val finalName = first.third
                var results = if (text != null) parseSubscriptionText(text, subscriptionId, finalName) else emptyList()
                if (results.isEmpty()) {
                    val second = fetchOnce("clash.meta/1.18 Proxyan-Android/5.5")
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
                setRequestProperty("User-Agent", "Proxyan-Android/5.5")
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

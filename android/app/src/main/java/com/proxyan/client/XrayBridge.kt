package com.proxyan.client

import android.net.Uri
import android.system.Os
import libXray.DialerController
import libXray.LibXray
import org.json.JSONArray
import org.json.JSONObject
import java.util.Locale
import java.util.concurrent.locks.ReentrantLock
import kotlin.concurrent.withLock

object XrayBridge {
    private val lock = ReentrantLock()
    const val maxPingBatchConfigs = 5

    @Volatile
    private var lowMemConfigured = false

    fun configureLowMemory() {
        if (lowMemConfigured) return
        lowMemConfigured = true
        try {
            Os.setenv("GOGC", "30", true)
            Os.setenv("GOMEMLIMIT", "30MiB", true)
        } catch (_: Throwable) {
        }
    }

    private val adDomainBlocklist = listOf(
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
    )

    private val vnDirectDomainRules = listOf(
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
    )

    const val iosAndroidUpdateBlockDomains =
        "mesu.apple.com, gdmf.apple.com, appldnld.apple.com, updates.cdn-apple.com, " +
            "android.clients.google.com, ota.googleapis.com, update.googleapis.com, " +
            "dl.google.com, play.googleapis.com"

    data class InvokeResult(val success: Boolean, val data: Any?, val error: String?)

    fun invoke(method: String, payload: JSONObject? = null): InvokeResult {
        configureLowMemory()
        val req = JSONObject()
        req.put("apiVersion", 3)
        req.put("method", method)
        if (payload != null) req.put("payload", payload)
        val raw = try {
            lock.withLock { LibXray.invoke(req.toString()) }
        } catch (t: Throwable) {
            return InvokeResult(false, null, "Lỗi gọi LibXray: ${t.localizedMessage}")
        } ?: return InvokeResult(false, null, "LibXray.invoke trả về null")
        val obj = try {
            JSONObject(raw)
        } catch (_: Throwable) {
            return InvokeResult(false, null, "Phản hồi LibXray không hợp lệ")
        }
        val ok = obj.optBoolean("success", false)
        val data = if (obj.has("data") && !obj.isNull("data")) obj.opt("data") else null
        val err = if (obj.has("error") && !obj.isNull("error")) obj.optString("error") else null
        return InvokeResult(ok, data, err)
    }

    fun xrayVersion(): String {
        val res = invoke("xrayVersion")
        val d = res.data as? JSONObject
        return d?.optString("version", "Xray-core")?.ifEmpty { "Xray-core" } ?: "Xray-core"
    }

    fun isXrayRunning(): Boolean {
        val res = invoke("getXrayState")
        val d = res.data as? JSONObject
        return d?.optBoolean("running", false) ?: false
    }

    fun resetConnections() {
        invoke("resetConnections", JSONObject().put("keepLocalAddrs", JSONArray()))
    }

    fun setTunFd(fd: Int) {
        try {
            Os.setenv("xray.tun.fd", fd.toString(), true)
        } catch (_: Throwable) {
        }
    }

    fun installDialerController(protect: (Int) -> Boolean) {
        try {
            val controller = object : DialerController {
                override fun protectFd(p0: Long): Boolean {
                    return try {
                        protect(p0.toInt())
                    } catch (_: Throwable) {
                        false
                    }
                }
            }
            LibXray.registerDialerController(controller)
            LibXray.registerListenerController(controller)
        } catch (_: Throwable) {
        }
    }

    fun cleanDomainInput(raw: String): String {
        var s = raw.trim().lowercase(Locale.US)
        if (s.isEmpty()) return ""
        if (s.contains("://")) {
            try {
                val host = Uri.parse(s).host
                if (!host.isNullOrEmpty()) s = host
            } catch (_: Throwable) {
            }
        } else {
            val slash = s.indexOf('/')
            if (slash >= 0) s = s.substring(0, slash)
            if (s.contains(":") && !s.contains("[")) {
                val colon = s.indexOf(':')
                if (colon >= 0) s = s.substring(0, colon)
            }
        }
        if (s.startsWith("*.")) s = s.substring(2)
        else if (s.startsWith(".")) s = s.substring(1)
        return s.trim(' ', '[', ']')
    }

    private fun isValidIpOrCidr(raw: String): String? {
        val s = raw.trim()
        if (s.isEmpty()) return null
        val parts = s.split("/")
        if (parts.size == 1) {
            val clean = parts[0].trim('[', ']', ' ')
            return if (NetworkDiagnostics.isRawIPAddress(clean)) clean else null
        } else if (parts.size == 2) {
            val ipPart = parts[0].trim('[', ']', ' ')
            val prefix = parts[1].trim().toIntOrNull() ?: return null
            if (!NetworkDiagnostics.isRawIPAddress(ipPart)) return null
            val maxP = if (ipPart.contains(":")) 128 else 32
            if (prefix !in 0..maxP) return null
            return "$ipPart/$prefix"
        }
        return null
    }

    fun parseSmartRoutingTargets(rawItems: List<String>): Pair<List<String>, List<String>> {
        val domains = mutableListOf<String>()
        val ips = mutableListOf<String>()
        for (raw in rawItems) {
            val t = raw.trim()
            if (t.isEmpty()) continue
            val lower = t.lowercase(Locale.US)
            if (lower.startsWith("ip:")) {
                val ipCidr = isValidIpOrCidr(t.substring(3))
                if (ipCidr != null && !ips.contains(ipCidr)) ips.add(ipCidr)
                continue
            }
            val directIp = isValidIpOrCidr(t)
            if (directIp != null) {
                if (!ips.contains(directIp)) ips.add(directIp)
                continue
            }
            if (lower.startsWith("keyword:")) {
                val kw = lower.substring("keyword:".length).trim()
                if (kw.isNotEmpty()) {
                    val r = "keyword:$kw"
                    if (!domains.contains(r)) domains.add(r)
                }
                continue
            }
            if (lower.startsWith("full:")) {
                val d = cleanDomainInput(lower.substring("full:".length))
                if (d.isNotEmpty()) {
                    val r = "full:$d"
                    if (!domains.contains(r)) domains.add(r)
                }
                continue
            }
            if (lower.startsWith("regexp:")) {
                val rx = t.substring("regexp:".length).trim()
                if (rx.isNotEmpty()) {
                    val r = "regexp:$rx"
                    if (!domains.contains(r)) domains.add(r)
                }
                continue
            }
            if (lower.startsWith("domain:")) {
                val d = cleanDomainInput(lower.substring("domain:".length))
                if (d.isNotEmpty()) {
                    val r = "domain:$d"
                    if (!domains.contains(r)) domains.add(r)
                }
                continue
            }
            if (lower.startsWith("*") && lower.endsWith("*") && lower.length >= 3) {
                val kw = lower.substring(1, lower.length - 1).trim()
                if (kw.isNotEmpty()) {
                    val r = "keyword:$kw"
                    if (!domains.contains(r)) domains.add(r)
                }
                continue
            }
            val cleaned = cleanDomainInput(t)
            if (cleaned.isEmpty()) continue
            val maybeIp = isValidIpOrCidr(cleaned)
            if (maybeIp != null) {
                if (!ips.contains(maybeIp)) ips.add(maybeIp)
            } else {
                val rule = "domain:$cleaned"
                if (!domains.contains(rule)) domains.add(rule)
            }
        }
        return domains to ips
    }

    private fun splitDomainInput(raw: String): List<String> {
        return raw.split(Regex("[,;\\n\\r]+"))
            .map { it.trim() }
            .filter { it.isNotEmpty() }
    }

    fun buildRemoteDohServers(raw: String): List<String> {
        val cleaned = raw.split(Regex("[,;\\n\\r]+")).map { it.trim() }.filter { it.isNotEmpty() }
        val source = if (cleaned.isEmpty()) listOf("1.1.1.1", "8.8.8.8") else cleaned
        val dohMap = mapOf(
            "1.1.1.1" to "https://1.1.1.1/dns-query",
            "1.0.0.1" to "https://1.0.0.1/dns-query",
            "1.1.1.2" to "https://1.1.1.2/dns-query",
            "8.8.8.8" to "https://8.8.8.8/dns-query",
            "8.8.4.4" to "https://8.8.4.4/dns-query",
            "9.9.9.9" to "https://9.9.9.9/dns-query",
            "149.112.112.112" to "https://149.112.112.112/dns-query"
        )
        val result = mutableListOf<String>()
        for (srv in source) {
            val lower = srv.lowercase(Locale.US)
            if (lower.startsWith("https://") || lower.startsWith("tcp://") || lower.startsWith("udp://")) {
                if (!result.contains(srv)) result.add(srv)
            } else if (dohMap.containsKey(lower)) {
                val mapped = dohMap[lower]!!
                if (!result.contains(mapped)) result.add(mapped)
            } else {
                val clean = lower.replace("udp+local://", "").replace("udp://", "")
                if (!result.contains(clean)) result.add(clean)
            }
        }
        return if (result.isEmpty()) listOf("https://1.1.1.1/dns-query", "https://8.8.8.8/dns-query") else result
    }

    private fun deepCopy(o: JSONObject?): JSONObject = if (o == null) JSONObject() else JSONObject(o.toString())
    private fun deepCopyArr(a: JSONArray?): JSONArray = if (a == null) JSONArray() else JSONArray(a.toString())

    private fun extractPrimaryProxyOutbound(data: JSONObject?): JSONObject? {
        val outbounds = data?.optJSONArray("outbounds") ?: return null
        if (outbounds.length() == 0) return null
        val nonProxy = setOf("freedom", "blackhole", "dns", "loopback", "loadbalancer")
        for (i in 0 until outbounds.length()) {
            val ob = outbounds.optJSONObject(i) ?: continue
            val proto = ob.optString("protocol", "").lowercase(Locale.US)
            if (!nonProxy.contains(proto)) return deepCopy(ob)
        }
        return outbounds.optJSONObject(0)?.let { deepCopy(it) }
    }

    fun convertLink(link: String): JSONObject? {
        val res = invoke("convertShareLinksToXrayJson", JSONObject().put("text", link))
        if (!res.success) return null
        return extractPrimaryProxyOutbound(res.data as? JSONObject)
    }

    fun validateLink(link: String): String? {
        val res = invoke("convertShareLinksToXrayJson", JSONObject().put("text", link))
        if (res.success && extractPrimaryProxyOutbound(res.data as? JSONObject) != null) return null
        return res.error ?: "Link cấu hình không hợp lệ hoặc định dạng chưa được hỗ trợ"
    }

    private fun extractOutboundTargetAddress(proxyOutbound: JSONObject, fallback: String): String {
        val settings = proxyOutbound.optJSONObject("settings")
        if (settings != null) {
            val vnext = settings.optJSONArray("vnext")
            if (vnext != null && vnext.length() > 0) {
                val addr = vnext.optJSONObject(0)?.optString("address", "") ?: ""
                if (addr.isNotEmpty()) return addr
            }
            val servers = settings.optJSONArray("servers")
            if (servers != null && servers.length() > 0) {
                val addr = servers.optJSONObject(0)?.optString("address", "") ?: ""
                if (addr.isNotEmpty()) return addr
            }
            val addr = settings.optString("address", "")
            if (addr.isNotEmpty()) return addr
        }
        return fallback
    }

    private fun extractMagicLinkExtras(rawLink: String): Pair<String?, JSONObject?> {
        val trimmed = rawLink.trim()
        if (trimmed.isEmpty()) return Pair(null, null)

        fun parseFinalMaskAny(v: Any?): JSONObject? {
            if (v is JSONObject && v.length() > 0) return deepCopy(v)
            if (v is String) {
                val s = v.trim()
                if (s.startsWith("{")) {
                    try {
                        val j = JSONObject(s)
                        if (j.length() > 0) return j
                    } catch (_: Throwable) {
                    }
                }
            }
            return null
        }

        if (trimmed.lowercase(Locale.US).startsWith("vmess://")) {
            val b64 = trimmed.substring("vmess://".length)
            val decoded = NetworkDiagnostics.decodeBase64Flexible(b64)?.toString(Charsets.UTF_8)
            if (decoded != null) {
                try {
                    val obj = JSONObject(decoded)
                    val sp = cleanDomainInput(obj.optString("spoof", ""))
                    val fmRaw = if (obj.has("fm")) obj.opt("fm") else obj.opt("finalmask")
                    val fm = parseFinalMaskAny(fmRaw)
                    return Pair(if (sp.isNotEmpty()) sp else null, fm)
                } catch (_: Throwable) {
                }
            }
            return Pair(null, null)
        }

        try {
            val uri = Uri.parse(trimmed)
            val sp = cleanDomainInput(uri.getQueryParameter("spoof") ?: "")
            val fmRaw = uri.getQueryParameter("fm") ?: uri.getQueryParameter("finalmask")
            val fm = parseFinalMaskAny(fmRaw)
            return Pair(if (sp.isNotEmpty()) sp else null, fm)
        } catch (_: Throwable) {
            return Pair(null, null)
        }
    }

    private fun mergeFinalMask(streamSettings: JSONObject, mask: JSONObject) {
        if (mask.length() == 0) return
        val current = streamSettings.optJSONObject("finalmask")?.let { deepCopy(it) } ?: JSONObject()
        for (arrKey in listOf("tcp", "udp")) {
            val addArr = mask.optJSONArray(arrKey)
            if (addArr != null && addArr.length() > 0) {
                val curArr = current.optJSONArray(arrKey)?.let { deepCopyArr(it) } ?: JSONArray()
                for (i in 0 until addArr.length()) {
                    val item = addArr.opt(i)
                    if (item is JSONObject) curArr.put(deepCopy(item))
                    else if (item != null) curArr.put(item)
                }
                current.put(arrKey, curArr)
            }
        }
        val qp = mask.optJSONObject("quicParams")
        if (qp != null && qp.length() > 0) {
            val curQp = current.optJSONObject("quicParams")?.let { deepCopy(it) } ?: JSONObject()
            val keys = qp.keys()
            while (keys.hasNext()) {
                val k = keys.next()
                curQp.put(k, qp.opt(k))
            }
            current.put("quicParams", curQp)
        }
        val keys = mask.keys()
        while (keys.hasNext()) {
            val k = keys.next()
            if (k != "tcp" && k != "udp" && k != "quicParams") {
                val v = mask.opt(k)
                if (v is JSONObject) current.put(k, deepCopy(v)) else if (v != null) current.put(k, v)
            }
        }
        if (current.length() > 0) streamSettings.put("finalmask", current)
    }

    private fun parseFragmentRangeArray(raw: String, fallback: String, ensureLastNonZero: Boolean): List<String> {
        val valid = mutableListOf<String>()
        for (token in raw.split(",")) {
            val t = token.trim()
            if (t.isEmpty()) continue
            val parts = t.split("-")
            if (parts.size == 1 && parts[0].toIntOrNull() != null) {
                valid.add(t)
            } else if (parts.size == 2) {
                val a = parts[0].trim().toIntOrNull()
                val b = parts[1].trim().toIntOrNull()
                if (a != null && b != null && a >= 0 && b >= a) valid.add(t)
            }
        }
        if (valid.isEmpty()) valid.add(fallback)
        if (ensureLastNonZero) {
            val last = valid.last()
            val firstNum = last.split("-").firstOrNull()?.trim()?.toIntOrNull() ?: 1
            if (firstNum <= 0) valid.add(fallback)
        }
        return valid
    }

    private fun toJsonArray(items: List<String>): JSONArray {
        val arr = JSONArray()
        items.forEach { arr.put(it) }
        return arr
    }

    private fun tuneAndApplyMagicDpi(
        proxyOutbound: JSONObject,
        rawShareLink: String = "",
        fallbackHost: String = "",
        nodeSpoofSni: String = "",
        cfg: ProxyConfigModel
    ) {
        val proto = proxyOutbound.optString("protocol", "").lowercase(Locale.US)
        val streamSettings = proxyOutbound.optJSONObject("streamSettings")?.let { deepCopy(it) } ?: JSONObject()
        val security = streamSettings.optString("security", "").lowercase(Locale.US)
        val network = streamSettings.optString("network", "tcp").lowercase(Locale.US).ifEmpty { "tcp" }

        // 1. Scrub removed Xray v26 allowInsecure & migrate verifyPeerCertInNames array -> string
        val tls0 = streamSettings.optJSONObject("tlsSettings")
        if (tls0 != null) {
            val tls = deepCopy(tls0)
            tls.remove("allowInsecure")
            val oldArr = tls.optJSONArray("verifyPeerCertInNames")
            if (oldArr != null) {
                if (oldArr.length() > 0 && !tls.has("verifyPeerCertByName")) {
                    val names = mutableListOf<String>()
                    for (i in 0 until oldArr.length()) {
                        val s = oldArr.optString(i, "").trim()
                        if (s.isNotEmpty()) names.add(s)
                    }
                    if (names.isNotEmpty()) tls.put("verifyPeerCertByName", names.joinToString(","))
                }
                tls.remove("verifyPeerCertInNames")
            }
            streamSettings.put("tlsSettings", tls)
        }

        // 2. Link ?fm= / ?finalmask=
        val (linkSpoof, linkMask) = extractMagicLinkExtras(rawShareLink)
        if (linkMask != null) mergeFinalMask(streamSettings, linkMask)

        val realServerAddr = extractOutboundTargetAddress(proxyOutbound, fallbackHost).trim('[', ']', ' ')

        // 3. Effective Spoof SNI (Priority: Per-node Spoof -> Link ?spoof= -> Global Spoof -> Auto Spoof)
        var effectiveSpoof = ""
        var usedAutoSpoof = false
        val cleanPerNodeSpoof = cleanDomainInput(nodeSpoofSni)
        if (cleanPerNodeSpoof.isNotEmpty()) {
            effectiveSpoof = cleanPerNodeSpoof
        } else if (!linkSpoof.isNullOrEmpty()) {
            effectiveSpoof = linkSpoof
        } else if (cfg.enableSpoofSni) {
            effectiveSpoof = cleanDomainInput(cfg.spoofSni)
        } else if (cfg.autoSpoofSni && security == "tls") {
            val tls = streamSettings.optJSONObject("tlsSettings")
            val origSni = tls?.optString("serverName", "")?.trim() ?: ""
            if (realServerAddr.isNotEmpty() && !NetworkDiagnostics.isRawIPAddress(realServerAddr) &&
                origSni.isNotEmpty() && realServerAddr.lowercase(Locale.US) != origSni.lowercase(Locale.US)) {
                effectiveSpoof = realServerAddr.lowercase(Locale.US)
                usedAutoSpoof = true
            }
        }

        val trimmedCustomVcn = cfg.verifyPeerCertByName.trim()

        if (effectiveSpoof.isNotEmpty()) {
            if (security == "tls") {
                val tls = streamSettings.optJSONObject("tlsSettings")?.let { deepCopy(it) } ?: JSONObject()
                val origSni = tls.optString("serverName", "").trim()
                val certDomainCandidate = if (origSni.isEmpty()) realServerAddr else origSni
                tls.put("serverName", effectiveSpoof)

                val trustedNames = mutableListOf<String>()
                fun appendTrusted(listStr: String) {
                    for (part in listStr.split(",", ";")) {
                        val t = part.trim()
                        if (t.isNotEmpty() && !trustedNames.contains(t)) trustedNames.add(t)
                    }
                }
                if (trimmedCustomVcn.isNotEmpty()) appendTrusted(trimmedCustomVcn)
                appendTrusted(tls.optString("verifyPeerCertByName", ""))
                if (certDomainCandidate.isNotEmpty() && !NetworkDiagnostics.isRawIPAddress(certDomainCandidate)) {
                    appendTrusted(certDomainCandidate)
                }
                appendTrusted(effectiveSpoof)
                if (trustedNames.isNotEmpty()) {
                    tls.put("verifyPeerCertByName", trustedNames.joinToString(","))
                }
                streamSettings.put("tlsSettings", tls)
            } else if (security == "reality" && !usedAutoSpoof) {
                val reality = streamSettings.optJSONObject("realitySettings")?.let { deepCopy(it) } ?: JSONObject()
                reality.put("serverName", effectiveSpoof)
                streamSettings.put("realitySettings", reality)
            }

            val shouldOverrideHttpHost = !usedAutoSpoof && ((security.isEmpty() || security == "none") || cfg.spoofMode == SpoofSniMode.TLS_AND_HTTP_HOST)
            if (shouldOverrideHttpHost) {
                when (network) {
                    "ws" -> {
                        val ws = streamSettings.optJSONObject("wsSettings")?.let { deepCopy(it) } ?: JSONObject()
                        ws.put("host", effectiveSpoof)
                        val headers = ws.optJSONObject("headers")?.let { deepCopy(it) } ?: JSONObject()
                        headers.put("Host", effectiveSpoof)
                        ws.put("headers", headers)
                        streamSettings.put("wsSettings", ws)
                    }
                    "httpupgrade" -> {
                        val hu = streamSettings.optJSONObject("httpupgradeSettings")?.let { deepCopy(it) } ?: JSONObject()
                        hu.put("host", effectiveSpoof)
                        streamSettings.put("httpupgradeSettings", hu)
                    }
                    "xhttp", "splithttp" -> {
                        val xh = streamSettings.optJSONObject("xhttpSettings")?.let { deepCopy(it) } ?: JSONObject()
                        xh.put("host", effectiveSpoof)
                        streamSettings.put("xhttpSettings", xh)
                    }
                    "http", "h2" -> {
                        val h2 = streamSettings.optJSONObject("httpSettings")?.let { deepCopy(it) } ?: JSONObject()
                        h2.put("host", JSONArray().put(effectiveSpoof))
                        streamSettings.put("httpSettings", h2)
                    }
                }
            }
        } else if (trimmedCustomVcn.isNotEmpty() && security == "tls") {
            val tls = streamSettings.optJSONObject("tlsSettings")?.let { deepCopy(it) } ?: JSONObject()
            tls.put("verifyPeerCertByName", trimmedCustomVcn)
            streamSettings.put("tlsSettings", tls)
        }

        // 4. Firewall Fragment (Xray v26 finalmask.tcp)
        val isTcpTransport = proto != "wireguard" && proto != "hysteria2" &&
            network != "quic" && network != "kcp" && network != "mkcp"
        val existingTcpMasks = streamSettings.optJSONObject("finalmask")?.optJSONArray("tcp")
        var alreadyHasFragment = false
        if (existingTcpMasks != null) {
            for (i in 0 until existingTcpMasks.length()) {
                val m = existingTcpMasks.optJSONObject(i) ?: continue
                if (m.optString("type", "") == "fragment") {
                    alreadyHasFragment = true
                    break
                }
            }
        }

        if (isTcpTransport && !alreadyHasFragment) {
            if (cfg.enableTlsFragment) {
                val targetPackets = if (cfg.fragmentPackets == "1-3") "1-3"
                else if (security == "tls" || security == "reality") "tlshello" else "1-3"
                val lengths = parseFragmentRangeArray(cfg.fragmentLength, "50-100", true)
                val delays = parseFragmentRangeArray(cfg.fragmentInterval, "10-20", false)

                val fragSettings = JSONObject()
                fragSettings.put("packets", targetPackets)
                fragSettings.put("lengths", toJsonArray(lengths))
                fragSettings.put("delays", toJsonArray(delays))

                val cleanMaxSplit = cfg.fragmentMaxSplit.trim()
                if (cleanMaxSplit.isNotEmpty() && cleanMaxSplit != "0") {
                    val parts = cleanMaxSplit.split("-")
                    val valid = (parts.size == 1 && (parts[0].trim().toIntOrNull() ?: 0) > 0) ||
                        (parts.size == 2 && (parts[0].trim().toIntOrNull() ?: 0) > 0 &&
                            (parts[1].trim().toIntOrNull() ?: -1) >= (parts[0].trim().toIntOrNull() ?: 0))
                    if (valid) fragSettings.put("maxSplit", cleanMaxSplit)
                }
                val mask = JSONObject()
                val tcpMasks = JSONArray()
                tcpMasks.put(JSONObject().apply {
                    put("type", "fragment")
                    put("settings", fragSettings)
                })
                mask.put("tcp", tcpMasks)
                mergeFinalMask(streamSettings, mask)
            } else if (effectiveSpoof.isNotEmpty() &&
                (cfg.spoofMode == SpoofSniMode.TLS_RECORD_SPLIT || usedAutoSpoof) &&
                (security == "tls" || security == "reality")) {
                val mask = JSONObject()
                val tcpMasks = JSONArray()
                tcpMasks.put(JSONObject().apply {
                    put("type", "fragment")
                    put("settings", JSONObject().apply {
                        put("packets", "tlshello")
                        put("lengths", JSONArray().put("1-3").put("50-100"))
                        put("delays", JSONArray().put("10-20"))
                    })
                })
                mask.put("tcp", tcpMasks)
                mergeFinalMask(streamSettings, mask)
            }
        }

        // 5. FinalMask UDP Noise (v5.5 — anti-DPI for QUIC / Hysteria2 / WireGuard / UDP)
        if (cfg.enableUdpNoise) {
            val existingUdpMasks = streamSettings.optJSONObject("finalmask")?.optJSONArray("udp")
            var alreadyHasNoise = false
            if (existingUdpMasks != null) {
                for (i in 0 until existingUdpMasks.length()) {
                    val m = existingUdpMasks.optJSONObject(i) ?: continue
                    if (m.optString("type", "") == "noise") {
                        alreadyHasNoise = true
                        break
                    }
                }
            }
            if (!alreadyHasNoise) {
                val cleanRand = parseFragmentRangeArray(cfg.udpNoiseLength, "16-64", true).firstOrNull() ?: "16-64"
                val noiseArr = JSONArray().put(JSONObject().apply {
                    put("rand", cleanRand)
                    put("randRange", "0-255")
                    put("delay", "5-15")
                    put("type", "array")
                })
                val udpMasks = JSONArray().put(JSONObject().apply {
                    put("type", "noise")
                    put("settings", JSONObject().apply {
                        put("reset", "30-60")
                        put("noise", noiseArr)
                    })
                })
                mergeFinalMask(streamSettings, JSONObject().put("udp", udpMasks))
            }
        }

        // 6. TCP keepalive tuning
        val sockopt = streamSettings.optJSONObject("sockopt")?.let { deepCopy(it) } ?: JSONObject()
        sockopt.put("tcpNoDelay", true)
        sockopt.put("tcpKeepAliveIdle", 45)
        sockopt.put("tcpKeepAliveInterval", 15)
        streamSettings.put("sockopt", sockopt)

        proxyOutbound.put("streamSettings", streamSettings)

        // 7. Multiplex (mux.cool + XUDP Full-Cone NAT, safe with VLESS Vision)
        if (cfg.enableMux) {
            val muxProtos = setOf("vless", "vmess", "trojan", "shadowsocks")
            val muxSkipNets = setOf("xhttp", "splithttp", "quic")
            if (muxProtos.contains(proto) && !muxSkipNets.contains(network)) {
                val safeConc = cfg.muxConcurrency.coerceIn(1, 32)
                var hasVisionFlow = false
                val flowStr = proxyOutbound.optJSONObject("settings")
                    ?.optJSONArray("vnext")?.optJSONObject(0)
                    ?.optJSONArray("users")?.optJSONObject(0)
                    ?.optString("flow", "")?.trim() ?: ""
                if (flowStr.isNotEmpty()) hasVisionFlow = true

                proxyOutbound.put("mux", JSONObject().apply {
                    put("enabled", true)
                    put("concurrency", if (hasVisionFlow) -1 else safeConc)
                    put("xudpConcurrency", safeConc)
                    put("xudpProxyUDP443", "allow")
                })
            }
        }
    }

    private fun buildDirectSocksOrHttpOutbound(cfg: ProxyConfigModel): JSONObject {
        val ob = JSONObject()
        ob.put("tag", "proxy")
        ob.put("protocol", if (cfg.protocolType == ProxyProtocol.HTTP) "http" else "socks")
        val settings = JSONObject()
        val servers = JSONArray()
        val server = JSONObject()
        server.put("address", cfg.host.trim('[', ']', ' '))
        server.put("port", cfg.port)
        if (cfg.username.isNotEmpty() || cfg.password.isNotEmpty()) {
            val users = JSONArray()
            users.put(JSONObject().apply {
                put("user", cfg.username)
                put("pass", cfg.password)
            })
            server.put("users", users)
        }
        servers.put(server)
        settings.put("servers", servers)
        ob.put("settings", settings)
        return ob
    }

    fun resolveProxyOutbound(cfg: ProxyConfigModel): Result<JSONObject> {
        if (cfg.protocolType.usesXrayCore) {
            val link = cfg.rawUri.trim()
            if (link.isEmpty()) return Result.failure(IllegalStateException("Thiếu link cấu hình cho ${cfg.protocolType.displayName}"))
            val converted = convertLink(link)
                ?: return Result.failure(IllegalStateException("Không thể phân tích link ${cfg.protocolType.badge}"))
            return Result.success(converted)
        }
        if (cfg.host.trim().isEmpty() || cfg.port !in 1..65535) {
            return Result.failure(IllegalStateException("Địa chỉ hoặc port máy chủ không hợp lệ"))
        }
        return Result.success(buildDirectSocksOrHttpOutbound(cfg))
    }

    fun buildXrayConfig(
        cfg: ProxyConfigModel,
        tunMode: Boolean = true,
        socksPort: Int = 10808,
        bootstrapHost: String? = null,
        bootstrapIPs: List<String> = emptyList(),
        isIPv6OnlyServer: Boolean = false
    ): Result<String> {
        val proxyOutbound = resolveProxyOutbound(cfg).getOrElse { e ->
            return Result.failure(IllegalStateException(e.localizedMessage ?: "Lỗi phân tích cấu hình"))
        }
        val domainStrategy = if (isIPv6OnlyServer) "UseIP" else "UseIPv4"
        proxyOutbound.put("tag", "proxy")
        tuneAndApplyMagicDpi(
            proxyOutbound = proxyOutbound,
            rawShareLink = cfg.rawUri,
            fallbackHost = bootstrapHost ?: cfg.host,
            nodeSpoofSni = cfg.nodeSpoofSni,
            cfg = cfg
        )

        val inboundTag: String
        val inbound: JSONObject
        if (tunMode) {
            inboundTag = "tun-in"
            inbound = JSONObject().apply {
                put("tag", inboundTag)
                put("protocol", "tun")
                put("settings", JSONObject().put("mtu", cfg.mtu.coerceIn(1280, 9000)))
                put("sniffing", JSONObject().apply {
                    put("enabled", true)
                    put("destOverride", JSONArray().put("http").put("tls").put("quic"))
                    put("routeOnly", false)
                })
            }
        } else {
            inboundTag = "socks-in"
            inbound = JSONObject().apply {
                put("tag", inboundTag)
                put("listen", "127.0.0.1")
                put("port", socksPort)
                put("protocol", "socks")
                put("settings", JSONObject().apply {
                    put("auth", "noauth")
                    put("udp", true)
                })
                put("sniffing", JSONObject().apply {
                    put("enabled", true)
                    put("destOverride", JSONArray().put("http").put("tls").put("quic"))
                    put("routeOnly", false)
                })
            }
        }

        val inboundsArr = JSONArray().put(inbound)
        val allInboundTags = JSONArray().put(inboundTag)
        if (tunMode && cfg.enableLanShare) {
            val lanSocksPort = cfg.lanShareSocksPort.coerceIn(1024, 65535)
            val lanHttpPort = cfg.lanShareHttpPort.coerceIn(1024, 65535)
            inboundsArr.put(JSONObject().apply {
                put("tag", "lan-socks-in")
                put("listen", "0.0.0.0")
                put("port", lanSocksPort)
                put("protocol", "socks")
                put("settings", JSONObject().apply {
                    put("auth", "noauth")
                    put("udp", true)
                })
                put("sniffing", JSONObject().apply {
                    put("enabled", true)
                    put("destOverride", JSONArray().put("http").put("tls").put("quic"))
                    put("routeOnly", false)
                })
            })
            allInboundTags.put("lan-socks-in")

            if (lanHttpPort != lanSocksPort) {
                inboundsArr.put(JSONObject().apply {
                    put("tag", "lan-http-in")
                    put("listen", "0.0.0.0")
                    put("port", lanHttpPort)
                    put("protocol", "http")
                    put("settings", JSONObject().apply {
                        put("allowTransparent", false)
                    })
                    put("sniffing", JSONObject().apply {
                        put("enabled", true)
                        put("destOverride", JSONArray().put("http").put("tls").put("quic"))
                        put("routeOnly", false)
                    })
                })
                allInboundTags.put("lan-http-in")
            }
        }

        val outbounds = JSONArray()
        outbounds.put(proxyOutbound)
        outbounds.put(JSONObject().apply {
            put("tag", "direct")
            put("protocol", "freedom")
            put("settings", JSONObject().put("domainStrategy", domainStrategy))
        })
        outbounds.put(JSONObject().apply {
            put("tag", "block")
            put("protocol", "blackhole")
            put("settings", JSONObject())
        })
        outbounds.put(JSONObject().apply {
            put("tag", "dns-out")
            put("protocol", "dns")
            put("settings", JSONObject())
        })

        val rules = JSONArray()

        val (blockedDoms, blockedIps) = parseSmartRoutingTargets(splitDomainInput(cfg.blockedDomains))
        val combinedBlocked = blockedDoms.toMutableList()
        if (cfg.blockAds) {
            for (adRule in adDomainBlocklist) {
                if (!combinedBlocked.contains(adRule)) combinedBlocked.add(adRule)
            }
        }
        if (combinedBlocked.isNotEmpty()) {
            rules.put(JSONObject().apply {
                put("type", "field")
                put("domain", toJsonArray(combinedBlocked))
                put("outboundTag", "block")
            })
        }
        if (blockedIps.isNotEmpty()) {
            rules.put(JSONObject().apply {
                put("type", "field")
                put("ip", toJsonArray(blockedIps))
                put("outboundTag", "block")
            })
        }

        val (customBypassDoms, customBypassIps) = parseSmartRoutingTargets(splitDomainInput(cfg.bypassDomains))
        val bypassRules = mutableListOf<String>()
        if (cfg.routingMode == RoutingMode.BYPASS_VN) {
            bypassRules.addAll(vnDirectDomainRules)
        }
        for (r in customBypassDoms) {
            if (!bypassRules.contains(r)) bypassRules.add(r)
        }
        if (bypassRules.isNotEmpty()) {
            rules.put(JSONObject().apply {
                put("type", "field")
                put("domain", toJsonArray(bypassRules))
                put("outboundTag", "direct")
            })
        }

        val directIpRules = customBypassIps.toMutableList()
        if (cfg.routingMode == RoutingMode.BYPASS_VN) {
            directIpRules.addAll(VnCidrRules.ipv4Cidrs)
        }
        if (directIpRules.isNotEmpty()) {
            rules.put(JSONObject().apply {
                put("type", "field")
                put("ip", toJsonArray(directIpRules))
                put("outboundTag", "direct")
            })
        }

        if (cfg.bypassLan) {
            rules.put(JSONObject().apply {
                put("type", "field")
                put("ip", JSONArray().apply {
                    put("10.0.0.0/8")
                    put("172.16.0.0/12")
                    put("192.168.0.0/16")
                    put("127.0.0.0/8")
                    put("::1/128")
                    put("fc00::/7")
                    put("fe80::/10")
                })
                put("outboundTag", "direct")
            })
        }

        rules.put(JSONObject().apply {
            put("type", "field")
            put("inboundTag", deepCopyArr(allInboundTags))
            put("port", "53")
            put("outboundTag", "dns-out")
        })
        rules.put(JSONObject().apply {
            put("type", "field")
            put("inboundTag", deepCopyArr(allInboundTags))
            put("protocol", JSONArray().put("dns"))
            put("outboundTag", "dns-out")
        })

        if (!cfg.enableUdp) {
            rules.put(JSONObject().apply {
                put("type", "field")
                put("inboundTag", deepCopyArr(allInboundTags))
                put("network", "udp")
                put("outboundTag", "block")
            })
        }

        val dns = JSONObject().apply {
            put("servers", toJsonArray(buildRemoteDohServers(cfg.dnsServer)))
            put("queryStrategy", domainStrategy)
            put("enableParallelQuery", true)
            val cleanBootHost = bootstrapHost?.trim()?.trim('[', ']') ?: ""
            if (cleanBootHost.isNotEmpty() && bootstrapIPs.isNotEmpty() && !NetworkDiagnostics.isRawIPAddress(cleanBootHost)) {
                put("hosts", JSONObject().put(cleanBootHost, toJsonArray(bootstrapIPs)))
            }
        }

        val fullConfig = JSONObject().apply {
            put("log", JSONObject().put("loglevel", "none"))
            put("policy", JSONObject().put("levels", JSONObject().put("0", JSONObject().apply {
                put("handshake", 4)
                put("connIdle", 180)
                put("uplinkOnly", 1)
                put("downlinkOnly", 2)
                put("bufferSize", 4)
            })))
            put("dns", dns)
            put("inbounds", inboundsArr)
            put("outbounds", outbounds)
            put("routing", JSONObject().apply {
                put("domainStrategy", "AsIs")
                put("rules", rules)
            })
        }
        return Result.success(fullConfig.toString())
    }

    fun runXray(xrayJson: String): String? {
        val res = invoke("runXray", JSONObject().put("xrayJson", xrayJson))
        if (res.success) return null
        return res.error ?: "Xray-core không thể khởi chạy"
    }

    fun stopXray() {
        invoke("stopXray")
    }

    fun pingBatch(
        items: List<Pair<String, ProxyConfigModel>>,
        globalCfg: ProxyConfigModel,
        timeoutSec: Int = 4,
        url: String = "https://www.gstatic.com/generate_204"
    ): Map<String, Int?> {
        val result = mutableMapOf<String, Int?>()
        if (items.isEmpty()) return result
        val prepared = mutableListOf<Pair<String, String>>()
        for ((id, itemCfg) in items) {
            val link = itemCfg.rawUri.trim()
            if (!itemCfg.protocolType.usesXrayCore || link.isEmpty()) {
                result[id] = null
                continue
            }
            val ob = convertLink(link)
            if (ob == null) {
                result[id] = null
                continue
            }
            ob.put("tag", "proxy")
            tuneAndApplyMagicDpi(
                proxyOutbound = ob,
                rawShareLink = link,
                fallbackHost = itemCfg.host,
                nodeSpoofSni = itemCfg.nodeSpoofSni,
                cfg = globalCfg
            )
            val pingCfg = JSONObject().apply {
                put("log", JSONObject().put("loglevel", "none"))
                put("outbounds", JSONArray().put(ob))
            }
            prepared.add(id to pingCfg.toString())
        }

        var offset = 0
        while (offset < prepared.size) {
            val end = minOf(offset + maxPingBatchConfigs, prepared.size)
            val slice = prepared.subList(offset, end)
            val configs = JSONArray()
            for ((_, cfgStr) in slice) {
                configs.put(JSONObject().apply {
                    put("xrayJson", cfgStr)
                    put("outboundTag", "proxy")
                })
            }
            val payload = JSONObject().apply {
                put("configs", configs)
                put("timeout", timeoutSec)
                put("url", url)
                put("warm", false)
            }
            val res = invoke("pingBatch", payload)
            val data = res.data as? JSONObject
            val resultsArr = data?.optJSONArray("results")
            if (res.success && resultsArr != null) {
                for (i in slice.indices) {
                    val id = slice[i].first
                    val item = resultsArr.optJSONObject(i)
                    val ok = item?.optBoolean("success", false) ?: false
                    val delay = item?.optLong("delay", 0L) ?: 0L
                    result[id] = if (ok && delay > 0) delay.toInt() else null
                }
            } else {
                for ((id, _) in slice) result[id] = null
            }
            offset = end
        }
        return result
    }
}

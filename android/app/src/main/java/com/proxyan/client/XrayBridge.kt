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

    private val aggressiveAdBlocklist = listOf(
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
        "domain:exoclick.com",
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

    // v5.7 Multi-Node Service Routing domain sets
    val aiServiceDomains = listOf(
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
    )

    val mediaServiceDomains = listOf(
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
    )

    val socialServiceDomains = listOf(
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

    fun buildRemoteDohServers(raw: String, mode: DnsPrivacyMode = DnsPrivacyMode.AUTO): List<String> {
        val cleaned = raw.split(Regex("[,;\\n\\r]+")).map { it.trim() }.filter { it.isNotEmpty() }
        val source = if (cleaned.isEmpty()) listOf("1.1.1.1", "8.8.8.8") else cleaned
        val dohMap = mapOf(
            "1.1.1.1" to "https://1.1.1.1/dns-query",
            "1.0.0.1" to "https://1.0.0.1/dns-query",
            "1.1.1.2" to "https://1.1.1.2/dns-query",
            "8.8.8.8" to "https://8.8.8.8/dns-query",
            "8.8.4.4" to "https://8.8.4.4/dns-query",
            "9.9.9.9" to "https://9.9.9.9/dns-query",
            "149.112.112.112" to "https://149.112.112.112/dns-query",
            "94.140.14.14" to "https://dns.adguard-dns.com/dns-query",
            "94.140.15.15" to "https://dns.adguard-dns.com/dns-query"
        )
        val doqMap = mapOf(
            "1.1.1.1" to "quic+local://1.1.1.1",
            "1.0.0.1" to "quic+local://1.0.0.1",
            "8.8.8.8" to "quic+local://8.8.8.8",
            "8.8.4.4" to "quic+local://8.8.4.4",
            "9.9.9.9" to "quic+local://9.9.9.9",
            "149.112.112.112" to "quic+local://149.112.112.112"
        )

        fun extractHost(srv: String): String {
            var s = srv.trim().lowercase(Locale.US)
            val schemeIdx = s.indexOf("://")
            if (schemeIdx >= 0) s = s.substring(schemeIdx + 3)
            val slash = s.indexOf('/')
            if (slash >= 0) s = s.substring(0, slash)
            if (!s.contains("[")) {
                val colon = s.indexOf(':')
                if (colon >= 0) s = s.substring(0, colon)
            }
            return s.trim('[', ']', ' ')
        }

        val result = mutableListOf<String>()
        for (srv in source) {
            val lower = srv.lowercase(Locale.US)
            val cleanHost = extractHost(srv)
            when (mode) {
                DnsPrivacyMode.PLAIN -> {
                    val target = cleanHost.ifEmpty { srv }
                    if (!result.contains(target)) result.add(target)
                }
                DnsPrivacyMode.DOQ -> {
                    if (lower.startsWith("quic+local://") || lower.startsWith("quic://")) {
                        if (!result.contains(srv)) result.add(srv)
                    } else {
                        val mapped = doqMap[cleanHost] ?: if (cleanHost.isNotEmpty()) "quic+local://$cleanHost" else ""
                        if (mapped.isNotEmpty() && !result.contains(mapped)) result.add(mapped)
                    }
                }
                DnsPrivacyMode.DOH -> {
                    if (lower.startsWith("https://") || lower.startsWith("https+local://")) {
                        if (!result.contains(srv)) result.add(srv)
                    } else {
                        val mapped = dohMap[cleanHost] ?: if (cleanHost.isNotEmpty()) "https://$cleanHost/dns-query" else ""
                        if (mapped.isNotEmpty() && !result.contains(mapped)) result.add(mapped)
                    }
                }
                DnsPrivacyMode.AUTO -> {
                    if (lower.startsWith("https://") || lower.startsWith("tcp://") || lower.startsWith("udp://") || lower.startsWith("quic+local://")) {
                        if (!result.contains(srv)) result.add(srv)
                    } else if (dohMap.containsKey(lower)) {
                        val mapped = dohMap[lower]!!
                        if (!result.contains(mapped)) result.add(mapped)
                    } else {
                        val clean = lower.replace("udp+local://", "").replace("udp://", "")
                        if (!result.contains(clean)) result.add(clean)
                    }
                }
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
        cfg: ProxyConfigModel,
        gamingMode: Boolean = false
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

        // 6. TCP keepalive tuning (gamingMode boosts responsiveness / lower dead-socket idle)
        val sockopt = streamSettings.optJSONObject("sockopt")?.let { deepCopy(it) } ?: JSONObject()
        sockopt.put("tcpNoDelay", true)
        sockopt.put("tcpKeepAliveIdle", if (gamingMode) 15 else 45)
        sockopt.put("tcpKeepAliveInterval", if (gamingMode) 5 else 15)
        if (gamingMode) sockopt.put("tcpFastOpen", true)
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
                    put("xudpConcurrency", if (gamingMode) minOf(safeConc, 4) else safeConc)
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
        isIPv6OnlyServer: Boolean = false,
        allProfiles: List<SavedProxyProfile> = emptyList(),
        extraBootstrapHosts: Map<String, List<String>> = emptyMap(),
        trafficAccessLogPath: String? = null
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
            cfg = cfg,
            gamingMode = cfg.gamingMode
        )

        val sniffOverrides = JSONArray().apply {
            put("http")
            put("tls")
            put("quic")
            if (cfg.enableFakeDns) put("fakedns")
        }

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
                    put("destOverride", deepCopyArr(sniffOverrides))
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
                    put("destOverride", deepCopyArr(sniffOverrides))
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
                    put("destOverride", deepCopyArr(sniffOverrides))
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
                        put("destOverride", deepCopyArr(sniffOverrides))
                        put("routeOnly", false)
                    })
                })
                allInboundTags.put("lan-http-in")
            }
        }

        val outbounds = JSONArray()
        val extraServiceRules = mutableListOf<JSONObject>()

        val profileList = allProfiles.ifEmpty {
            try { SharedStore.loadProfiles() } catch (_: Throwable) { emptyList() }
        }
        fun findProfile(id: String): SavedProxyProfile? {
            val clean = id.trim()
            if (clean.isEmpty()) return null
            return profileList.firstOrNull { it.id.equals(clean, ignoreCase = true) }
        }
        fun buildSecondaryOutbound(prof: SavedProxyProfile, tag: String): JSONObject? {
            val ob = resolveProxyOutbound(prof.config).getOrNull() ?: return null
            ob.put("tag", tag)
            if (prof.config.protocolType.usesXrayCore) {
                tuneAndApplyMagicDpi(
                    proxyOutbound = ob,
                    rawShareLink = prof.config.rawUri,
                    fallbackHost = prof.config.host,
                    nodeSpoofSni = prof.config.nodeSpoofSni,
                    cfg = cfg,
                    gamingMode = cfg.gamingMode
                )
            }
            return ob
        }

        // v5.7 Proxy Chain (2-hop Entry -> Exit)
        var chainEntryOb: JSONObject? = null
        if (cfg.chainEnabled && cfg.chainEntryProfileId.isNotBlank()) {
            val entryProf = findProfile(cfg.chainEntryProfileId)
            if (entryProf != null && (entryProf.config.rawUri != cfg.rawUri || entryProf.config.host != cfg.host)) {
                val built = buildSecondaryOutbound(entryProf, "chain-entry")
                if (built != null) {
                    proxyOutbound.put("proxySettings", JSONObject().put("tag", "chain-entry"))
                    chainEntryOb = built
                }
            }
        }

        outbounds.put(proxyOutbound)
        if (chainEntryOb != null) outbounds.put(chainEntryOb)

        // v5.7 Multi-Node Service Routing (AI / Media / Social)
        if (cfg.serviceRoutingEnabled) {
            val bindings = listOf(
                Triple(cfg.serviceAiProfileId, "svc-ai", aiServiceDomains),
                Triple(cfg.serviceMediaProfileId, "svc-media", mediaServiceDomains),
                Triple(cfg.serviceSocialProfileId, "svc-social", socialServiceDomains)
            )
            for ((pid, tag, doms) in bindings) {
                val prof = findProfile(pid) ?: continue
                val built = buildSecondaryOutbound(prof, tag) ?: continue
                outbounds.put(built)
                extraServiceRules.add(JSONObject().apply {
                    put("type", "field")
                    put("domain", toJsonArray(doms))
                    put("outboundTag", tag)
                })
            }
        }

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

        // 0. Whitelist (allowDomains) ALWAYS direct, even if matched by adblock/blocklist
        val (allowedDoms, allowedIps) = parseSmartRoutingTargets(splitDomainInput(cfg.allowDomains))
        if (allowedDoms.isNotEmpty()) {
            rules.put(JSONObject().apply {
                put("type", "field")
                put("domain", toJsonArray(allowedDoms))
                put("outboundTag", "direct")
            })
        }
        if (allowedIps.isNotEmpty()) {
            rules.put(JSONObject().apply {
                put("type", "field")
                put("ip", toJsonArray(allowedIps))
                put("outboundTag", "direct")
            })
        }

        val (blockedDoms, blockedIps) = parseSmartRoutingTargets(splitDomainInput(cfg.blockedDomains))
        val combinedBlocked = blockedDoms.toMutableList()
        if (cfg.adBlockLevel != AdBlockLevel.OFF) {
            for (adRule in adDomainBlocklist) {
                if (!combinedBlocked.contains(adRule)) combinedBlocked.add(adRule)
            }
            if (cfg.adBlockLevel == AdBlockLevel.AGGRESSIVE) {
                for (adRule in aggressiveAdBlocklist) {
                    if (!combinedBlocked.contains(adRule)) combinedBlocked.add(adRule)
                }
            }
        }
        try {
            for (customRule in NetworkDiagnostics.parseHostsBlocklist(SharedStore.loadCustomBlocklist())) {
                if (!combinedBlocked.contains(customRule)) combinedBlocked.add(customRule)
            }
        } catch (_: Throwable) {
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

        for (svcRule in extraServiceRules) {
            rules.put(svcRule)
        }

        val remoteDnsBase = buildRemoteDohServers(cfg.dnsServer, cfg.dnsPrivacyMode)
        val remoteDns = if (cfg.enableFakeDns) listOf("fakedns") + remoteDnsBase else remoteDnsBase
        val dns = JSONObject().apply {
            put("servers", toJsonArray(remoteDns))
            put("queryStrategy", domainStrategy)
            put("enableParallelQuery", true)
            val hostsObj = JSONObject()
            val cleanBootHost = bootstrapHost?.trim()?.trim('[', ']') ?: ""
            if (cleanBootHost.isNotEmpty() && bootstrapIPs.isNotEmpty() && !NetworkDiagnostics.isRawIPAddress(cleanBootHost)) {
                hostsObj.put(cleanBootHost, toJsonArray(bootstrapIPs))
            }
            for ((h, ips) in extraBootstrapHosts) {
                val cleanH = h.trim().trim('[', ']', ' ')
                if (cleanH.isNotEmpty() && ips.isNotEmpty() && !NetworkDiagnostics.isRawIPAddress(cleanH) && !hostsObj.has(cleanH)) {
                    hostsObj.put(cleanH, toJsonArray(ips))
                }
            }
            if (hostsObj.length() > 0) {
                put("hosts", hostsObj)
            }
        }

        val policyLevel = if (cfg.gamingMode) JSONObject().apply {
            put("handshake", 2)
            put("connIdle", 300)
            put("uplinkOnly", 0)
            put("downlinkOnly", 0)
            put("bufferSize", 4)
        } else JSONObject().apply {
            put("handshake", 4)
            put("connIdle", 180)
            put("uplinkOnly", 1)
            put("downlinkOnly", 2)
            put("bufferSize", 4)
        }

        val logObj = if (!trafficAccessLogPath.isNullOrBlank()) {
            JSONObject().apply {
                put("loglevel", "warning")
                put("access", trafficAccessLogPath)
            }
        } else {
            JSONObject().put("loglevel", "none")
        }

        val fullConfig = JSONObject().apply {
            put("log", logObj)
            put("policy", JSONObject().put("levels", JSONObject().put("0", policyLevel)))
            put("dns", dns)
            put("inbounds", inboundsArr)
            put("outbounds", outbounds)
            put("routing", JSONObject().apply {
                put("domainStrategy", "AsIs")
                put("rules", rules)
            })
            if (cfg.enableFakeDns) {
                put("fakedns", JSONObject().apply {
                    put("ipPool", "198.19.0.0/16")
                    put("poolSize", 65535)
                })
            }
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
                cfg = globalCfg,
                gamingMode = globalCfg.gamingMode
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

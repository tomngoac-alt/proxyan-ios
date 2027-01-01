package com.proxyan.client

import android.content.Context
import android.content.SharedPreferences
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import android.os.Build
import android.util.Base64
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.net.Inet4Address
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.UUID

enum class ProxyProtocol(val raw: String) {
    VLESS("vless"),
    VMESS("vmess"),
    TROJAN("trojan"),
    SHADOWSOCKS("ss"),
    HYSTERIA2("hy2"),
    WIREGUARD("wg"),
    SOCKS5("socks5"),
    HTTP("http");

    val badge: String
        get() = when (this) {
            VLESS -> "VLESS"
            VMESS -> "VMESS"
            TROJAN -> "TROJAN"
            SHADOWSOCKS -> "SS"
            HYSTERIA2 -> "HY2"
            WIREGUARD -> "WG"
            SOCKS5 -> "S5"
            HTTP -> "HTTP"
        }

    val displayName: String
        get() = when (this) {
            VLESS -> "VLESS (Xray)"
            VMESS -> "VMess (Xray)"
            TROJAN -> "Trojan (Xray)"
            SHADOWSOCKS -> "Shadowsocks"
            HYSTERIA2 -> "Hysteria2 (Xray)"
            WIREGUARD -> "WireGuard (Xray)"
            SOCKS5 -> "SOCKS5 (Proxyan Android)"
            HTTP -> "HTTP (Siêu nhẹ)"
        }

    val usesXrayCore: Boolean
        get() = this == VLESS || this == VMESS || this == TROJAN || this == SHADOWSOCKS || this == HYSTERIA2 || this == WIREGUARD

    companion object {
        fun fromRaw(v: String?): ProxyProtocol {
            val s = (v ?: "").lowercase(Locale.US)
            return values().firstOrNull { it.raw == s } ?: SOCKS5
        }
    }
}

enum class RoutingMode(val raw: String) {
    GLOBAL("global"),
    BYPASS_VN("bypass_vn");

    val shortLabel: String
        get() = if (this == BYPASS_VN) "🇻🇳 Bỏ qua VN" else "🌏 Toàn cục"

    val detailLabel: String
        get() = if (this == BYPASS_VN)
            "Thông minh — Web .vn, Ngân hàng VN, Zalo, VNeID, MoMo đi trực tiếp"
        else
            "Toàn cục — Mọi lưu lượng quốc tế & trong nước đi qua VPN"

    companion object {
        fun fromRaw(v: String?): RoutingMode = if ((v ?: "").lowercase(Locale.US) == "bypass_vn") BYPASS_VN else GLOBAL
    }
}

enum class SpoofSniMode(val raw: String) {
    TLS_RECORD_SPLIT("tls_split"),
    TLS_ONLY("tls_only"),
    TLS_AND_HTTP_HOST("tls_ws_host");

    val displayName: String
        get() = when (this) {
            TLS_RECORD_SPLIT -> "TLS SNI + Tách Record (Chuẩn chống DPI)"
            TLS_ONLY -> "Chỉ ghi đè TLS SNI"
            TLS_AND_HTTP_HOST -> "TLS SNI + HTTP/WS Host (4G Bug Host)"
        }

    companion object {
        fun fromRaw(v: String?): SpoofSniMode {
            val s = (v ?: "").lowercase(Locale.US)
            return values().firstOrNull { it.raw == s } ?: TLS_RECORD_SPLIT
        }
    }
}

data class ProxyConfigModel(
    var protocolType: ProxyProtocol = ProxyProtocol.SOCKS5,
    var rawUri: String = "",
    var host: String = "192.168.43.1",
    var port: Int = 1080,
    var username: String = "",
    var password: String = "",
    var dnsServer: String = "1.1.1.1, 8.8.8.8",
    var enableUdp: Boolean = true,
    var bypassLan: Boolean = true,
    var onDemandKeepAlive: Boolean = false,
    var bypassDomains: String = "captive.apple.com, *.local",
    var mtu: Int = 1500,
    var blockAds: Boolean = true,
    var routingMode: RoutingMode = RoutingMode.GLOBAL,
    var autoSpoofSni: Boolean = false,
    var enableSpoofSni: Boolean = false,
    var spoofSni: String = "",
    var spoofMode: SpoofSniMode = SpoofSniMode.TLS_RECORD_SPLIT,
    var verifyPeerCertByName: String = "",
    var enableTlsFragment: Boolean = false,
    var fragmentPackets: String = "tlshello",
    var fragmentLength: String = "50-100",
    var fragmentInterval: String = "10-20",
    var fragmentMaxSplit: String = "",
    var blockedDomains: String = "",
    var autoRefreshSubsOnLaunch: Boolean = true
) {
    fun toJson(): JSONObject = JSONObject().apply {
        put("protocolType", protocolType.raw)
        put("rawUri", rawUri)
        put("host", host)
        put("port", port)
        put("username", username)
        put("password", password)
        put("dnsServer", dnsServer)
        put("enableUdp", enableUdp)
        put("bypassLan", bypassLan)
        put("onDemandKeepAlive", onDemandKeepAlive)
        put("bypassDomains", bypassDomains)
        put("mtu", mtu)
        put("blockAds", blockAds)
        put("routingMode", routingMode.raw)
        put("autoSpoofSni", autoSpoofSni)
        put("enableSpoofSni", enableSpoofSni)
        put("spoofSni", spoofSni)
        put("spoofMode", spoofMode.raw)
        put("verifyPeerCertByName", verifyPeerCertByName)
        put("enableTlsFragment", enableTlsFragment)
        put("fragmentPackets", fragmentPackets)
        put("fragmentLength", fragmentLength)
        put("fragmentInterval", fragmentInterval)
        put("fragmentMaxSplit", fragmentMaxSplit)
        put("blockedDomains", blockedDomains)
        put("autoRefreshSubsOnLaunch", autoRefreshSubsOnLaunch)
    }

    fun copyConfig(): ProxyConfigModel = fromJson(toJson())

    fun hasRoutingDiff(other: ProxyConfigModel): Boolean {
        return routingMode != other.routingMode ||
            enableUdp != other.enableUdp ||
            bypassLan != other.bypassLan ||
            blockAds != other.blockAds ||
            autoSpoofSni != other.autoSpoofSni ||
            enableSpoofSni != other.enableSpoofSni ||
            spoofSni.trim() != other.spoofSni.trim() ||
            spoofMode != other.spoofMode ||
            verifyPeerCertByName.trim() != other.verifyPeerCertByName.trim() ||
            enableTlsFragment != other.enableTlsFragment ||
            fragmentPackets != other.fragmentPackets ||
            fragmentLength.trim() != other.fragmentLength.trim() ||
            fragmentInterval.trim() != other.fragmentInterval.trim() ||
            fragmentMaxSplit.trim() != other.fragmentMaxSplit.trim() ||
            blockedDomains.trim() != other.blockedDomains.trim() ||
            dnsServer.trim() != other.dnsServer.trim() ||
            mtu != other.mtu ||
            bypassDomains.trim() != other.bypassDomains.trim()
    }

    fun toShareLink(name: String? = null): String {
        if (protocolType.usesXrayCore && rawUri.isNotBlank()) return rawUri
        val scheme = if (protocolType == ProxyProtocol.HTTP) "http" else "socks5"
        val auth = if (username.isNotEmpty()) {
            val u = Uri.encode(username)
            val p = Uri.encode(password)
            if (password.isEmpty()) "$u@" else "$u:$p@"
        } else ""
        val frag = if (!name.isNullOrEmpty()) "#" + Uri.encode(name) else ""
        return "$scheme://$auth$host:$port$frag"
    }

    companion object {
        fun fromJson(o: JSONObject?): ProxyConfigModel {
            if (o == null) return ProxyConfigModel()
            val legacySpoof = o.optString("spoofSni", "")
            return ProxyConfigModel(
                protocolType = ProxyProtocol.fromRaw(o.optString("protocolType", o.optString("protocol", "socks5"))),
                rawUri = o.optString("rawUri", ""),
                host = o.optString("host", "192.168.43.1"),
                port = o.optInt("port", 1080),
                username = o.optString("username", ""),
                password = o.optString("password", ""),
                dnsServer = o.optString("dnsServer", "1.1.1.1, 8.8.8.8"),
                enableUdp = o.optBoolean("enableUdp", true),
                bypassLan = o.optBoolean("bypassLan", true),
                onDemandKeepAlive = o.optBoolean("onDemandKeepAlive", false),
                bypassDomains = o.optString("bypassDomains", "captive.apple.com, *.local"),
                mtu = o.optInt("mtu", 1500),
                blockAds = o.optBoolean("blockAds", true),
                routingMode = RoutingMode.fromRaw(o.optString("routingMode", "global")),
                autoSpoofSni = o.optBoolean("autoSpoofSni", false),
                enableSpoofSni = o.optBoolean("enableSpoofSni", legacySpoof.isNotEmpty()),
                spoofSni = legacySpoof,
                spoofMode = SpoofSniMode.fromRaw(o.optString("spoofMode", "tls_split")),
                verifyPeerCertByName = o.optString("verifyPeerCertByName", ""),
                enableTlsFragment = o.optBoolean("enableTlsFragment", false),
                fragmentPackets = o.optString("fragmentPackets", "tlshello"),
                fragmentLength = o.optString("fragmentLength", "50-100"),
                fragmentInterval = o.optString("fragmentInterval", "10-20"),
                fragmentMaxSplit = o.optString("fragmentMaxSplit", ""),
                blockedDomains = o.optString("blockedDomains", ""),
                autoRefreshSubsOnLaunch = o.optBoolean("autoRefreshSubsOnLaunch", true)
            )
        }
    }
}

object CountryFlagDetector {
    private val tokenFlags: List<Pair<String, String>> = listOf(
        "vn" to "🇻🇳", "sg" to "🇸🇬", "jp" to "🇯🇵", "hk" to "🇭🇰",
        "tw" to "🇹🇼", "kr" to "🇰🇷", "us" to "🇺🇸", "usa" to "🇺🇸",
        "de" to "🇩🇪", "uk" to "🇬🇧", "gb" to "🇬🇧", "fr" to "🇫🇷",
        "nl" to "🇳🇱", "au" to "🇦🇺", "in" to "🇮🇳", "ca" to "🇨🇦",
        "th" to "🇹🇭", "id" to "🇮🇩", "my" to "🇲🇾", "ph" to "🇵🇭",
        "ru" to "🇷🇺", "tr" to "🇹🇷", "br" to "🇧🇷"
    )

    private val keywordFlags: List<Pair<String, String>> = listOf(
        "vietnam" to "🇻🇳", "việt" to "🇻🇳", "viettel" to "🇻🇳", "vnpt" to "🇻🇳", "fpt" to "🇻🇳",
        "hanoi" to "🇻🇳", "hà nội" to "🇻🇳", "saigon" to "🇻🇳", "hcm" to "🇻🇳",
        "singapore" to "🇸🇬",
        "japan" to "🇯🇵", "nhật" to "🇯🇵", "tokyo" to "🇯🇵", "osaka" to "🇯🇵",
        "hongkong" to "🇭🇰", "hong kong" to "🇭🇰", "hồng kông" to "🇭🇰",
        "taiwan" to "🇹🇼", "đài loan" to "🇹🇼", "taipei" to "🇹🇼",
        "korea" to "🇰🇷", "hàn" to "🇰🇷", "seoul" to "🇰🇷",
        "america" to "🇺🇸", "los angeles" to "🇺🇸", "seattle" to "🇺🇸",
        "dallas" to "🇺🇸", "new york" to "🇺🇸", "sanjose" to "🇺🇸", "san jose" to "🇺🇸", "silicon" to "🇺🇸",
        "germany" to "🇩🇪", "đức" to "🇩🇪", "frankfurt" to "🇩🇪",
        "london" to "🇬🇧", "anh" to "🇬🇧",
        "france" to "🇫🇷", "pháp" to "🇫🇷", "paris" to "🇫🇷",
        "netherlands" to "🇳🇱", "amsterdam" to "🇳🇱",
        "australia" to "🇦🇺", "sydney" to "🇦🇺",
        "india" to "🇮🇳", "mumbai" to "🇮🇳",
        "canada" to "🇨🇦", "toronto" to "🇨🇦",
        "thailand" to "🇹🇭", "bangkok" to "🇹🇭",
        "indonesia" to "🇮🇩", "jakarta" to "🇮🇩",
        "malaysia" to "🇲🇾", "kuala" to "🇲🇾",
        "philippines" to "🇵🇭", "manila" to "🇵🇭",
        "russia" to "🇷🇺", "moscow" to "🇷🇺",
        "turkey" to "🇹🇷", "istanbul" to "🇹🇷",
        "brazil" to "🇧🇷"
    )

    fun hasExistingFlag(name: String): Boolean {
        for (cp in name.codePoints().toArray()) {
            if ((cp in 0x1F1E6..0x1F1FF) || cp == 0x1F4F1 || cp == 0x1F310) return true
        }
        return false
    }

    fun decorate(name: String, host: String, proto: ProxyProtocol): String {
        if (hasExistingFlag(name)) return name
        val lowerName = name.lowercase(Locale.US)
        val lowerHost = host.lowercase(Locale.US)
        if (!proto.usesXrayCore && (lowerName.contains("proxyan") || lowerName.contains("android") ||
                lowerHost.startsWith("192.168.") || lowerHost.startsWith("10.") || lowerHost.startsWith("172."))) {
            return "📱 $name"
        }
        for ((kw, flag) in keywordFlags) {
            if (lowerName.contains(kw) || lowerHost.contains(kw)) return "$flag $name"
        }
        val tokens = (lowerName + " " + lowerHost)
            .split(Regex("[^a-z0-9]+"))
            .filter { it.isNotEmpty() }
            .toSet()
        for ((code, flag) in tokenFlags) {
            if (tokens.contains(code)) return "$flag $name"
        }
        return "🌐 $name"
    }
}

data class SavedProxyProfile(
    var id: String = UUID.randomUUID().toString(),
    var name: String = "Máy chủ",
    var config: ProxyConfigModel = ProxyConfigModel(),
    var subscriptionId: String? = null,
    var groupName: String? = null,
    var isPinned: Boolean = false
) {
    val displayFlagAndName: String
        get() = CountryFlagDetector.decorate(name, config.host, config.protocolType)

    fun toJson(): JSONObject = JSONObject().apply {
        put("id", id)
        put("name", name)
        put("config", config.toJson())
        if (subscriptionId != null) put("subscriptionId", subscriptionId) else put("subscriptionId", JSONObject.NULL)
        if (groupName != null) put("groupName", groupName) else put("groupName", JSONObject.NULL)
        put("isPinned", isPinned)
    }

    companion object {
        fun fromJson(o: JSONObject): SavedProxyProfile = SavedProxyProfile(
            id = o.optString("id", "").ifEmpty { UUID.randomUUID().toString() },
            name = o.optString("name", "Máy chủ"),
            config = ProxyConfigModel.fromJson(o.optJSONObject("config")),
            subscriptionId = if (o.isNull("subscriptionId")) null else o.optString("subscriptionId", "").ifEmpty { null },
            groupName = if (o.isNull("groupName")) null else o.optString("groupName", "").ifEmpty { null },
            isPinned = o.optBoolean("isPinned", false)
        )
    }
}

data class SubscriptionQuota(
    val upload: Long? = null,
    val download: Long? = null,
    val total: Long? = null,
    val expireEpoch: Double? = null
) {
    fun toJson(): JSONObject = JSONObject().apply {
        put("upload", upload ?: JSONObject.NULL)
        put("download", download ?: JSONObject.NULL)
        put("total", total ?: JSONObject.NULL)
        put("expireEpoch", expireEpoch ?: JSONObject.NULL)
    }

    companion object {
        fun fromJson(o: JSONObject?): SubscriptionQuota? {
            if (o == null) return null
            return SubscriptionQuota(
                upload = if (o.isNull("upload")) null else o.optLong("upload"),
                download = if (o.isNull("download")) null else o.optLong("download"),
                total = if (o.isNull("total")) null else o.optLong("total"),
                expireEpoch = if (o.isNull("expireEpoch")) null else o.optDouble("expireEpoch")
            )
        }
    }
}

data class SubscriptionGroup(
    var id: String = UUID.randomUUID().toString(),
    var name: String = "Gói Sub",
    var url: String = "",
    var updatedAtEpoch: Double = System.currentTimeMillis() / 1000.0,
    var quota: SubscriptionQuota? = null,
    var nodeCount: Int = 0
) {
    fun toJson(): JSONObject = JSONObject().apply {
        put("id", id)
        put("name", name)
        put("url", url)
        put("updatedAtEpoch", updatedAtEpoch)
        if (quota != null) put("quota", quota!!.toJson()) else put("quota", JSONObject.NULL)
        put("nodeCount", nodeCount)
    }

    companion object {
        fun fromJson(o: JSONObject): SubscriptionGroup = SubscriptionGroup(
            id = o.optString("id", "").ifEmpty { UUID.randomUUID().toString() },
            name = o.optString("name", "Gói Sub"),
            url = o.optString("url", ""),
            updatedAtEpoch = o.optDouble("updatedAtEpoch", System.currentTimeMillis() / 1000.0),
            quota = SubscriptionQuota.fromJson(o.optJSONObject("quota")),
            nodeCount = o.optInt("nodeCount", 0)
        )
    }
}

data class ProxyanBackupPayload(
    val version: String = "5.3",
    val exportedAtEpoch: Double = System.currentTimeMillis() / 1000.0,
    val config: ProxyConfigModel,
    val profiles: List<SavedProxyProfile>,
    val subscriptionGroups: List<SubscriptionGroup>
) {
    fun toJson(): JSONObject = JSONObject().apply {
        put("version", version)
        put("exportedAtEpoch", exportedAtEpoch)
        put("config", config.toJson())
        put("profiles", JSONArray().apply { profiles.forEach { put(it.toJson()) } })
        put("subscriptionGroups", JSONArray().apply { subscriptionGroups.forEach { put(it.toJson()) } })
    }

    companion object {
        fun fromJson(o: JSONObject): ProxyanBackupPayload {
            val cfg = if (o.has("config") && !o.isNull("config")) ProxyConfigModel.fromJson(o.optJSONObject("config")) else ProxyConfigModel()
            val profs = mutableListOf<SavedProxyProfile>()
            val pArr = o.optJSONArray("profiles")
            if (pArr != null) {
                for (i in 0 until pArr.length()) {
                    val item = pArr.optJSONObject(i) ?: continue
                    profs.add(SavedProxyProfile.fromJson(item))
                }
            }
            val groups = mutableListOf<SubscriptionGroup>()
            val gArr = o.optJSONArray("subscriptionGroups")
            if (gArr != null) {
                for (i in 0 until gArr.length()) {
                    val item = gArr.optJSONObject(i) ?: continue
                    groups.add(SubscriptionGroup.fromJson(item))
                }
            }
            return ProxyanBackupPayload(
                version = o.optString("version", "5.3"),
                exportedAtEpoch = o.optDouble("exportedAtEpoch", System.currentTimeMillis() / 1000.0),
                config = cfg,
                profiles = profs,
                subscriptionGroups = groups
            )
        }
    }
}

data class WifiSubnetInfo(
    val deviceIp: String,
    val netmask: String,
    val networkAddress: String,
    val suggestedGatewayIp: String
)

object NetworkDiagnostics {
    fun detectWifiSubnet(context: Context): WifiSubnetInfo? {
        return try {
            val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager ?: return null
            for (network in cm.allNetworks) {
                val caps = cm.getNetworkCapabilities(network) ?: continue
                if (!caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)) continue
                val lp = cm.getLinkProperties(network) ?: continue
                val la = lp.linkAddresses.firstOrNull { it.address is Inet4Address } ?: continue
                val ip = la.address.hostAddress ?: continue
                val prefix = la.prefixLength
                val ipInt = ipv4ToLong(ip) ?: continue
                val maskInt = if (prefix == 0) 0L else (0xFFFFFFFFL shl (32 - prefix)) and 0xFFFFFFFFL
                val netInt = ipInt and maskInt
                val gwInt = netInt or 1L
                return WifiSubnetInfo(
                    deviceIp = ip,
                    netmask = longToIpv4(maskInt),
                    networkAddress = longToIpv4(netInt),
                    suggestedGatewayIp = longToIpv4(gwInt)
                )
            }
            null
        } catch (_: Throwable) {
            null
        }
    }

    private fun ipv4ToLong(ip: String): Long? {
        val parts = ip.split(".")
        if (parts.size != 4) return null
        var value = 0L
        for (p in parts) {
            val n = p.toIntOrNull() ?: return null
            if (n !in 0..255) return null
            value = (value shl 8) or n.toLong()
        }
        return value
    }

    private fun longToIpv4(v: Long): String {
        return "${(v shr 24) and 0xFF}.${(v shr 16) and 0xFF}.${(v shr 8) and 0xFF}.${v and 0xFF}"
    }

    fun isRawIPAddress(host: String): Boolean {
        val clean = host.trim().trim('[', ']', ' ')
        if (clean.isEmpty()) return false
        if (clean.contains(":")) return clean.matches(Regex("^[0-9a-fA-F:]+$")) && clean.count { it == ':' } >= 2
        val parts = clean.split(".")
        if (parts.size != 4) return false
        return parts.all { p -> p.isNotEmpty() && p.toIntOrNull()?.let { it in 0..255 } == true }
    }

    fun decodeBase64Flexible(input: String): ByteArray? {
        return try {
            var s = input.trim().replace("\r", "").replace("\n", "").replace(" ", "").replace("\t", "")
                .replace('-', '+').replace('_', '/')
            val rem = s.length % 4
            if (rem > 0) s += "=".repeat(4 - rem)
            Base64.decode(s, Base64.DEFAULT)
        } catch (_: Throwable) {
            null
        }
    }

    fun isLikelySubscriptionURL(raw: String): Boolean {
        val trimmed = raw.trim()
        val lower = trimmed.lowercase(Locale.US)
        if (!lower.startsWith("http://") && !lower.startsWith("https://")) return false
        if (trimmed.contains("\n")) return false
        val uri = try { Uri.parse(trimmed) } catch (_: Throwable) { return false }
        val host = uri.host ?: return false
        if (host.isEmpty()) return false
        if (!uri.userInfo.isNullOrEmpty()) return false
        val p = uri.port
        if (p != -1 && p != 80 && p != 443) return false
        val path = (uri.path ?: "").trim('/')
        if (path.isEmpty() && uri.query.isNullOrEmpty()) return false
        if (trimmed.contains("#") && path.isEmpty()) return false
        if (lower.contains("sub") || lower.contains("token") || lower.contains("subscribe") ||
            lower.contains("client") || lower.contains("clash") || lower.contains(".yaml") || lower.contains(".yml")) return true
        return lower.startsWith("https://") && path.isNotEmpty()
    }

    fun parseAnyProxyUri(raw: String): Pair<String?, ProxyConfigModel>? {
        val trimmed = raw.trim()
        if (trimmed.isEmpty()) return null
        val lower = trimmed.lowercase(Locale.US)

        if (lower.startsWith("vmess://")) {
            val b64 = trimmed.substring("vmess://".length).trim()
            val decoded = decodeBase64Flexible(b64)?.toString(Charsets.UTF_8)
            if (decoded != null) {
                try {
                    val json = JSONObject(decoded)
                    val host = json.optString("add", "").trim('[', ']')
                    val port = when {
                        json.has("port") -> json.opt("port").toString().trim().toIntOrNull() ?: 443
                        else -> 443
                    }
                    val ps = json.optString("ps", "").trim().ifEmpty { null }
                    if (host.isNotEmpty() && port in 1..65535) {
                        val cfg = ProxyConfigModel(protocolType = ProxyProtocol.VMESS, rawUri = trimmed, host = host, port = port)
                        return (ps ?: "VMess $host:$port") to cfg
                    }
                } catch (_: Throwable) {
                }
            }
            val uri = Uri.parse(trimmed)
            val host = uri.host
            if (!host.isNullOrEmpty()) {
                val port = if (uri.port > 0) uri.port else 443
                return Uri.decode(uri.fragment ?: "") to ProxyConfigModel(protocolType = ProxyProtocol.VMESS, rawUri = trimmed, host = host.trim('[', ']'), port = port)
            }
            return null
        }

        if (lower.startsWith("vless://") || lower.startsWith("trojan://") ||
            lower.startsWith("hysteria2://") || lower.startsWith("hy2://") ||
            lower.startsWith("wireguard://") || lower.startsWith("wg://")) {
            val uri = try { Uri.parse(trimmed) } catch (_: Throwable) { return null }
            val host = uri.host?.trim('[', ']') ?: return null
            if (host.isEmpty()) return null
            val proto = when {
                lower.startsWith("vless://") -> ProxyProtocol.VLESS
                lower.startsWith("trojan://") -> ProxyProtocol.TROJAN
                lower.startsWith("hysteria2://") || lower.startsWith("hy2://") -> ProxyProtocol.HYSTERIA2
                else -> ProxyProtocol.WIREGUARD
            }
            val defaultPort = if (proto == ProxyProtocol.WIREGUARD) 2408 else 443
            val port = if (uri.port > 0) uri.port else defaultPort
            if (port !in 1..65535) return null
            val label = Uri.decode(uri.fragment ?: "").ifEmpty { null }
            return label to ProxyConfigModel(protocolType = proto, rawUri = trimmed, host = host, port = port)
        }

        if (lower.startsWith("ss://")) {
            val body = trimmed.substring("ss://".length)
            val hashParts = body.split("#", limit = 2)
            val mainPart = hashParts[0]
            val label = if (hashParts.size > 1) Uri.decode(hashParts[1]).ifEmpty { null } else null
            if (mainPart.contains("@")) {
                val uri = try { Uri.parse("ss://$mainPart") } catch (_: Throwable) { return null }
                val host = uri.host?.trim('[', ']') ?: return null
                val port = if (uri.port > 0) uri.port else 8388
                if (host.isEmpty() || port !in 1..65535) return null
                return label to ProxyConfigModel(protocolType = ProxyProtocol.SHADOWSOCKS, rawUri = trimmed, host = host, port = port)
            } else {
                val decoded = decodeBase64Flexible(mainPart)?.toString(Charsets.UTF_8) ?: return null
                val uri = try { Uri.parse("ss://$decoded") } catch (_: Throwable) { return null }
                val host = uri.host?.trim('[', ']') ?: return null
                val port = if (uri.port > 0) uri.port else 8388
                if (host.isEmpty() || port !in 1..65535) return null
                return label to ProxyConfigModel(protocolType = ProxyProtocol.SHADOWSOCKS, rawUri = trimmed, host = host, port = port)
            }
        }

        val withScheme = if (trimmed.contains("://")) trimmed else "socks5://$trimmed"
        val uri = try { Uri.parse(withScheme) } catch (_: Throwable) { return null }
        val host = uri.host?.trim('[', ']') ?: return null
        if (host.isEmpty()) return null
        val scheme = (uri.scheme ?: "socks5").lowercase(Locale.US)
        val proto = if (scheme == "socks" || scheme == "socks5" || scheme == "socks5h") ProxyProtocol.SOCKS5 else ProxyProtocol.HTTP
        val port = if (uri.port > 0) uri.port else if (proto == ProxyProtocol.HTTP) 8080 else 1080
        if (port !in 1..65535) return null
        var user = ""
        var pass = ""
        if (!uri.userInfo.isNullOrEmpty()) {
            val parts = uri.userInfo!!.split(":", limit = 2)
            user = Uri.decode(parts[0])
            pass = if (parts.size > 1) Uri.decode(parts[1]) else ""
        }
        val cfg = ProxyConfigModel(
            protocolType = proto,
            rawUri = "",
            host = host,
            port = port,
            username = user,
            password = pass,
            enableUdp = proto == ProxyProtocol.SOCKS5
        )
        val label = Uri.decode(uri.fragment ?: "").ifEmpty { null }
        return label to cfg
    }
}

object SharedStore {
    private const val PREFS_NAME = "proxyan_android_prefs"
    private const val KEY_CONFIG = "proxyan_config_v5"
    private const val KEY_PROFILES = "proxyan_profiles_v5"
    private const val KEY_GROUPS = "proxyan_subgroups_v5"
    private const val KEY_LIFETIME_UP = "proxyan_lifetime_up"
    private const val KEY_LIFETIME_DOWN = "proxyan_lifetime_down"
    private const val LOG_FILE = "proxyan.log"

    private lateinit var prefs: SharedPreferences
    private lateinit var appContext: Context
    private val ioLock = Any()
    private val logLock = Any()
    private val dateFmt = SimpleDateFormat("dd/MM HH:mm:ss", Locale.US)
    private val timeFmt = SimpleDateFormat("yyyyMMdd-HHmm", Locale.US)

    fun init(context: Context) {
        if (!::prefs.isInitialized) {
            appContext = context.applicationContext
            prefs = appContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        }
    }

    fun loadConfig(): ProxyConfigModel = synchronized(ioLock) {
        val raw = prefs.getString(KEY_CONFIG, null) ?: return ProxyConfigModel()
        try {
            ProxyConfigModel.fromJson(JSONObject(raw))
        } catch (_: Throwable) {
            ProxyConfigModel()
        }
    }

    fun saveConfig(cfg: ProxyConfigModel) {
        synchronized(ioLock) {
            prefs.edit().putString(KEY_CONFIG, cfg.toJson().toString()).apply()
        }
    }

    fun loadProfiles(): MutableList<SavedProxyProfile> = synchronized(ioLock) {
        val raw = prefs.getString(KEY_PROFILES, null)
        if (raw != null) {
            try {
                val arr = JSONArray(raw)
                val list = mutableListOf<SavedProxyProfile>()
                for (i in 0 until arr.length()) {
                    val o = arr.optJSONObject(i) ?: continue
                    list.add(SavedProxyProfile.fromJson(o))
                }
                if (list.isNotEmpty()) return list
            } catch (_: Throwable) {
            }
        }
        val gw = (if (::appContext.isInitialized) NetworkDiagnostics.detectWifiSubnet(appContext)?.suggestedGatewayIp else null) ?: "192.168.43.1"
        val defaults = mutableListOf(
            SavedProxyProfile(
                name = "Proxyan SOCKS5 (Android)",
                config = ProxyConfigModel(protocolType = ProxyProtocol.SOCKS5, host = gw, port = 1080)
            ),
            SavedProxyProfile(
                name = "Proxyan HTTP (Siêu nhẹ)",
                config = ProxyConfigModel(protocolType = ProxyProtocol.HTTP, host = gw, port = 8080, enableUdp = false)
            )
        )
        saveProfilesLocked(defaults)
        defaults
    }

    private fun saveProfilesLocked(profiles: List<SavedProxyProfile>) {
        val arr = JSONArray()
        profiles.forEach { arr.put(it.toJson()) }
        prefs.edit().putString(KEY_PROFILES, arr.toString()).apply()
    }

    fun saveProfiles(profiles: List<SavedProxyProfile>) {
        synchronized(ioLock) { saveProfilesLocked(profiles) }
    }

    fun loadSubscriptionGroups(): MutableList<SubscriptionGroup> = synchronized(ioLock) {
        val raw = prefs.getString(KEY_GROUPS, null) ?: return mutableListOf()
        try {
            val arr = JSONArray(raw)
            val list = mutableListOf<SubscriptionGroup>()
            for (i in 0 until arr.length()) {
                val o = arr.optJSONObject(i) ?: continue
                list.add(SubscriptionGroup.fromJson(o))
            }
            list
        } catch (_: Throwable) {
            mutableListOf()
        }
    }

    fun saveSubscriptionGroups(groups: List<SubscriptionGroup>) {
        synchronized(ioLock) {
            val arr = JSONArray()
            groups.forEach { arr.put(it.toJson()) }
            prefs.edit().putString(KEY_GROUPS, arr.toString()).apply()
        }
    }

    fun exportBackupJson(config: ProxyConfigModel, profiles: List<SavedProxyProfile>, groups: List<SubscriptionGroup>): String {
        val payload = ProxyanBackupPayload(config = config, profiles = profiles, subscriptionGroups = groups)
        return payload.toJson().toString(2)
    }

    fun importBackupJson(raw: String): ProxyanBackupPayload {
        val obj = JSONObject(raw.trim())
        val payload = ProxyanBackupPayload.fromJson(obj)
        if (payload.profiles.isEmpty() && payload.subscriptionGroups.isEmpty()) {
            throw IllegalStateException("File sao lưu không chứa máy chủ hoặc gói Sub nào")
        }
        saveConfig(payload.config)
        if (payload.profiles.isNotEmpty()) saveProfiles(payload.profiles)
        saveSubscriptionGroups(payload.subscriptionGroups)
        return payload
    }

    fun makeBackupFileName(): String = "Proxyan-Backup-${timeFmt.format(Date())}.json"

    var lifetimeUp: Long
        get() = synchronized(ioLock) { maxOf(0L, prefs.getLong(KEY_LIFETIME_UP, 0L)) }
        set(v) { synchronized(ioLock) { prefs.edit().putLong(KEY_LIFETIME_UP, maxOf(0L, v)).apply() } }

    var lifetimeDown: Long
        get() = synchronized(ioLock) { maxOf(0L, prefs.getLong(KEY_LIFETIME_DOWN, 0L)) }
        set(v) { synchronized(ioLock) { prefs.edit().putLong(KEY_LIFETIME_DOWN, maxOf(0L, v)).apply() } }

    fun addLifetimeTraffic(deltaUp: Long, deltaDown: Long) {
        if (deltaUp <= 0 && deltaDown <= 0) return
        synchronized(ioLock) {
            val up = maxOf(0L, prefs.getLong(KEY_LIFETIME_UP, 0L)) + maxOf(0L, deltaUp)
            val down = maxOf(0L, prefs.getLong(KEY_LIFETIME_DOWN, 0L)) + maxOf(0L, deltaDown)
            prefs.edit().putLong(KEY_LIFETIME_UP, up).putLong(KEY_LIFETIME_DOWN, down).apply()
        }
    }

    fun resetLifetimeTraffic() {
        synchronized(ioLock) {
            prefs.edit().putLong(KEY_LIFETIME_UP, 0L).putLong(KEY_LIFETIME_DOWN, 0L).apply()
        }
    }

    private fun logFile(): File? {
        if (!::appContext.isInitialized) return null
        return File(appContext.filesDir, LOG_FILE)
    }

    fun appendLog(message: String) {
        synchronized(logLock) {
            val f = logFile() ?: return
            try {
                if (f.exists() && f.length() > 64 * 1024) {
                    val tail = f.readText().takeLast(32 * 1024)
                    f.writeText(tail)
                }
                f.appendText("[${dateFmt.format(Date())}] $message\n")
            } catch (_: Throwable) {
            }
        }
    }

    fun readLogs(maxLines: Int = 80): String {
        synchronized(logLock) {
            val f = logFile() ?: return "Chưa có nhật ký kết nối."
            if (!f.exists()) return "Chưa có nhật ký kết nối."
            return try {
                val lines = f.readText().split("\n").filter { it.isNotBlank() }
                if (lines.isEmpty()) "Chưa có nhật ký kết nối." else lines.takeLast(maxLines).joinToString("\n")
            } catch (_: Throwable) {
                "Chưa có nhật ký kết nối."
            }
        }
    }

    fun clearLogs() {
        synchronized(logLock) {
            try { logFile()?.writeText("") } catch (_: Throwable) {}
        }
    }

    fun formatBytes(bytes: Long): String {
        if (bytes < 1024) return "$bytes B"
        val kb = bytes / 1024.0
        if (kb < 1024.0) return String.format(Locale.US, "%.1f KB", kb)
        val mb = kb / 1024.0
        if (mb < 1024.0) return String.format(Locale.US, "%.2f MB", mb)
        return String.format(Locale.US, "%.2f GB", mb / 1024.0)
    }

    fun formatDuration(seconds: Int): String {
        val s = maxOf(0, seconds)
        val h = s / 3600
        val m = (s % 3600) / 60
        val sec = s % 60
        return String.format(Locale.US, "%02d:%02d:%02d", h, m, sec)
    }

    fun appVersionName(context: Context): String {
        return try {
            val pm = context.packageManager
            val info = if (Build.VERSION.SDK_INT >= 33) {
                pm.getPackageInfo(context.packageName, PackageManager.PackageInfoFlags.of(0))
            } else {
                @Suppress("DEPRECATION")
                pm.getPackageInfo(context.packageName, 0)
            }
            info.versionName ?: "5.3"
        } catch (_: Throwable) {
            "5.3"
        }
    }
}

package com.proxyan.client

import android.net.Uri
import android.util.Base64
import org.json.JSONObject
import java.util.Locale

object ClashYamlParser {
    fun looksLikeClashYaml(text: String): Boolean {
        for (rawLine in text.split("\n", "\r")) {
            val trimmed = rawLine.trim()
            if (trimmed == "proxies:" || trimmed.startsWith("proxies: #") || trimmed.startsWith("proxies:#")) {
                return true
            }
        }
        return false
    }

    fun parseProxies(yamlText: String): List<SavedProxyProfile> {
        val lines = yamlText.replace("\r", "").replace("\uFEFF", "").split("\n")
        var inProxies = false
        val rawItems = mutableListOf<List<Pair<Int, String>>>()
        var currentBlock = mutableListOf<Pair<Int, String>>()
        var flowAccumulator = ""
        var flowBraceDepth = 0
        var listDashIndent: Int? = null

        fun flushCurrentBlock() {
            if (currentBlock.isNotEmpty()) {
                rawItems.add(currentBlock.toList())
                currentBlock.clear()
            }
        }

        for (cleanLine in lines) {
            val trimmed = cleanLine.trim()
            if (trimmed.isEmpty() || trimmed.startsWith("#")) continue
            val indent = cleanLine.takeWhile { it == ' ' || it == '\t' }.length

            if (!inProxies) {
                if (trimmed == "proxies:" || trimmed.startsWith("proxies: #") || trimmed.startsWith("proxies:#")) {
                    inProxies = true
                }
                continue
            }

            if (flowBraceDepth > 0) {
                flowAccumulator += " $trimmed"
                flowBraceDepth += braceDelta(trimmed)
                if (flowBraceDepth <= 0) {
                    flowBraceDepth = 0
                    rawItems.add(listOf(0 to flowAccumulator))
                    flowAccumulator = ""
                }
                continue
            }

            if (indent == 0 && !trimmed.startsWith("-")) {
                flushCurrentBlock()
                break
            }
            val dashIndent = listDashIndent
            if (dashIndent != null && indent < dashIndent && !trimmed.startsWith("-")) {
                flushCurrentBlock()
                break
            }

            if (trimmed == "-" || trimmed.startsWith("- ") || trimmed.startsWith("-{")) {
                if (listDashIndent == null || indent <= listDashIndent) {
                    listDashIndent = indent
                    flushCurrentBlock()
                    val afterDash = trimmed.substring(1).trim()
                    if (afterDash.startsWith("{")) {
                        val delta = braceDelta(afterDash)
                        if (delta <= 0) {
                            rawItems.add(listOf(0 to afterDash))
                        } else {
                            flowAccumulator = afterDash
                            flowBraceDepth = delta
                        }
                    } else if (afterDash.isNotEmpty()) {
                        currentBlock.add((indent + 2) to afterDash)
                    }
                    continue
                }
            }

            if (currentBlock.isNotEmpty()) {
                currentBlock.add(indent to trimmed)
            }
        }
        flushCurrentBlock()

        val profiles = mutableListOf<SavedProxyProfile>()
        val seenKeys = mutableSetOf<String>()
        for (itemLines in rawItems) {
            val dict: Map<String, Any?> = if (itemLines.size == 1 && itemLines[0].second.startsWith("{")) {
                parseFlowMap(itemLines[0].second)
            } else {
                parseBlockMap(itemLines)
            }
            val converted = convertProxyDict(dict) ?: continue
            val cfg = converted.first
            val name = converted.second
            val key = "${cfg.protocolType.raw}|${cfg.host}:${cfg.port}|${cfg.rawUri}"
            if (seenKeys.contains(key)) continue
            seenKeys.add(key)
            profiles.add(SavedProxyProfile(name = name, config = cfg))
        }
        return profiles
    }

    private fun braceDelta(s: String): Int {
        var depth = 0
        var inSingle = false
        var inDouble = false
        var prevEscape = false
        for (ch in s) {
            if (prevEscape) { prevEscape = false; continue }
            if (ch == '\\' && inDouble) { prevEscape = true; continue }
            if (ch == '\'' && !inDouble) { inSingle = !inSingle; continue }
            if (ch == '"' && !inSingle) { inDouble = !inDouble; continue }
            if (!inSingle && !inDouble) {
                if (ch == '{') depth += 1
                else if (ch == '}') depth -= 1
            }
        }
        return depth
    }

    private fun parseFlowMap(raw: String): Map<String, Any?> {
        var inner = raw.trim()
        if (inner.startsWith("{")) inner = inner.substring(1)
        if (inner.endsWith("}")) inner = inner.substring(0, inner.length - 1)
        val result = linkedMapOf<String, Any?>()
        for (part in splitTopLevel(inner, ',')) {
            val kv = splitFirstKeyValue(part) ?: continue
            result[kv.first] = parseScalarOrFlowValue(kv.second)
        }
        return result
    }

    private fun parseFlowArray(raw: String): List<String> {
        var inner = raw.trim()
        if (inner.startsWith("[")) inner = inner.substring(1)
        if (inner.endsWith("]")) inner = inner.substring(0, inner.length - 1)
        return splitTopLevel(inner, ',').map { unquoteScalar(it) }.filter { it.isNotEmpty() }
    }

    private fun parseBlockMap(lines: List<Pair<Int, String>>): Map<String, Any?> {
        if (lines.isEmpty()) return emptyMap()
        val result = linkedMapOf<String, Any?>()
        val baseIndent = lines[0].first
        var idx = 0
        while (idx < lines.size) {
            val cur = lines[idx]
            if (cur.first < baseIndent) { idx++; continue }
            val kv = splitFirstKeyValue(cur.second)
            if (kv == null) { idx++; continue }
            val key = kv.first
            val valPart = kv.second
            if (valPart.isNotEmpty()) {
                result[key] = parseScalarOrFlowValue(valPart)
                idx++
            } else {
                val children = mutableListOf<Pair<Int, String>>()
                var nextIdx = idx + 1
                while (nextIdx < lines.size && lines[nextIdx].first > cur.first) {
                    children.add(lines[nextIdx])
                    nextIdx++
                }
                if (children.isNotEmpty()) {
                    val firstChild = children[0].second
                    if (firstChild == "-" || firstChild.startsWith("- ")) {
                        val arr = children.mapNotNull { line ->
                            if (!line.second.startsWith("-")) return@mapNotNull null
                            val s = unquoteScalar(line.second.substring(1).trim())
                            if (s.isEmpty()) null else s
                        }
                        result[key] = arr
                    } else {
                        result[key] = parseBlockMap(children)
                    }
                }
                idx = nextIdx
            }
        }
        return result
    }

    private fun parseScalarOrFlowValue(raw: String): Any? {
        val t = stripInlineComment(raw).trim()
        if (t.startsWith("{") && t.endsWith("}")) return parseFlowMap(t)
        if (t.startsWith("[") && t.endsWith("]")) return parseFlowArray(t)
        return unquoteScalar(t)
    }

    private fun splitTopLevel(s: String, separator: Char): List<String> {
        val parts = mutableListOf<String>()
        val current = StringBuilder()
        var inSingle = false
        var inDouble = false
        var prevEscape = false
        var braceDepth = 0
        var bracketDepth = 0
        for (ch in s) {
            if (prevEscape) {
                current.append(ch)
                prevEscape = false
                continue
            }
            if (ch == '\\' && inDouble) {
                current.append(ch)
                prevEscape = true
                continue
            }
            if (ch == '\'' && !inDouble) {
                inSingle = !inSingle
                current.append(ch)
                continue
            }
            if (ch == '"' && !inSingle) {
                inDouble = !inDouble
                current.append(ch)
                continue
            }
            if (!inSingle && !inDouble) {
                if (ch == '{') braceDepth += 1
                else if (ch == '}') braceDepth = maxOf(0, braceDepth - 1)
                else if (ch == '[') bracketDepth += 1
                else if (ch == ']') bracketDepth = maxOf(0, bracketDepth - 1)
                else if (ch == separator && braceDepth == 0 && bracketDepth == 0) {
                    parts.add(current.toString())
                    current.setLength(0)
                    continue
                }
            }
            current.append(ch)
        }
        if (current.toString().trim().isNotEmpty()) parts.add(current.toString())
        return parts
    }

    private fun splitFirstKeyValue(s: String): Pair<String, String>? {
        var inSingle = false
        var inDouble = false
        var prevEscape = false
        val chars = s.toCharArray()
        for (i in chars.indices) {
            val ch = chars[i]
            if (prevEscape) { prevEscape = false; continue }
            if (ch == '\\' && inDouble) { prevEscape = true; continue }
            if (ch == '\'' && !inDouble) { inSingle = !inSingle; continue }
            if (ch == '"' && !inSingle) { inDouble = !inDouble; continue }
            if (ch == ':' && !inSingle && !inDouble) {
                val nextIsBoundary = (i + 1 == chars.size) || chars[i + 1] == ' ' || chars[i + 1] == '\t' ||
                    chars[i + 1] == '{' || chars[i + 1] == '[' || chars[i + 1] == '"' || chars[i + 1] == '\''
                if (nextIsBoundary) {
                    val keyRaw = String(chars, 0, i).trim()
                    val valRaw = if (i + 1 < chars.size) String(chars, i + 1, chars.size - i - 1).trim() else ""
                    val cleanKey = unquoteScalar(keyRaw)
                    if (cleanKey.isEmpty()) return null
                    return cleanKey to valRaw
                }
            }
        }
        return null
    }

    private fun stripInlineComment(s: String): String {
        var inSingle = false
        var inDouble = false
        var prevEscape = false
        val chars = s.toCharArray()
        for (i in chars.indices) {
            val ch = chars[i]
            if (prevEscape) { prevEscape = false; continue }
            if (ch == '\\' && inDouble) { prevEscape = true; continue }
            if (ch == '\'' && !inDouble) { inSingle = !inSingle; continue }
            if (ch == '"' && !inSingle) { inDouble = !inDouble; continue }
            if (ch == '#' && !inSingle && !inDouble && i > 0 && (chars[i - 1] == ' ' || chars[i - 1] == '\t')) {
                return String(chars, 0, i).trim()
            }
        }
        return s
    }

    private fun unquoteScalar(raw: String): String {
        val t = raw.trim()
        if (t.length < 2) return t
        if (t.startsWith("\"") && t.endsWith("\"")) {
            val inner = t.substring(1, t.length - 1)
            return inner.replace("\\\"", "\"").replace("\\\\", "\\").replace("\\n", "\n")
        }
        if (t.startsWith("'") && t.endsWith("'")) {
            val inner = t.substring(1, t.length - 1)
            return inner.replace("''", "'")
        }
        return t
    }

    @Suppress("UNCHECKED_CAST")
    private fun asMap(v: Any?): Map<String, Any?>? = v as? Map<String, Any?>

    private fun asStr(v: Any?): String? = when (v) {
        is String -> v
        is Number -> v.toString()
        is Boolean -> v.toString()
        else -> null
    }

    private fun asList(v: Any?): List<String> = when (v) {
        is List<*> -> v.mapNotNull { asStr(it)?.trim() }.filter { it.isNotEmpty() }
        is String -> v.split(",").map { it.trim() }.filter { it.isNotEmpty() }
        else -> emptyList()
    }

    private fun convertProxyDict(dict: Map<String, Any?>): Pair<ProxyConfigModel, String>? {
        fun str(key: String, map: Map<String, Any?> = dict): String? {
            val s = asStr(map[key])?.trim() ?: return null
            return if (s.isEmpty() || s == "null" || s == "~") null else s
        }
        fun findCI(target: String, map: Map<String, Any?>): String? {
            for ((k, v) in map) {
                if (k.lowercase(Locale.US) == target.lowercase(Locale.US)) {
                    val s = asStr(v)?.trim()
                    if (!s.isNullOrEmpty()) return s
                }
            }
            return null
        }
        fun intVal(key: String, map: Map<String, Any?> = dict): Int? = str(key, map)?.toIntOrNull()
        fun boolVal(key: String, map: Map<String, Any?> = dict): Boolean? {
            val s = str(key, map)?.lowercase(Locale.US) ?: return null
            return when (s) {
                "true", "1", "yes" -> true
                "false", "0", "no" -> false
                else -> null
            }
        }
        fun submap(key: String, map: Map<String, Any?> = dict): Map<String, Any?>? = asMap(map[key])
        fun strList(key: String, map: Map<String, Any?> = dict): List<String> = asList(map[key])

        val type = str("type")?.lowercase(Locale.US) ?: return null
        val rawServer = str("server") ?: return null
        val port = intVal("port") ?: return null
        if (port !in 1..65535) return null

        val host = rawServer.trim('[', ']', ' ')
        if (host.isEmpty()) return null
        val urlHost = if (host.contains(":")) "[$host]" else host
        val name = str("name") ?: "${type.uppercase(Locale.US)} $host:$port"
        val encName = Uri.encode(name)

        val network = (str("network") ?: "tcp").lowercase(Locale.US)
        val wsOpts = submap("ws-opts")
        val wsHeaders = wsOpts?.let { submap("headers", it) }
        val wsPath = wsOpts?.let { str("path", it) }
        val wsHost = (wsHeaders?.let { findCI("host", it) }) ?: wsOpts?.let { findCI("host", it) }

        val grpcOpts = submap("grpc-opts")
        val grpcService = grpcOpts?.let { str("grpc-service-name", it) }

        val h2Opts = submap("h2-opts")
        val h2Path = h2Opts?.let { strList("path", it).firstOrNull() ?: str("path", it) }
        val h2Host = h2Opts?.let { strList("host", it).firstOrNull() ?: str("host", it) }

        val realityOpts = submap("reality-opts")
        val realityPubKey = realityOpts?.let { str("public-key", it) }
        val realityShortId = realityOpts?.let { str("short-id", it) }

        val sni = str("servername") ?: str("sni")
        val fp = str("client-fingerprint")
        val alpn = strList("alpn")
        val insecure = boolVal("skip-cert-verify") == true

        fun buildQuery(pairs: List<Pair<String, String?>>): String {
            val parts = mutableListOf<String>()
            for ((k, v) in pairs) {
                if (!v.isNullOrEmpty()) {
                    parts.add("${Uri.encode(k)}=${Uri.encode(v)}")
                }
            }
            return if (parts.isEmpty()) "" else "?" + parts.joinToString("&")
        }

        return when (type) {
            "vless" -> {
                val uuid = str("uuid") ?: return null
                val tlsEnabled = (boolVal("tls") == true) || (realityPubKey != null)
                val security = if (realityPubKey != null) "reality" else if (tlsEnabled) "tls" else "none"
                val netType = if (network == "h2") "http" else network
                val tPath = wsPath ?: h2Path
                val tHost = wsHost ?: h2Host
                val q = buildQuery(listOf(
                    "encryption" to "none",
                    "security" to security,
                    "type" to netType,
                    "sni" to (sni ?: if (tlsEnabled) tHost else null),
                    "fp" to fp,
                    "flow" to str("flow"),
                    "pbk" to realityPubKey,
                    "sid" to realityShortId,
                    "alpn" to if (alpn.isEmpty()) null else alpn.joinToString(","),
                    "path" to tPath,
                    "host" to tHost,
                    "serviceName" to grpcService
                ))
                val uri = "vless://${Uri.encode(uuid)}@$urlHost:$port$q#$encName"
                ProxyConfigModel(protocolType = ProxyProtocol.VLESS, rawUri = uri, host = host, port = port) to name
            }
            "vmess" -> {
                val uuid = str("uuid") ?: return null
                val tlsEnabled = boolVal("tls") == true
                val netType = if (network == "http") "h2" else network
                val tPath = wsPath ?: grpcService ?: h2Path ?: ""
                val tHost = wsHost ?: h2Host ?: ""
                val vmessObj = JSONObject().apply {
                    put("v", "2")
                    put("ps", name)
                    put("add", host)
                    put("port", port.toString())
                    put("id", uuid)
                    put("aid", (intVal("alterId") ?: 0).toString())
                    put("scy", str("cipher") ?: "auto")
                    put("net", netType)
                    put("type", "none")
                    put("host", tHost)
                    put("path", tPath)
                    put("tls", if (tlsEnabled) "tls" else "")
                    put("sni", sni ?: if (tlsEnabled) tHost else "")
                    put("alpn", alpn.joinToString(","))
                    put("fp", fp ?: "")
                }
                val b64 = Base64.encodeToString(vmessObj.toString().toByteArray(Charsets.UTF_8), Base64.NO_WRAP)
                ProxyConfigModel(protocolType = ProxyProtocol.VMESS, rawUri = "vmess://$b64", host = host, port = port) to name
            }
            "trojan" -> {
                val password = str("password") ?: return null
                val security = if (realityPubKey != null) "reality" else if (boolVal("tls") == false) "none" else "tls"
                val netType = if (network == "h2") "http" else network
                val tPath = wsPath ?: h2Path
                val tHost = wsHost ?: h2Host
                val q = buildQuery(listOf(
                    "security" to security,
                    "type" to netType,
                    "sni" to (sni ?: tHost),
                    "fp" to fp,
                    "pbk" to realityPubKey,
                    "sid" to realityShortId,
                    "alpn" to if (alpn.isEmpty()) null else alpn.joinToString(","),
                    "path" to tPath,
                    "host" to tHost,
                    "serviceName" to grpcService
                ))
                val uri = "trojan://${Uri.encode(password)}@$urlHost:$port$q#$encName"
                ProxyConfigModel(protocolType = ProxyProtocol.TROJAN, rawUri = uri, host = host, port = port) to name
            }
            "ss", "shadowsocks" -> {
                val cipher = str("cipher") ?: return null
                val password = str("password") ?: return null
                val cred = "$cipher:$password".toByteArray(Charsets.UTF_8)
                val b64 = Base64.encodeToString(cred, Base64.URL_SAFE or Base64.NO_WRAP or Base64.NO_PADDING)
                val uri = "ss://$b64@$urlHost:$port#$encName"
                ProxyConfigModel(protocolType = ProxyProtocol.SHADOWSOCKS, rawUri = uri, host = host, port = port) to name
            }
            "hysteria2", "hy2" -> {
                val password = str("password") ?: str("auth") ?: return null
                val q = buildQuery(listOf(
                    "sni" to sni,
                    "insecure" to if (insecure) "1" else null,
                    "obfs" to str("obfs"),
                    "obfs-password" to str("obfs-password"),
                    "alpn" to if (alpn.isEmpty()) null else alpn.joinToString(",")
                ))
                val uri = "hysteria2://${Uri.encode(password)}@$urlHost:$port$q#$encName"
                ProxyConfigModel(protocolType = ProxyProtocol.HYSTERIA2, rawUri = uri, host = host, port = port) to name
            }
            "wireguard", "wg" -> {
                val privKey = str("private-key") ?: return null
                val pubKey = str("public-key") ?: return null
                val addrParts = mutableListOf<String>()
                str("ip")?.let { addrParts.add(it) }
                str("ipv6")?.let { addrParts.add(it) }
                val reservedList = strList("reserved")
                val q = buildQuery(listOf(
                    "publickey" to pubKey,
                    "address" to if (addrParts.isEmpty()) null else addrParts.joinToString(","),
                    "mtu" to intVal("mtu")?.toString(),
                    "reserved" to if (reservedList.isEmpty()) null else reservedList.joinToString(",")
                ))
                val uri = "wireguard://${Uri.encode(privKey)}@$urlHost:$port$q#$encName"
                ProxyConfigModel(protocolType = ProxyProtocol.WIREGUARD, rawUri = uri, host = host, port = port) to name
            }
            "socks5" -> {
                val cfg = ProxyConfigModel(
                    protocolType = ProxyProtocol.SOCKS5,
                    rawUri = "",
                    host = host,
                    port = port,
                    username = str("username") ?: "",
                    password = str("password") ?: "",
                    enableUdp = boolVal("udp") ?: true
                )
                cfg to name
            }
            "http" -> {
                val cfg = ProxyConfigModel(
                    protocolType = ProxyProtocol.HTTP,
                    rawUri = "",
                    host = host,
                    port = port,
                    username = str("username") ?: "",
                    password = str("password") ?: "",
                    enableUdp = false
                )
                cfg to name
            }
            else -> null
        }
    }
}

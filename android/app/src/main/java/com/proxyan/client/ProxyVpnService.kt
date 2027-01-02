package com.proxyan.client

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.TrafficStats
import android.net.VpnService
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.os.Process
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import java.net.HttpURLConnection
import java.net.Socket
import java.net.URL
import java.util.concurrent.CopyOnWriteArraySet
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

enum class VpnStatus { DISCONNECTED, CONNECTING, CONNECTED, DISCONNECTING, ERROR }

object VpnManager {
    private val mainHandler = Handler(Looper.getMainLooper())
    private val listeners = CopyOnWriteArraySet<() -> Unit>()

    @Volatile var status: VpnStatus = VpnStatus.DISCONNECTED
    @Volatile var lastError: String? = null
    @Volatile var infoBanner: String = ""
    @Volatile var lastDisconnectReason: String = "Chưa có"
    @Volatile var activeConfigSnapshot: ProxyConfigModel? = null
    @Volatile var connectedAtMs: Long = 0L
    @Volatile var sessionUp: Long = 0L
    @Volatile var sessionDown: Long = 0L
    @Volatile var speedUp: Long = 0L
    @Volatile var speedDown: Long = 0L
    @Volatile var speedHistoryUp: List<Long> = emptyList()
    @Volatile var speedHistoryDown: List<Long> = emptyList()
    private val historyLock = Any()
    private val upDeque = ArrayDeque<Long>()
    private val downDeque = ArrayDeque<Long>()

    fun recordSpeedSample(up: Long, down: Long) {
        synchronized(historyLock) {
            upDeque.addLast(maxOf(0L, up))
            downDeque.addLast(maxOf(0L, down))
            while (upDeque.size > 30) upDeque.removeFirst()
            while (downDeque.size > 30) downDeque.removeFirst()
            speedHistoryUp = upDeque.toList()
            speedHistoryDown = downDeque.toList()
        }
    }

    fun clearSpeedHistory() {
        synchronized(historyLock) {
            upDeque.clear()
            downDeque.clear()
            speedHistoryUp = emptyList()
            speedHistoryDown = emptyList()
        }
    }

    fun addListener(listener: () -> Unit) {
        listeners.add(listener)
    }

    fun removeListener(listener: () -> Unit) {
        listeners.remove(listener)
    }

    fun notifyChanged() {
        if (Looper.myLooper() == Looper.getMainLooper()) {
            listeners.forEach { try { it() } catch (_: Throwable) {} }
        } else {
            mainHandler.post {
                listeners.forEach { try { it() } catch (_: Throwable) {} }
            }
        }
    }

    fun isActiveOrBusy(): Boolean = status == VpnStatus.CONNECTED || status == VpnStatus.CONNECTING || status == VpnStatus.DISCONNECTING
}

class ProxyVpnService : VpnService() {
    companion object {
        const val ACTION_START = "com.proxyan.client.action.START"
        const val ACTION_STOP = "com.proxyan.client.action.STOP"
        const val ACTION_RESTART = "com.proxyan.client.action.RESTART"
        const val ACTION_SWITCH_NEXT_NODE = "com.proxyan.client.action.SWITCH_NEXT_NODE"
        const val NOTIF_CHANNEL = "proxyan_vpn_channel"
        const val NOTIF_ID = 1001

        @Volatile
        var activeInstance: ProxyVpnService? = null

        fun protectSocket(socket: Socket): Boolean {
            return try { activeInstance?.protect(socket) ?: false } catch (_: Throwable) { false }
        }

        fun protectFd(fd: Int): Boolean {
            return try { activeInstance?.protect(fd) ?: false } catch (_: Throwable) { false }
        }

        fun start(context: Context, restart: Boolean = false) {
            val intent = Intent(context, ProxyVpnService::class.java).setAction(if (restart) ACTION_RESTART else ACTION_START)
            ContextCompat.startForegroundService(context, intent)
        }

        fun stop(context: Context, reason: String = "Người dùng tắt VPN") {
            val inst = activeInstance
            if (inst != null) {
                inst.handler.post { inst.stopVpnInternal(reason) }
            } else {
                VpnManager.status = VpnStatus.DISCONNECTED
                VpnManager.activeConfigSnapshot = null
                VpnManager.speedUp = 0L
                VpnManager.speedDown = 0L
                VpnManager.notifyChanged()
                ProxyQuickTileService.requestSync(context)
            }
        }
    }

    private val handler = Handler(Looper.getMainLooper())
    private val bgExec = Executors.newCachedThreadPool()

    @Volatile private var tunInterface: ParcelFileDescriptor? = null
    @Volatile private var generation: Int = 0
    @Volatile private var connectedGeneration: Int = -1
    private var telemetryRunnable: Runnable? = null
    private var telemetryTick: Int = 0
    private var prevTx: Long = -1L
    private var prevRx: Long = -1L

    // Seamless Wi-Fi <-> 4G Network Handover state (v5.4)
    private var networkCallback: ConnectivityManager.NetworkCallback? = null
    @Volatile private var lastPhysicalNetKey: String = ""
    private var pendingHandoverReset: Runnable? = null

    // Background Auto-Failover Watchdog state (v5.4) & v7.0 Smart Latency / Data Limit Guard
    private var failoverRunnable: Runnable? = null
    @Volatile private var failoverStrikes: Int = 0
    @Volatile private var latencyCheckCounter: Int = 0
    @Volatile private var dataLimitWarnedToday: Boolean = false
    private val failoverBusy = AtomicBoolean(false)

    // v5.6: Auto-DPI bypass, schedule guard & smart sleep telemetry
    @Volatile private var didAutoDpiBypassThisSession: Boolean = false
    private var scheduleRunnable: Runnable? = null
    private var lastTelemetryAtMs: Long = 0L

    override fun onCreate() {
        super.onCreate()
        SharedStore.init(this)
        activeInstance = this
        createNotificationChannel()
        XrayBridge.installDialerController { fd -> this.protect(fd) }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val action = intent?.action ?: ACTION_START
        if (action == ACTION_START) {
            didAutoDpiBypassThisSession = false
        }
        if (action == ACTION_STOP) {
            stopVpnInternal("Người dùng tắt VPN")
            return START_NOT_STICKY
        }
        if (action == ACTION_SWITCH_NEXT_NODE) {
            val all = SharedStore.loadProfiles()
            val curCfg = SharedStore.loadConfig()
            val pinned = all.filter { it.isPinned }
            val pool = if (pinned.size >= 2) pinned else all
            if (pool.size < 2) {
                VpnManager.infoBanner = "⚡ Cần ít nhất 2 máy chủ để đổi nhanh từ thông báo"
                VpnManager.notifyChanged()
                return START_STICKY
            }
            val curIdx = pool.indexOfFirst { isSameNode(it.config, curCfg) }
            val next = pool[(curIdx + 1) % pool.size]
            val nextCfg = curCfg.copyConfig().apply {
                protocolType = next.config.protocolType
                rawUri = next.config.rawUri
                host = next.config.host
                port = next.config.port
                username = next.config.username
                password = next.config.password
                nodeSpoofSni = next.config.nodeSpoofSni
            }
            SharedStore.saveConfig(nextCfg)
            val msg = "⚡ Đổi node nhanh: ${next.name}"
            SharedStore.appendLog(msg)
            VpnManager.infoBanner = msg
            VpnManager.notifyChanged()
        }

        startForegroundCompat(buildNotification("Proxyan Client", "Đang kết nối VPN..."))
        VpnManager.status = VpnStatus.CONNECTING
        VpnManager.lastError = null
        VpnManager.speedUp = 0L
        VpnManager.speedDown = 0L
        VpnManager.clearSpeedHistory()
        dataLimitWarnedToday = false
        latencyCheckCounter = 0
        VpnManager.notifyChanged()
        ProxyQuickTileService.requestSync(this)

        val myGen = ++generation
        stopTelemetry()
        stopFailoverWatchdog()
        unregisterHandoverCallback()
        bgExec.execute {
            startVpnWorker(myGen)
        }
        return START_STICKY
    }

    private fun startVpnWorker(myGen: Int) {
        try {
            try { XrayBridge.stopXray() } catch (_: Throwable) {}
            closeTun()

            if (myGen != generation) return
            val cfg = SharedStore.loadConfig()
            SharedStore.appendLog("Đang khởi động ${cfg.protocolType.badge} ${cfg.host}:${cfg.port}")

            // 1. Pre-resolve server IPs (DNS Bootstrap) BEFORE bringing up TUN interface so domain servers never loop
            val resolved = NetworkDiagnostics.resolveIPAddresses(cfg.host)
            val bootstrapIPs = if (resolved.first.isNotEmpty()) resolved.first else resolved.second
            val isIPv6Only = resolved.first.isEmpty() && resolved.second.isNotEmpty()

            // v5.7: Pre-resolve Proxy Chain & Multi-Node Service Routing hosts + Traffic Inspector access log
            val allProfiles = SharedStore.loadProfiles()
            val extraBootstrapHosts = mutableMapOf<String, List<String>>()
            val extraIds = mutableListOf<String>()
            if (cfg.chainEnabled && cfg.chainEntryProfileId.isNotBlank()) extraIds.add(cfg.chainEntryProfileId)
            if (cfg.serviceRoutingEnabled) {
                if (cfg.serviceAiProfileId.isNotBlank()) extraIds.add(cfg.serviceAiProfileId)
                if (cfg.serviceMediaProfileId.isNotBlank()) extraIds.add(cfg.serviceMediaProfileId)
                if (cfg.serviceSocialProfileId.isNotBlank()) extraIds.add(cfg.serviceSocialProfileId)
            }
            for (eid in extraIds.distinct()) {
                val p = allProfiles.firstOrNull { it.id.equals(eid.trim(), ignoreCase = true) } ?: continue
                val h = p.config.host.trim().trim('[', ']', ' ')
                if (h.isNotEmpty() && !NetworkDiagnostics.isRawIPAddress(h) && !extraBootstrapHosts.containsKey(h)) {
                    val r = NetworkDiagnostics.resolveIPAddresses(h)
                    val ips = if (r.first.isNotEmpty()) r.first else r.second
                    if (ips.isNotEmpty()) extraBootstrapHosts[h] = ips
                }
            }
            val accessLogPath = if (cfg.enableTrafficInspector) SharedStore.trafficAccessLogPath() else null
            if (cfg.enableTrafficInspector) SharedStore.clearTrafficRecords()

            val xrayJson = XrayBridge.buildXrayConfig(
                cfg = cfg,
                tunMode = true,
                bootstrapHost = cfg.host,
                bootstrapIPs = bootstrapIPs,
                isIPv6OnlyServer = isIPv6Only,
                allProfiles = allProfiles,
                extraBootstrapHosts = extraBootstrapHosts,
                trafficAccessLogPath = accessLogPath
            ).getOrElse { e ->
                failVpn(myGen, e.localizedMessage ?: "Lỗi tạo cấu hình Xray")
                return
            }

            if (myGen != generation) return
            val builder = Builder()
                .setSession("Proxyan Client")
                .setMtu(cfg.mtu.coerceIn(1280, 9000))
                .addAddress("10.10.10.2", 30)
                .addAddress("fd00::1", 126)
                .addRoute("::", 0)
                .addDnsServer("1.1.1.1")
                .addDnsServer("8.8.8.8")

            // Exclude private LAN & Hotspot tethering subnets from TUN when bypassLan or Hotspot LAN Share is on
            if (cfg.bypassLan || cfg.enableLanShare) {
                try {
                    for ((routeIp, prefix) in NetworkDiagnostics.computePublicIpv4RoutesExcludingLan()) {
                        builder.addRoute(routeIp, prefix)
                    }
                } catch (_: Throwable) {
                    builder.addRoute("0.0.0.0", 0)
                }
            } else {
                builder.addRoute("0.0.0.0", 0)
            }

            if (Build.VERSION.SDK_INT >= 29) {
                try { builder.setMetered(false) } catch (_: Throwable) {}
            }

            // v5.7: Android Per-App Split Tunneling (always exclude own packageName to prevent routing loops)
            val selectedPkgs = cfg.perAppPackages
                .split(",", ";", "\n")
                .map { it.trim() }
                .filter { it.isNotEmpty() && it != packageName }
                .distinct()
            when (cfg.perAppMode) {
                PerAppSplitMode.BYPASS_SELECTED -> {
                    try { builder.addDisallowedApplication(packageName) } catch (_: Throwable) {}
                    for (pkg in selectedPkgs) {
                        try { builder.addDisallowedApplication(pkg) } catch (_: Throwable) {}
                    }
                }
                PerAppSplitMode.ONLY_SELECTED -> {
                    if (selectedPkgs.isNotEmpty()) {
                        for (pkg in selectedPkgs) {
                            try { builder.addAllowedApplication(pkg) } catch (_: Throwable) {}
                        }
                    } else {
                        try { builder.addDisallowedApplication(packageName) } catch (_: Throwable) {}
                    }
                }
                PerAppSplitMode.ALL -> {
                    try { builder.addDisallowedApplication(packageName) } catch (_: Throwable) {}
                }
            }

            val pfd = try { builder.establish() } catch (_: Throwable) { null }
            if (pfd == null) {
                failVpn(myGen, "Không tạo được giao diện VPN (hãy mở app cấp lại quyền VPN)")
                return
            }
            tunInterface = pfd
            XrayBridge.setTunFd(pfd.fd)

            val spoofTag = when {
                cfg.nodeSpoofSni.trim().isNotEmpty() -> "+NodeSNI:${cfg.nodeSpoofSni.trim()}"
                cfg.enableSpoofSni && cfg.spoofSni.trim().isNotEmpty() -> "+Spoof:${cfg.spoofSni.trim()}"
                cfg.autoSpoofSni -> "+AutoSpoof"
                else -> ""
            }
            val fragTag = if (cfg.enableTlsFragment) "+Frag(${cfg.fragmentPackets}:${cfg.fragmentLength})" else ""
            val muxTag = if (cfg.enableMux) "+Mux(${cfg.muxConcurrency})" else ""
            val noiseTag = if (cfg.enableUdpNoise) "+UDPNoise" else ""
            val shareTag = if (cfg.enableLanShare) "+Hotspot(S5:${cfg.lanShareSocksPort}/HTTP:${cfg.lanShareHttpPort})" else ""
            val gamingTag = if (cfg.gamingMode) "+Gaming" else ""
            val fakeDnsTag = if (cfg.enableFakeDns) "+FakeDNS" else ""
            val dnsTag = "+DNS:${cfg.dnsPrivacyMode.raw}"
            val chainTag = if (cfg.chainEnabled && cfg.chainEntryProfileId.isNotBlank()) "+Chain2Hop" else ""
            val svcTag = if (cfg.serviceRoutingEnabled) "+MultiSvc" else ""
            val inspTag = if (cfg.enableTrafficInspector) "+Inspector" else ""
            val perAppTag = if (cfg.perAppMode != PerAppSplitMode.ALL) "+PerApp(${cfg.perAppMode.raw}:${selectedPkgs.size})" else ""
            val extraTags = listOf(spoofTag, fragTag, muxTag, noiseTag, shareTag, gamingTag, fakeDnsTag, dnsTag, chainTag, svcTag, inspTag, perAppTag).filter { it.isNotEmpty() }.joinToString(" ")
            SharedStore.appendLog("Cấu hình TUN/Xray $extraTags (v4:${resolved.first.size}, v6:${resolved.second.size})")

            if (myGen != generation) {
                closeTun()
                return
            }
            var err = XrayBridge.runXray(xrayJson)
            if (err != null && cfg.enableFakeDns) {
                // FakeDNS fallback: retry once without FakeDNS so VPN still connects
                try { XrayBridge.stopXray() } catch (_: Throwable) {}
                SharedStore.appendLog("⚠ FakeDNS lỗi khởi chạy → Tự thử lại không dùng FakeDNS")
                val fallbackCfg = cfg.copyConfig().apply { enableFakeDns = false }
                val fallbackJson = XrayBridge.buildXrayConfig(
                    cfg = fallbackCfg,
                    tunMode = true,
                    bootstrapHost = cfg.host,
                    bootstrapIPs = bootstrapIPs,
                    isIPv6OnlyServer = isIPv6Only,
                    allProfiles = allProfiles,
                    extraBootstrapHosts = extraBootstrapHosts,
                    trafficAccessLogPath = accessLogPath
                ).getOrNull()
                if (fallbackJson != null) {
                    err = XrayBridge.runXray(fallbackJson)
                }
            }
            if (err != null) {
                try { XrayBridge.stopXray() } catch (_: Throwable) {}
                closeTun()
                failVpn(myGen, err)
                return
            }

            handler.post {
                if (myGen != generation) {
                    try { XrayBridge.stopXray() } catch (_: Throwable) {}
                    closeTun()
                    return@post
                }
                connectedGeneration = myGen
                VpnManager.status = VpnStatus.CONNECTED
                VpnManager.lastError = null
                VpnManager.activeConfigSnapshot = cfg.copyConfig()
                VpnManager.connectedAtMs = System.currentTimeMillis()
                VpnManager.sessionUp = 0L
                VpnManager.sessionDown = 0L
                VpnManager.speedUp = 0L
                VpnManager.speedDown = 0L
                prevTx = -1L
                prevRx = -1L
                val title = buildNotifTitle(cfg)
                updateNotification(title, "Đã kết nối • ↑ 0 B/s  ↓ 0 B/s")
                SharedStore.appendLog("✓ Đã kết nối ${cfg.protocolType.badge} ${cfg.host}:${cfg.port}")
                VpnManager.notifyChanged()
                ProxyQuickTileService.requestSync(this)
                ProxyanWidgetProvider.requestUpdate(this)
                registerHandoverCallback()
                startTelemetry()
                startFailoverWatchdog()
                startScheduleGuard()
            }
        } catch (t: Throwable) {
            failVpn(myGen, t.localizedMessage ?: "Lỗi không xác định khi kết nối VPN")
        }
    }

    private fun buildNotifTitle(cfg: ProxyConfigModel): String {
        val shareSuffix = if (cfg.enableLanShare) " • Hotspot :${cfg.lanShareSocksPort}" else ""
        return "Proxyan • ${cfg.protocolType.badge} ${cfg.host}:${cfg.port}$shareSuffix"
    }

    private fun failVpn(myGen: Int, message: String) {
        if (myGen != generation) return
        handler.post {
            if (myGen != generation) return@post
            unregisterHandoverCallback()
            stopFailoverWatchdog()
            VpnManager.status = VpnStatus.ERROR
            VpnManager.lastError = message
            VpnManager.lastDisconnectReason = message
            VpnManager.activeConfigSnapshot = null
            VpnManager.speedUp = 0L
            VpnManager.speedDown = 0L
            SharedStore.appendLog("✗ Lỗi VPN: $message")
            VpnManager.notifyChanged()
            ProxyQuickTileService.requestSync(this)
            try { stopForeground(true) } catch (_: Throwable) {}
            stopSelf()
        }
    }

    private fun stopVpnInternal(reason: String? = null) {
        generation++
        connectedGeneration = -1
        stopTelemetry()
        stopFailoverWatchdog()
        stopScheduleGuard()
        unregisterHandoverCallback()
        try { XrayBridge.stopXray() } catch (_: Throwable) {}
        closeTun()
        if (reason != null) {
            VpnManager.lastDisconnectReason = reason
            SharedStore.appendLog("■ Ngắt kết nối: $reason")
        }
        if (VpnManager.status != VpnStatus.ERROR) {
            VpnManager.status = VpnStatus.DISCONNECTED
        }
        VpnManager.activeConfigSnapshot = null
        VpnManager.speedUp = 0L
        VpnManager.speedDown = 0L
        VpnManager.clearSpeedHistory()
        VpnManager.notifyChanged()
        ProxyQuickTileService.requestSync(this)
        ProxyanWidgetProvider.requestUpdate(this)
        try { stopForeground(true) } catch (_: Throwable) {}
        stopSelf()
    }

    private fun closeTun() {
        val old = tunInterface
        tunInterface = null
        try { old?.close() } catch (_: Throwable) {}
    }

    override fun onRevoke() {
        handler.post { stopVpnInternal("Hệ thống thu hồi quyền VPN") }
        super.onRevoke()
    }

    override fun onDestroy() {
        generation++
        stopTelemetry()
        stopFailoverWatchdog()
        stopScheduleGuard()
        unregisterHandoverCallback()
        try { XrayBridge.stopXray() } catch (_: Throwable) {}
        closeTun()
        if (activeInstance === this) activeInstance = null
        if (VpnManager.status == VpnStatus.CONNECTED || VpnManager.status == VpnStatus.CONNECTING) {
            VpnManager.status = VpnStatus.DISCONNECTED
            VpnManager.activeConfigSnapshot = null
            VpnManager.speedUp = 0L
            VpnManager.speedDown = 0L
            VpnManager.notifyChanged()
            ProxyQuickTileService.requestSync(this)
        }
        try { bgExec.shutdownNow() } catch (_: Throwable) {}
        super.onDestroy()
    }

    // MARK: - Seamless Wi-Fi <-> 4G Network Handover (v5.4)

    private fun registerHandoverCallback() {
        unregisterHandoverCallback()
        val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager ?: return
        lastPhysicalNetKey = currentPhysicalNetworkSummary(cm)
        val req = NetworkRequest.Builder()
            .addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            .addCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN)
            .build()

        val cb = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                handlePhysicalNetworkChange(cm, network)
            }

            override fun onCapabilitiesChanged(network: Network, networkCapabilities: NetworkCapabilities) {
                handlePhysicalNetworkChange(cm, network)
            }
        }
        try {
            cm.registerNetworkCallback(req, cb)
            networkCallback = cb
        } catch (_: Throwable) {
        }
    }

    private fun handlePhysicalNetworkChange(cm: ConnectivityManager, network: Network) {
        if (VpnManager.status != VpnStatus.CONNECTED) return
        val caps = try { cm.getNetworkCapabilities(network) } catch (_: Throwable) { null } ?: return
        if (!caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN)) return

        try {
            setUnderlyingNetworks(arrayOf(network))
        } catch (_: Throwable) {
        }

        val transport = when {
            caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> "Wi-Fi"
            caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> "4G/5G"
            caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) -> "Ethernet"
            else -> "Mạng mới"
        }
        val netKey = "${network.networkHandle}:$transport"
        val prev = lastPhysicalNetKey
        if (netKey == prev) return
        lastPhysicalNetKey = netKey
        if (prev.isEmpty()) return

        handler.post {
            pendingHandoverReset?.let { handler.removeCallbacks(it) }
            val r = Runnable {
                if (VpnManager.status != VpnStatus.CONNECTED) return@Runnable
                bgExec.execute {
                    try {
                        XrayBridge.resetConnections()
                        SharedStore.appendLog("Đổi mạng ($transport) → Đã tự làm mới kết nối chống treo")
                    } catch (_: Throwable) {
                    }
                }
            }
            pendingHandoverReset = r
            handler.postDelayed(r, 700L)
        }
    }

    private fun currentPhysicalNetworkSummary(cm: ConnectivityManager): String {
        return try {
            for (n in cm.allNetworks) {
                val c = cm.getNetworkCapabilities(n) ?: continue
                if (!c.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) ||
                    !c.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN)) continue
                val t = when {
                    c.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> "Wi-Fi"
                    c.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> "4G/5G"
                    c.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) -> "Ethernet"
                    else -> "Other"
                }
                return "${n.networkHandle}:$t"
            }
            ""
        } catch (_: Throwable) {
            ""
        }
    }

    private fun hasPhysicalInternet(): Boolean {
        val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager ?: return true
        return currentPhysicalNetworkSummary(cm).isNotEmpty()
    }

    private fun unregisterHandoverCallback() {
        pendingHandoverReset?.let { handler.removeCallbacks(it) }
        pendingHandoverReset = null
        val cb = networkCallback ?: return
        networkCallback = null
        try {
            val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
            cm?.unregisterNetworkCallback(cb)
        } catch (_: Throwable) {
        }
    }

    // MARK: - Background Auto-Failover Watchdog (v5.4)

    private fun startFailoverWatchdog() {
        stopFailoverWatchdog()
        val snap = VpnManager.activeConfigSnapshot ?: return
        if (!snap.autoFailover && !snap.autoDpiBypass && !snap.smartLatencySwitch) return
        failoverStrikes = 0
        latencyCheckCounter = 0
        failoverBusy.set(false)
        val r = object : Runnable {
            override fun run() {
                if (VpnManager.status != VpnStatus.CONNECTED) return
                val curCfg = VpnManager.activeConfigSnapshot
                if (curCfg == null || (!curCfg.autoFailover && !curCfg.autoDpiBypass && !curCfg.smartLatencySwitch)) return
                if (failoverBusy.compareAndSet(false, true)) {
                    bgExec.execute {
                        try {
                            checkTunnelAndFailoverIfDead(curCfg)
                        } finally {
                            failoverBusy.set(false)
                        }
                    }
                }
                handler.postDelayed(this, 25_000L)
            }
        }
        failoverRunnable = r
        handler.postDelayed(r, 25_000L)
    }

    private fun stopFailoverWatchdog() {
        failoverRunnable?.let { handler.removeCallbacks(it) }
        failoverRunnable = null
        failoverStrikes = 0
        failoverBusy.set(false)
    }

    private fun probeThroughActiveTunnelMs(urlStr: String, timeoutMs: Int = 4000): Int? {
        var conn: HttpURLConnection? = null
        val t0 = System.nanoTime()
        return try {
            conn = (URL(urlStr).openConnection() as HttpURLConnection).apply {
                requestMethod = "GET"
                connectTimeout = timeoutMs
                readTimeout = timeoutMs
                instanceFollowRedirects = false
                setRequestProperty("User-Agent", "Proxyan-Android/7.0")
                setRequestProperty("Cache-Control", "no-cache")
            }
            if (conn.responseCode in 200..399) {
                maxOf(1, ((System.nanoTime() - t0) / 1_000_000L).toInt())
            } else null
        } catch (_: Throwable) {
            null
        } finally {
            try { conn?.disconnect() } catch (_: Throwable) {}
        }
    }

    private fun measureTunnelLatencyMs(): Int? {
        probeThroughActiveTunnelMs("https://www.gstatic.com/generate_204", 3800)?.let { return it }
        return probeThroughActiveTunnelMs("http://cp.cloudflare.com/generate_204", 3500)
    }

    private fun isTunnelAlive(): Boolean = measureTunnelLatencyMs() != null

    private fun isSameNode(a: ProxyConfigModel, b: ProxyConfigModel): Boolean {
        if (a.protocolType != b.protocolType) return false
        if (a.protocolType.usesXrayCore && a.rawUri.isNotEmpty() && b.rawUri.isNotEmpty()) {
            return a.rawUri == b.rawUri
        }
        return a.host == b.host && a.port == b.port
    }

    private fun switchToBestCandidate(curCfg: ProxyConfigModel, maxCandidateMs: Int? = null, reasonPrefix: String = "🛡 Auto-Failover") {
        val all = SharedStore.loadProfiles()
        val others = all.filter { !isSameNode(it.config, curCfg) }
        if (others.isEmpty()) return
        val ordered = others.filter { it.isPinned } + others.filter { !it.isPinned }
        val candidates = ordered.take(8)

        var winner: SavedProxyProfile? = null
        var winnerMs = Int.MAX_VALUE

        val xrayCands = candidates.filter { it.config.protocolType.usesXrayCore && it.config.rawUri.isNotEmpty() }
        val directCands = candidates.filter { !(it.config.protocolType.usesXrayCore && it.config.rawUri.isNotEmpty()) }

        if (xrayCands.isNotEmpty()) {
            val map = XrayBridge.pingBatch(xrayCands.map { it.id to it.config }, curCfg, timeoutSec = 4)
            for (item in xrayCands) {
                val ms = map[item.id]
                if (ms != null && ms in 1 until winnerMs) {
                    winner = item
                    winnerMs = ms
                }
            }
        }
        for (item in directCands) {
            val ms = NetworkChecker.probeHttp204ViaProxySync(item.config, timeoutMs = 3000, protect = true)
            if (ms != null && ms in 1 until winnerMs) {
                winner = item
                winnerMs = ms
            }
        }

        val chosen = winner
        if (chosen == null) {
            if (maxCandidateMs == null) {
                SharedStore.appendLog("Auto-Failover: Máy chủ hiện tại mất phản hồi nhưng chưa có node dự phòng nào sống.")
            }
            return
        }
        if (maxCandidateMs != null && winnerMs >= maxCandidateMs) return

        val nextCfg = curCfg.copyConfig().apply {
            protocolType = chosen.config.protocolType
            rawUri = chosen.config.rawUri
            host = chosen.config.host
            port = chosen.config.port
            username = chosen.config.username
            password = chosen.config.password
            nodeSpoofSni = chosen.config.nodeSpoofSni
        }
        SharedStore.saveConfig(nextCfg)
        val msg = "$reasonPrefix: Đã tự chuyển sang ${chosen.name} ($winnerMs ms)"
        SharedStore.appendLog(msg)
        VpnManager.infoBanner = msg
        handler.post {
            if (VpnManager.status == VpnStatus.CONNECTED) {
                start(this@ProxyVpnService, restart = true)
            }
        }
    }

    private fun checkTunnelAndFailoverIfDead(curCfg: ProxyConfigModel) {
        if (VpnManager.status != VpnStatus.CONNECTED) return
        if (!hasPhysicalInternet()) {
            failoverStrikes = 0
            return
        }
        val aliveMs = measureTunnelLatencyMs()
        if (aliveMs != null) {
            failoverStrikes = 0
            if (curCfg.smartLatencySwitch) {
                latencyCheckCounter++
                if (latencyCheckCounter >= 10 && aliveMs > 400) {
                    latencyCheckCounter = 0
                    val targetMax = minOf(220, maxOf(80, aliveMs * 60 / 100))
                    switchToBestCandidate(curCfg, maxCandidateMs = targetMax, reasonPrefix = "⚡ Smart Latency (cũ ${aliveMs}ms)")
                }
            }
            return
        }
        failoverStrikes++
        if (failoverStrikes < 3) return

        try { Thread.sleep(1500L) } catch (_: Throwable) {}
        if (VpnManager.status != VpnStatus.CONNECTED || isTunnelAlive()) {
            failoverStrikes = 0
            return
        }
        failoverStrikes = 0

        if (curCfg.autoDpiBypass && !didAutoDpiBypassThisSession &&
            !curCfg.enableTlsFragment && !curCfg.autoSpoofSni && !curCfg.enableSpoofSni &&
            curCfg.protocolType.usesXrayCore && curCfg.rawUri.isNotEmpty()) {
            didAutoDpiBypassThisSession = true
            val upgraded = curCfg.copyConfig().apply {
                enableTlsFragment = true
                fragmentPackets = "tlshello"
                fragmentLength = "50-100"
                fragmentInterval = "10-20"
                autoSpoofSni = true
            }
            SharedStore.saveConfig(upgraded)
            val msg = "🛡 Tự phát hiện chặn DPI → Đã tự bật chống DPI Magic V2Ray và kết nối lại"
            SharedStore.appendLog(msg)
            VpnManager.infoBanner = msg
            handler.post {
                if (VpnManager.status == VpnStatus.CONNECTED) {
                    start(this@ProxyVpnService, restart = true)
                }
            }
            return
        }
        if (!curCfg.autoFailover) return
        switchToBestCandidate(curCfg)
    }

    // MARK: - Schedule Guard & Smart Sleep (v5.6)

    private fun startScheduleGuard() {
        stopScheduleGuard()
        val r = object : Runnable {
            override fun run() {
                val cfg = SharedStore.loadConfig()
                if (!cfg.scheduleEnabled) return
                if (!NetworkDiagnostics.isCurrentScheduleActive(cfg.scheduleStartMinute, cfg.scheduleEndMinute)) {
                    SharedStore.appendLog("⏰ Hết khung giờ hẹn → Tự tắt VPN")
                    stopVpnInternal("Hết khung giờ hẹn (Schedule)")
                    return
                }
                handler.postDelayed(this, 30_000L)
            }
        }
        scheduleRunnable = r
        handler.postDelayed(r, 30_000L)
    }

    private fun stopScheduleGuard() {
        scheduleRunnable?.let { handler.removeCallbacks(it) }
        scheduleRunnable = null
    }

    // MARK: - Telemetry & Live Speed Notification (v5.4)

    private fun startTelemetry() {
        stopTelemetry()
        telemetryTick = 0
        lastTelemetryAtMs = 0L
        val r = object : Runnable {
            override fun run() {
                if (VpnManager.status != VpnStatus.CONNECTED) return
                telemetryTick++
                val nowMs = System.currentTimeMillis()
                val elapsedSec = if (lastTelemetryAtMs > 0) maxOf(1L, (nowMs - lastTelemetryAtMs) / 1000L) else 1L
                lastTelemetryAtMs = nowMs
                val uid = Process.myUid()
                val tx = TrafficStats.getUidTxBytes(uid)
                val rx = TrafficStats.getUidRxBytes(uid)
                var du = 0L
                var dd = 0L
                if (prevTx >= 0 && tx >= prevTx && rx >= prevRx) {
                    du = tx - prevTx
                    dd = rx - prevRx
                    if (du > 0 || dd > 0) {
                        VpnManager.sessionUp += du
                        VpnManager.sessionDown += dd
                        SharedStore.addLifetimeTraffic(du, dd)
                    }
                }
                prevTx = tx
                prevRx = rx
                VpnManager.speedUp = du / elapsedSec
                VpnManager.speedDown = dd / elapsedSec
                VpnManager.recordSpeedSample(VpnManager.speedUp, VpnManager.speedDown)
                val cfg = VpnManager.activeConfigSnapshot
                if (cfg != null && cfg.dailyDataLimitMB > 0) {
                    val limitBytes = cfg.dailyDataLimitMB.toLong() * 1024L * 1024L
                    val todayBytes = SharedStore.todayTrafficBytes()
                    if (todayBytes >= limitBytes) {
                        if (!dataLimitWarnedToday) {
                            dataLimitWarnedToday = true
                            val warnMsg = "⚠ Đã đạt hạn mức Data ngày (${cfg.dailyDataLimitMB} MB)"
                            SharedStore.appendLog(warnMsg)
                            VpnManager.infoBanner = warnMsg
                        }
                        if (cfg.autoStopOnDataLimit) {
                            stopVpnInternal("Đã đạt hạn mức Data ngày (${cfg.dailyDataLimitMB} MB)")
                            return
                        }
                    }
                }
                val smartSleep = cfg?.smartSleep == true
                if (telemetryTick % 2 == 0 || telemetryTick == 1) {
                    if (cfg != null) {
                        val title = buildNotifTitle(cfg)
                        val sessionTotal = SharedStore.formatBytes(VpnManager.sessionUp + VpnManager.sessionDown)
                        val body = "↑ ${SharedStore.formatBytes(VpnManager.speedUp)}/s  ↓ ${SharedStore.formatBytes(VpnManager.speedDown)}/s • Phiên: $sessionTotal"
                        updateNotification(title, body)
                    }
                }
                VpnManager.notifyChanged()
                handler.postDelayed(this, if (smartSleep) 60_000L else 1_000L)
            }
        }
        telemetryRunnable = r
        handler.postDelayed(r, 1_000L)
    }

    private fun stopTelemetry() {
        telemetryRunnable?.let { handler.removeCallbacks(it) }
        telemetryRunnable = null
        VpnManager.speedUp = 0L
        VpnManager.speedDown = 0L
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= 26) {
            val mgr = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (mgr.getNotificationChannel(NOTIF_CHANNEL) == null) {
                val ch = NotificationChannel(NOTIF_CHANNEL, "Proxyan VPN", NotificationManager.IMPORTANCE_LOW).apply {
                    description = "Trạng thái & tốc độ kết nối VPN Proxyan"
                    setShowBadge(false)
                }
                mgr.createNotificationChannel(ch)
            }
        }
    }

    private fun buildNotification(title: String, text: String): Notification {
        val openIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val openPending = PendingIntent.getActivity(this, 1, openIntent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val stopIntent = Intent(this, ProxyVpnService::class.java).setAction(ACTION_STOP)
        val stopPending = PendingIntent.getService(this, 2, stopIntent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val switchIntent = Intent(this, ProxyVpnService::class.java).setAction(ACTION_SWITCH_NEXT_NODE)
        val switchPending = PendingIntent.getService(this, 3, switchIntent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        return NotificationCompat.Builder(this, NOTIF_CHANNEL)
            .setSmallIcon(R.drawable.ic_notif)
            .setContentTitle(title)
            .setContentText(text)
            .setContentIntent(openPending)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setSilent(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .addAction(0, "⚡ Đổi node", switchPending)
            .addAction(0, "Ngắt kết nối", stopPending)
            .build()
    }

    private fun updateNotification(title: String, text: String) {
        try {
            val mgr = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            mgr.notify(NOTIF_ID, buildNotification(title, text))
        } catch (_: Throwable) {
        }
    }

    private fun startForegroundCompat(notification: Notification) {
        if (Build.VERSION.SDK_INT >= 34) {
            startForeground(NOTIF_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } else {
            startForeground(NOTIF_ID, notification)
        }
    }
}

class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        SharedStore.init(context)
        SmartAutoVpnWatcher.install(context)
        val cfg = SharedStore.loadConfig()
        if (cfg.smartAutoVpnMode != SmartAutoVpnMode.OFF || cfg.scheduleEnabled || cfg.wifiAutoOnSsids.isNotBlank()) {
            SmartAutoVpnWatcher.scheduleEvaluate(context, 1000L)
            return
        }
        if (!cfg.onDemandKeepAlive) return
        if (VpnService.prepare(context) == null) {
            SharedStore.appendLog("Tự kết nối lại sau khi khởi động máy")
            try { ProxyVpnService.start(context) } catch (_: Throwable) {}
        } else {
            SharedStore.appendLog("Chưa cấp quyền VPN — bỏ qua tự kết nối sau khởi động")
        }
    }
}

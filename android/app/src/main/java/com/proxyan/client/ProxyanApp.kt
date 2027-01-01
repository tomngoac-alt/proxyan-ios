package com.proxyan.client

import android.app.Application
import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.VpnService
import android.os.Handler
import android.os.Looper
import java.util.Locale

object SmartAutoVpnWatcher {
    private val handler = Handler(Looper.getMainLooper())
    @Volatile private var installed = false
    @Volatile private var manualOverrideUntilMs = 0L
    private var pendingEval: Runnable? = null

    fun markManualUserAction() {
        manualOverrideUntilMs = System.currentTimeMillis() + 12_000L
    }

    fun install(context: Context) {
        if (installed) return
        installed = true
        val app = context.applicationContext
        val cm = app.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager ?: return
        val req = NetworkRequest.Builder()
            .addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            .addCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN)
            .build()
        try {
            cm.registerNetworkCallback(req, object : ConnectivityManager.NetworkCallback() {
                override fun onAvailable(network: Network) {
                    scheduleEvaluate(app, 900L)
                }

                override fun onCapabilitiesChanged(network: Network, networkCapabilities: NetworkCapabilities) {
                    scheduleEvaluate(app, 900L)
                }

                override fun onLost(network: Network) {
                    scheduleEvaluate(app, 1200L)
                }
            })
        } catch (_: Throwable) {
        }
        // v5.6: periodic schedule check (30s) while process alive
        val tick = object : Runnable {
            override fun run() {
                evaluateNow(app)
                handler.postDelayed(this, 30_000L)
            }
        }
        handler.postDelayed(tick, 30_000L)
    }

    fun scheduleEvaluate(context: Context, delayMs: Long = 500L) {
        val app = context.applicationContext
        handler.post {
            pendingEval?.let { handler.removeCallbacks(it) }
            val r = Runnable { evaluateNow(app) }
            pendingEval = r
            handler.postDelayed(r, delayMs)
        }
    }

    fun evaluateNow(context: Context) {
        val app = context.applicationContext
        SharedStore.init(app)
        val cfg = SharedStore.loadConfig()
        val wifiAutoList = cfg.wifiAutoOnSsids
            .split(",", ";", "\n")
            .map { it.trim().lowercase(Locale.US) }
            .filter { it.isNotEmpty() }
            .toSet()
        if (cfg.smartAutoVpnMode == SmartAutoVpnMode.OFF && !cfg.scheduleEnabled && wifiAutoList.isEmpty()) return
        if (System.currentTimeMillis() < manualOverrideUntilMs) return

        val cm = app.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager ?: return
        var hasWifi = false
        var hasCellular = false
        var hasAnyPhysical = false
        try {
            for (n in cm.allNetworks) {
                val c = cm.getNetworkCapabilities(n) ?: continue
                if (!c.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) ||
                    !c.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN)) continue
                hasAnyPhysical = true
                if (c.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)) hasWifi = true
                if (c.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR)) hasCellular = true
            }
        } catch (_: Throwable) {
            return
        }
        if (!hasAnyPhysical) return

        val curSsid = if (hasWifi) NetworkDiagnostics.currentConnectedWifiSsid(app)?.lowercase(Locale.US) else null

        // v5.6: Wi-Fi Auto-On SSIDs (explicit allow-list of networks where VPN should auto-start)
        if (hasWifi && curSsid != null && wifiAutoList.contains(curSsid)) {
            if (!VpnManager.isActiveOrBusy() && VpnService.prepare(app) == null) {
                SharedStore.appendLog("📶 Wi-Fi Auto-On: Vào Wi-Fi ($curSsid) → Tự bật VPN")
                try { ProxyVpnService.start(app, restart = false) } catch (_: Throwable) {}
            }
            return
        }

        // v5.6: Schedule window auto on/off (supports overnight windows)
        if (cfg.scheduleEnabled) {
            val active = NetworkDiagnostics.isCurrentScheduleActive(cfg.scheduleStartMinute, cfg.scheduleEndMinute)
            if (active) {
                if (!VpnManager.isActiveOrBusy() && VpnService.prepare(app) == null) {
                    SharedStore.appendLog("⏰ Đến khung giờ hẹn → Tự bật VPN")
                    try { ProxyVpnService.start(app, restart = false) } catch (_: Throwable) {}
                }
            } else {
                if (VpnManager.status == VpnStatus.CONNECTED || VpnManager.status == VpnStatus.CONNECTING) {
                    SharedStore.appendLog("⏰ Ngoài khung giờ hẹn → Tự tắt VPN")
                    try { ProxyVpnService.stop(app, "Hết khung giờ hẹn (Schedule)") } catch (_: Throwable) {}
                }
            }
            return
        }

        if (cfg.smartAutoVpnMode == SmartAutoVpnMode.OFF) return

        val shouldConnect: Boolean
        val reasonLog: String
        when (cfg.smartAutoVpnMode) {
            SmartAutoVpnMode.CELLULAR_ONLY -> {
                if (hasWifi) {
                    shouldConnect = false
                    reasonLog = "📶 Smart Auto-VPN: Đang dùng Wi-Fi → Tự tạm tắt VPN"
                } else if (hasCellular) {
                    shouldConnect = true
                    reasonLog = "📱 Smart Auto-VPN: Đang dùng 4G/5G → Tự bật VPN"
                } else {
                    return
                }
            }
            SmartAutoVpnMode.EXCEPT_TRUSTED_WIFI -> {
                val trusted = cfg.trustedWifiSsids
                    .split(",", ";", "\n")
                    .map { it.trim().lowercase(Locale.US) }
                    .filter { it.isNotEmpty() }
                    .toSet()
                if (hasWifi && curSsid != null && trusted.contains(curSsid)) {
                    shouldConnect = false
                    reasonLog = "🏠 Smart Auto-VPN: Vào Wi-Fi tin cậy ($curSsid) → Tự tắt VPN"
                } else {
                    shouldConnect = true
                    reasonLog = "🛡 Smart Auto-VPN: Mạng ngoài / 4G → Tự bật VPN"
                }
            }
            SmartAutoVpnMode.OFF -> return
        }

        if (shouldConnect) {
            if (!VpnManager.isActiveOrBusy() && VpnService.prepare(app) == null) {
                SharedStore.appendLog(reasonLog)
                try { ProxyVpnService.start(app, restart = false) } catch (_: Throwable) {}
            }
        } else {
            if (VpnManager.status == VpnStatus.CONNECTED || VpnManager.status == VpnStatus.CONNECTING) {
                SharedStore.appendLog(reasonLog)
                try { ProxyVpnService.stop(app, reasonLog) } catch (_: Throwable) {}
            }
        }
    }
}

class ProxyanApp : Application() {
    override fun onCreate() {
        super.onCreate()
        SharedStore.init(this)
        try {
            XrayBridge.configureLowMemory()
        } catch (_: Throwable) {
        }
        SmartAutoVpnWatcher.install(this)
    }
}

package com.proxyan.client

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.VpnService
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.os.Process
import android.net.TrafficStats
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import java.net.Socket
import java.util.concurrent.CopyOnWriteArraySet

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

        fun stop(context: Context) {
            val inst = activeInstance
            if (inst != null) {
                inst.handler.post { inst.stopVpnInternal("Người dùng tắt VPN") }
            } else {
                VpnManager.status = VpnStatus.DISCONNECTED
                VpnManager.activeConfigSnapshot = null
                VpnManager.notifyChanged()
            }
        }
    }

    private val handler = Handler(Looper.getMainLooper())
    @Volatile private var tunInterface: ParcelFileDescriptor? = null
    @Volatile private var generation: Int = 0
    @Volatile private var connectedGeneration: Int = -1
    private var telemetryRunnable: Runnable? = null
    private var prevTx: Long = -1L
    private var prevRx: Long = -1L

    override fun onCreate() {
        super.onCreate()
        SharedStore.init(this)
        activeInstance = this
        createNotificationChannel()
        XrayBridge.installDialerController { fd -> this.protect(fd) }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val action = intent?.action ?: ACTION_START
        if (action == ACTION_STOP) {
            stopVpnInternal("Người dùng tắt VPN")
            return START_NOT_STICKY
        }

        startForegroundCompat(buildNotification("Đang kết nối VPN..."))
        VpnManager.status = VpnStatus.CONNECTING
        VpnManager.lastError = null
        VpnManager.notifyChanged()

        val myGen = ++generation
        stopTelemetry()
        Thread {
            startVpnWorker(myGen)
        }.start()
        return START_STICKY
    }

    private fun startVpnWorker(myGen: Int) {
        try {
            try { XrayBridge.stopXray() } catch (_: Throwable) {}
            closeTun()

            if (myGen != generation) return
            val cfg = SharedStore.loadConfig()
            SharedStore.appendLog("Đang khởi động ${cfg.protocolType.badge} ${cfg.host}:${cfg.port}")

            val xrayJson = XrayBridge.buildXrayConfig(cfg, tunMode = true).getOrElse { e ->
                failVpn(myGen, e.localizedMessage ?: "Lỗi tạo cấu hình Xray")
                return
            }

            if (myGen != generation) return
            val builder = Builder()
                .setSession("Proxyan Client")
                .setMtu(cfg.mtu.coerceIn(1280, 9000))
                .addAddress("10.10.10.2", 30)
                .addAddress("fd00::1", 126)
                .addRoute("0.0.0.0", 0)
                .addRoute("::", 0)
                .addDnsServer("1.1.1.1")
                .addDnsServer("8.8.8.8")
            if (Build.VERSION.SDK_INT >= 29) {
                try { builder.setMetered(false) } catch (_: Throwable) {}
            }
            val pfd = try { builder.establish() } catch (_: Throwable) { null }
            if (pfd == null) {
                failVpn(myGen, "Không tạo được giao diện VPN (hãy mở app cấp lại quyền VPN)")
                return
            }
            tunInterface = pfd
            XrayBridge.setTunFd(pfd.fd)

            val spoofTag = when {
                cfg.enableSpoofSni && cfg.spoofSni.trim().isNotEmpty() -> "+Spoof:${cfg.spoofSni.trim()}"
                cfg.autoSpoofSni -> "+AutoSpoof"
                else -> ""
            }
            val fragTag = if (cfg.enableTlsFragment) "+Frag(${cfg.fragmentPackets}:${cfg.fragmentLength})" else ""
            SharedStore.appendLog("Cấu hình TUN/Xray ${listOf(spoofTag, fragTag).filter { it.isNotEmpty() }.joinToString(" ")}")

            if (myGen != generation) {
                closeTun()
                return
            }
            val err = XrayBridge.runXray(xrayJson)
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
                prevTx = -1L
                prevRx = -1L
                updateNotification("Đã kết nối • ${cfg.host}:${cfg.port}")
                SharedStore.appendLog("✓ Đã kết nối ${cfg.protocolType.badge} ${cfg.host}:${cfg.port}")
                VpnManager.notifyChanged()
                startTelemetry()
            }
        } catch (t: Throwable) {
            failVpn(myGen, t.localizedMessage ?: "Lỗi không xác định khi kết nối VPN")
        }
    }

    private fun failVpn(myGen: Int, message: String) {
        if (myGen != generation) return
        handler.post {
            if (myGen != generation) return@post
            VpnManager.status = VpnStatus.ERROR
            VpnManager.lastError = message
            VpnManager.lastDisconnectReason = message
            VpnManager.activeConfigSnapshot = null
            SharedStore.appendLog("✗ Lỗi VPN: $message")
            VpnManager.notifyChanged()
            try { stopForeground(true) } catch (_: Throwable) {}
            stopSelf()
        }
    }

    private fun stopVpnInternal(reason: String? = null) {
        generation++
        connectedGeneration = -1
        stopTelemetry()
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
        VpnManager.notifyChanged()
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
        try { XrayBridge.stopXray() } catch (_: Throwable) {}
        closeTun()
        if (activeInstance === this) activeInstance = null
        if (VpnManager.status == VpnStatus.CONNECTED || VpnManager.status == VpnStatus.CONNECTING) {
            VpnManager.status = VpnStatus.DISCONNECTED
            VpnManager.activeConfigSnapshot = null
            VpnManager.notifyChanged()
        }
        super.onDestroy()
    }

    private fun startTelemetry() {
        stopTelemetry()
        val r = object : Runnable {
            override fun run() {
                if (VpnManager.status != VpnStatus.CONNECTED) return
                val uid = Process.myUid()
                val tx = TrafficStats.getUidTxBytes(uid)
                val rx = TrafficStats.getUidRxBytes(uid)
                if (prevTx >= 0 && tx >= prevTx && rx >= prevRx) {
                    val du = tx - prevTx
                    val dd = rx - prevRx
                    if (du > 0 || dd > 0) {
                        VpnManager.sessionUp += du
                        VpnManager.sessionDown += dd
                        SharedStore.addLifetimeTraffic(du, dd)
                    }
                }
                prevTx = tx
                prevRx = rx
                VpnManager.notifyChanged()
                handler.postDelayed(this, 1000L)
            }
        }
        telemetryRunnable = r
        handler.postDelayed(r, 1000L)
    }

    private fun stopTelemetry() {
        telemetryRunnable?.let { handler.removeCallbacks(it) }
        telemetryRunnable = null
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= 26) {
            val mgr = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (mgr.getNotificationChannel(NOTIF_CHANNEL) == null) {
                val ch = NotificationChannel(NOTIF_CHANNEL, "Proxyan VPN", NotificationManager.IMPORTANCE_LOW).apply {
                    description = "Trạng thái kết nối VPN Proxyan"
                    setShowBadge(false)
                }
                mgr.createNotificationChannel(ch)
            }
        }
    }

    private fun buildNotification(text: String): Notification {
        val openIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val openPending = PendingIntent.getActivity(this, 1, openIntent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val stopIntent = Intent(this, ProxyVpnService::class.java).setAction(ACTION_STOP)
        val stopPending = PendingIntent.getService(this, 2, stopIntent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        return NotificationCompat.Builder(this, NOTIF_CHANNEL)
            .setSmallIcon(R.drawable.ic_notif)
            .setContentTitle("Proxyan Client")
            .setContentText(text)
            .setContentIntent(openPending)
            .setOngoing(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .addAction(0, "Ngắt kết nối", stopPending)
            .build()
    }

    private fun updateNotification(text: String) {
        try {
            val mgr = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            mgr.notify(NOTIF_ID, buildNotification(text))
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
        val cfg = SharedStore.loadConfig()
        if (!cfg.onDemandKeepAlive) return
        if (VpnService.prepare(context) == null) {
            SharedStore.appendLog("Tự kết nối lại sau khi khởi động máy")
            try { ProxyVpnService.start(context) } catch (_: Throwable) {}
        } else {
            SharedStore.appendLog("Chưa cấp quyền VPN — bỏ qua tự kết nối sau khởi động")
        }
    }
}

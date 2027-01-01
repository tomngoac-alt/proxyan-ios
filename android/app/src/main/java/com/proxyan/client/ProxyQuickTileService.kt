package com.proxyan.client

import android.annotation.SuppressLint
import android.app.PendingIntent
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.VpnService
import android.os.Build
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService

class ProxyQuickTileService : TileService() {
    companion object {
        fun requestSync(context: Context) {
            try {
                val app = context.applicationContext
                requestListeningState(app, ComponentName(app, ProxyQuickTileService::class.java))
            } catch (_: Throwable) {
            }
        }
    }

    private val vpnListener: () -> Unit = {
        syncTileState()
    }

    override fun onStartListening() {
        super.onStartListening()
        SharedStore.init(applicationContext)
        VpnManager.addListener(vpnListener)
        syncTileState()
    }

    override fun onStopListening() {
        VpnManager.removeListener(vpnListener)
        super.onStopListening()
    }

    override fun onClick() {
        super.onClick()
        val action = Runnable {
            SharedStore.init(applicationContext)
            if (VpnManager.isActiveOrBusy()) {
                ProxyVpnService.stop(applicationContext)
                syncTileState()
            } else {
                val prep = try { VpnService.prepare(applicationContext) } catch (_: Throwable) { null }
                if (prep == null) {
                    try {
                        ProxyVpnService.start(applicationContext, restart = false)
                    } catch (_: Throwable) {
                        launchAppForConnect()
                    }
                    syncTileState()
                } else {
                    launchAppForConnect()
                }
            }
        }
        if (isLocked) {
            unlockAndRun(action)
        } else {
            action.run()
        }
    }

    @SuppressLint("StartActivityAndCollapseDeprecated")
    private fun launchAppForConnect() {
        try {
            val intent = Intent(applicationContext, MainActivity::class.java).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                putExtra("tile_auto_connect", true)
            }
            if (Build.VERSION.SDK_INT >= 34) {
                val pi = PendingIntent.getActivity(
                    applicationContext,
                    1077,
                    intent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
                startActivityAndCollapse(pi)
            } else {
                @Suppress("DEPRECATION")
                startActivityAndCollapse(intent)
            }
        } catch (_: Throwable) {
        }
    }

    private fun syncTileState() {
        val tile = qsTile ?: return
        val cfg = try { SharedStore.loadConfig() } catch (_: Throwable) { ProxyConfigModel() }
        val st = VpnManager.status
        val active = (st == VpnStatus.CONNECTED || st == VpnStatus.CONNECTING)
        tile.state = if (active) Tile.STATE_ACTIVE else Tile.STATE_INACTIVE
        tile.label = if (st == VpnStatus.CONNECTED && cfg.enableLanShare) "Proxyan +Hotspot" else "Proxyan VPN"
        if (Build.VERSION.SDK_INT >= 29) {
            tile.subtitle = when (st) {
                VpnStatus.CONNECTED -> "${cfg.protocolType.badge} • ${cfg.host}"
                VpnStatus.CONNECTING -> "Đang kết nối..."
                VpnStatus.DISCONNECTING -> "Đang ngắt..."
                else -> "Chạm để bật"
            }
        }
        try {
            tile.updateTile()
        } catch (_: Throwable) {
        }
    }
}

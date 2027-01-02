package com.proxyan.client

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.VpnService
import android.widget.RemoteViews

class ProxyanWidgetProvider : AppWidgetProvider() {
    companion object {
        const val ACTION_TOGGLE = "com.proxyan.client.WIDGET_TOGGLE"

        fun requestUpdate(context: Context) {
            try {
                val app = context.applicationContext
                val mgr = AppWidgetManager.getInstance(app)
                val ids = mgr.getAppWidgetIds(ComponentName(app, ProxyanWidgetProvider::class.java))
                if (ids != null && ids.isNotEmpty()) {
                    val i = Intent(app, ProxyanWidgetProvider::class.java).apply {
                        action = AppWidgetManager.ACTION_APPWIDGET_UPDATE
                        putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, ids)
                    }
                    app.sendBroadcast(i)
                }
            } catch (_: Throwable) {}
        }
    }

    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        SharedStore.init(context)
        val cfg = SharedStore.loadConfig()
        val connected = VpnManager.status == VpnStatus.CONNECTED
        val statusText = when (VpnManager.status) {
            VpnStatus.CONNECTED -> "● ĐÃ KẾT NỐI (${cfg.protocolType.badge})"
            VpnStatus.CONNECTING -> "⏳ Đang kết nối..."
            VpnStatus.ERROR -> "✕ Lỗi kết nối"
            else -> "○ Chưa kết nối"
        }
        val trafficText = "Phiên: ${SharedStore.formatBytes(VpnManager.sessionUp + VpnManager.sessionDown)} • ${cfg.routingMode.shortLabel}"

        for (id in appWidgetIds) {
            val rv = RemoteViews(context.packageName, R.layout.widget_proxyan)
            rv.setTextViewText(R.id.widget_status, statusText)
            rv.setTextViewText(R.id.widget_server, "${cfg.host}:${cfg.port}")
            rv.setTextViewText(R.id.widget_traffic, trafficText)
            rv.setTextViewText(R.id.widget_toggle_btn, if (connected) "Ngắt VPN" else "Bật VPN")

            val toggleIntent = Intent(context, ProxyanWidgetProvider::class.java).setAction(ACTION_TOGGLE)
            val togglePi = PendingIntent.getBroadcast(context, 41, toggleIntent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
            rv.setOnClickPendingIntent(R.id.widget_toggle_btn, togglePi)

            val openIntent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
            }
            val openPi = PendingIntent.getActivity(context, 42, openIntent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
            rv.setOnClickPendingIntent(R.id.widget_root, openPi)

            appWidgetManager.updateAppWidget(id, rv)
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        if (intent.action == ACTION_TOGGLE) {
            SharedStore.init(context)
            SmartAutoVpnWatcher.markManualUserAction()
            if (VpnManager.status == VpnStatus.CONNECTED || VpnManager.status == VpnStatus.CONNECTING) {
                ProxyVpnService.stop(context)
            } else if (VpnService.prepare(context) == null) {
                ProxyVpnService.start(context, restart = false)
            } else {
                val i = Intent(context, MainActivity::class.java).apply {
                    flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
                    putExtra("tile_auto_connect", true)
                }
                context.startActivity(i)
            }
            requestUpdate(context)
        }
    }
}

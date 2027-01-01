package com.proxyan.client

import android.content.Context
import android.graphics.Typeface
import android.util.TypedValue
import android.view.Gravity
import android.view.ViewGroup
import android.widget.LinearLayout
import android.widget.TextView

object ScrollMemory {
    var home = 0
    var routing = 0
    var settings = 0
}

object UiX {
    fun badgeColor(proto: ProxyProtocol): Int = when (proto) {
        ProxyProtocol.VLESS -> 0xFF2563EB.toInt()
        ProxyProtocol.VMESS -> 0xFF7C3AED.toInt()
        ProxyProtocol.TROJAN -> 0xFFDC2626.toInt()
        ProxyProtocol.SHADOWSOCKS -> 0xFF059669.toInt()
        ProxyProtocol.HYSTERIA2 -> 0xFF0891B2.toInt()
        ProxyProtocol.WIREGUARD -> 0xFFDB2777.toInt()
        ProxyProtocol.SOCKS5 -> 0xFF475569.toInt()
        ProxyProtocol.HTTP -> 0xFFB45309.toInt()
    }

    fun badge(ctx: Context, proto: ProxyProtocol): TextView {
        return TextView(ctx).apply {
            text = proto.badge
            gravity = Gravity.CENTER
            setTextColor(AppColors.TEXT_MAIN)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 9f)
            setTypeface(Typeface.MONOSPACE, Typeface.BOLD)
            background = Ui.roundedBg(ctx, badgeColor(proto), 6)
            setPadding(Ui.dp(ctx, 6), Ui.dp(ctx, 4), Ui.dp(ctx, 6), Ui.dp(ctx, 4))
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT)
        }
    }

    fun centerText(
        ctx: Context,
        value: String,
        sizeSp: Float,
        color: Int,
        bold: Boolean = false,
        mono: Boolean = false
    ): TextView {
        return Ui.text(ctx, value, sizeSp, color, bold, mono).apply { gravity = Gravity.CENTER }
    }
}

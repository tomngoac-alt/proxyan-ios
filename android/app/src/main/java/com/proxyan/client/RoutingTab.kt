package com.proxyan.client

import android.content.Context
import android.graphics.Typeface
import android.text.InputType
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.LinearLayout
import android.widget.TextView

private fun selectableRow(
    ctx: Context,
    title: String,
    subtitle: String?,
    selected: Boolean,
    onClick: () -> Unit
): LinearLayout {
    val box = LinearLayout(ctx).apply {
        orientation = LinearLayout.HORIZONTAL
        gravity = Gravity.CENTER_VERTICAL
        background = Ui.roundedBg(ctx, AppColors.PILL_DARK, 10, if (selected) AppColors.EMERALD else AppColors.BORDER_DARK, if (selected) 2 else 1)
        setPadding(Ui.dp(ctx, 10), Ui.dp(ctx, 9), Ui.dp(ctx, 10), Ui.dp(ctx, 9))
        isClickable = true
        setOnClickListener { onClick() }
        layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
            bottomMargin = Ui.dp(ctx, 6)
        }
    }
    val dot = TextView(ctx).apply {
        text = if (selected) "●" else "○"
        setTextColor(if (selected) AppColors.EMERALD else AppColors.TEXT_SUB)
        setTextSize(TypedValue.COMPLEX_UNIT_SP, 15f)
        setPadding(0, 0, Ui.dp(ctx, 8), 0)
    }
    box.addView(dot)
    val col = LinearLayout(ctx).apply { orientation = LinearLayout.VERTICAL }
    col.addView(Ui.text(ctx, title, 13f, AppColors.TEXT_MAIN, bold = true))
    if (!subtitle.isNullOrEmpty()) {
        col.addView(Ui.text(ctx, subtitle, 11f, AppColors.TEXT_SUB).apply {
            setPadding(0, Ui.dp(ctx, 2), 0, 0)
        })
    }
    box.addView(col, LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f))
    return box
}

private fun labelText(ctx: Context, value: String): TextView {
    return Ui.text(ctx, value, 11f, AppColors.TEXT_SUB, bold = true).apply {
        setPadding(0, Ui.dp(ctx, 9), 0, Ui.dp(ctx, 5))
    }
}

private fun toggleRowBlock(ctx: Context, title: String, subtitle: String?, checked: Boolean, onChange: (Boolean) -> Unit): LinearLayout {
    val row = Ui.toggleRow(ctx, title, subtitle, checked, onChange)
    (row.layoutParams as? LinearLayout.LayoutParams)?.topMargin = Ui.dp(ctx, 8)
    return row
}

fun MainActivity.buildRoutingTab(): View {
    val ctx = this
    val (scroll, root) = Ui.tabScroll(ctx)

    root.addView(Ui.text(ctx, "Quy tắc & Chống DPI", 20f, AppColors.TEXT_MAIN, bold = true).apply {
        setPadding(0, 0, 0, Ui.dp(ctx, 8))
    })

    // ==================== UNAPPLIED CHANGES BANNER ====================
    val banner = Ui.card(ctx, 12).apply {
        background = Ui.roundedBg(ctx, AppColors.CARD_DARK, 14, AppColors.EMERALD, 2)
        (layoutParams as? LinearLayout.LayoutParams)?.topMargin = 0
        visibility = View.GONE
    }
    val bRow = Ui.hRow(ctx)
    Ui.addRowItem(bRow, Ui.text(ctx, "Cấu hình đã thay đổi — bấm Áp dụng để kết nối lại với thiết lập mới.", 12f, AppColors.TEXT_MAIN, bold = true), 1f)
    bRow.addView(Ui.smallButton(ctx, "↻ Áp dụng ngay", AppColors.EMERALD, AppColors.TEXT_MAIN, 32) {
        restartVpnIfConnected()
    })
    banner.addView(bRow)
    root.addView(banner)

    fun updateBanner() {
        val snap = VpnManager.activeConfigSnapshot
        val show = VpnManager.status == VpnStatus.CONNECTED && snap != null && config.hasRoutingDiff(snap)
        banner.visibility = if (show) View.VISIBLE else View.GONE
    }
    updateBanner()
    liveUpdaters.add { updateBanner() }

    // ==================== 1. ROUTING MODE ====================
    val routeCard = Ui.card(ctx, 14)
    routeCard.addView(Ui.sectionTitle(ctx, "CHẾ ĐỘ ĐỊNH TUYẾN (SPLIT TUNNELING)"))
    routeCard.addView(View(ctx).apply { layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, Ui.dp(ctx, 8)) })
    for (mode in RoutingMode.values()) {
        routeCard.addView(selectableRow(ctx, mode.shortLabel, mode.detailLabel, config.routingMode == mode) {
            config.routingMode = mode
            saveConfigAndRefresh()
            SharedStore.saveConfig(config)
            rebuildCurrentTab()
        })
    }
    root.addView(routeCard)

    // ==================== 2. SPOOF SNI (MAGIC V2RAY) ====================
    val spoofCard = Ui.card(ctx, 14)
    spoofCard.addView(Ui.sectionTitle(ctx, "SNI GIẢ (SPOOF SNI — KIỂU MAGIC V2RAY)", AppColors.CYAN))

    spoofCard.addView(toggleRowBlock(
        ctx,
        "Tự động Spoof SNI",
        "Node TLS kết nối tới tên miền khác với SNI sẽ tự dùng tên miền đó làm SNI mồi và giữ xác minh cert gốc.",
        config.autoSpoofSni
    ) { v ->
        config.autoSpoofSni = v
        saveConfigAndRefresh()
        SharedStore.saveConfig(config)
    })

    spoofCard.addView(Ui.divider(ctx))

    spoofCard.addView(toggleRowBlock(
        ctx,
        "SNI giả tùy chỉnh (Spoof SNI / Bug Host 4G)",
        null,
        config.enableSpoofSni
    ) { enabled ->
        config.enableSpoofSni = enabled
        if (enabled && config.spoofSni.trim().isEmpty()) {
            config.spoofSni = if (!NetworkDiagnostics.isRawIPAddress(config.host) && config.host.contains(".")) {
                config.host
            } else {
                "www.speedtest.com"
            }
        }
        SharedStore.saveConfig(config)
        saveConfigAndRefresh()
        rebuildCurrentTab()
    })

    if (config.enableSpoofSni) {
        spoofCard.addView(labelText(ctx, "Tên miền giả (Spoof Domain):"))
        val spoofEt = Ui.editText(
            ctx,
            config.spoofSni,
            "www.speedtest.com hoặc m.tiktok.com",
            InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_URI
        ) { value ->
            config.spoofSni = value
            SharedStore.saveConfig(config)
            saveConfigAndRefresh()
        }
        spoofCard.addView(spoofEt)

        val presets = listOf(
            "Speedtest" to "www.speedtest.com",
            "TikTok" to "m.tiktok.com",
            "YouTube" to "m.youtube.com",
            "Zalo" to "zalo.me",
            "Liên Quân" to "dl.kgvn.garenanow.com",
            "Facebook" to "m.facebook.com"
        )
        val presetChips = presets.map { (label, domain) ->
            val active = XrayBridge.cleanDomainInput(config.spoofSni) == domain
            Ui.chip(ctx, label, active, AppColors.BLUE) {
                config.spoofSni = domain
                SharedStore.saveConfig(config)
                saveConfigAndRefresh()
                rebuildCurrentTab()
            }
        }
        spoofCard.addView(Ui.horizontalChips(ctx, presetChips).apply {
            (layoutParams as? LinearLayout.LayoutParams)?.topMargin = Ui.dp(ctx, 8)
        })

        spoofCard.addView(labelText(ctx, "Phương thức giả mạo trên Android:"))
        for (mode in SpoofSniMode.values()) {
            spoofCard.addView(selectableRow(ctx, mode.displayName, null, config.spoofMode == mode) {
                config.spoofMode = mode
                SharedStore.saveConfig(config)
                saveConfigAndRefresh()
                rebuildCurrentTab()
            })
        }

        spoofCard.addView(labelText(ctx, "Xác minh chứng chỉ theo tên (verifyPeerCertByName, tùy chọn):"))
        spoofCard.addView(Ui.editText(
            ctx,
            config.verifyPeerCertByName,
            "Để trống = tự động theo tên miền cert gốc của node",
            InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_URI
        ) { value ->
            config.verifyPeerCertByName = value
            SharedStore.saveConfig(config)
            saveConfigAndRefresh()
        })
    }

    spoofCard.addView(Ui.text(ctx, "Hỗ trợ tự nhận diện luôn các link xuất từ Magic V2Ray có gắn ?spoof=... hoặc ?fm=...", 10f, AppColors.TEXT_SUB).apply {
        setPadding(0, Ui.dp(ctx, 8), 0, 0)
    })
    root.addView(spoofCard)

    // ==================== 3. ANTI-DPI FRAGMENT ====================
    val fragCard = Ui.card(ctx, 14)
    fragCard.addView(Ui.sectionTitle(ctx, "PHÂN MẢNH FIREWALL (CHỐNG DPI / CHẶN — FINALMASK)", AppColors.EMERALD))

    fragCard.addView(toggleRowBlock(
        ctx,
        "Bật phân mảnh gói (Anti-DPI Fragment)",
        null,
        config.enableTlsFragment
    ) { enabled ->
        config.enableTlsFragment = enabled
        SharedStore.saveConfig(config)
        saveConfigAndRefresh()
        rebuildCurrentTab()
    })

    if (config.enableTlsFragment) {
        fragCard.addView(labelText(ctx, "Đối tượng gói phân mảnh (Packets):"))
        val pktRow = Ui.hRow(ctx)
        val pktOptions = listOf("tlshello" to "tlshello (Gói TLS SNI)", "1-3" to "1-3 (Luồng TCP đầu)")
        for ((pkt, label) in pktOptions) {
            val sel = config.fragmentPackets == pkt
            val btn = TextView(ctx).apply {
                text = label
                gravity = Gravity.CENTER
                setTextColor(AppColors.TEXT_MAIN)
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 11f)
                setTypeface(Typeface.MONOSPACE, Typeface.BOLD)
                background = Ui.roundedBg(ctx, if (sel) AppColors.EMERALD else AppColors.PILL_DARK, 8)
                setOnClickListener {
                    config.fragmentPackets = pkt
                    SharedStore.saveConfig(config)
                    saveConfigAndRefresh()
                    rebuildCurrentTab()
                }
            }
            if (pktOptions.indexOfFirst { it.first == pkt } == 0) {
                Ui.addRowItem(pktRow, btn, 1f)
                btn.layoutParams.height = Ui.dp(ctx, 36)
            } else {
                Ui.addRowItem(pktRow, btn, 1f, 8)
                btn.layoutParams.height = Ui.dp(ctx, 36)
            }
        }
        fragCard.addView(pktRow)

        fragCard.addView(labelText(ctx, "Độ dài phân mảnh (Length min-max, hỗ trợ nhiều bước):"))
        fragCard.addView(Ui.editText(
            ctx,
            config.fragmentLength,
            "50-100",
            InputType.TYPE_CLASS_TEXT
        ) { value ->
            config.fragmentLength = value
            SharedStore.saveConfig(config)
            saveConfigAndRefresh()
        })

        val fragPresets = listOf(
            Triple("Magic Chuẩn", "50-100", "10-20"),
            Triple("Cắt sâu SNI", "1-3, 10-20, 50-100", "10-20"),
            Triple("Nhẹ / Nhanh", "100-200", "5-10")
        )
        val fragChips = fragPresets.map { (label, len, delay) ->
            val active = config.fragmentLength == len
            Ui.chip(ctx, label, active, AppColors.EMERALD) {
                config.fragmentLength = len
                config.fragmentInterval = delay
                SharedStore.saveConfig(config)
                saveConfigAndRefresh()
                rebuildCurrentTab()
            }
        }
        fragCard.addView(Ui.horizontalChips(ctx, fragChips).apply {
            (layoutParams as? LinearLayout.LayoutParams)?.topMargin = Ui.dp(ctx, 8)
        })

        val delaySplitRow = Ui.hRow(ctx).apply { setPadding(0, Ui.dp(ctx, 9), 0, 0) }
        val delayCol = LinearLayout(ctx).apply { orientation = LinearLayout.VERTICAL }
        delayCol.addView(Ui.text(ctx, "Độ trễ (ms):", 11f, AppColors.TEXT_SUB, bold = true))
        delayCol.addView(Ui.editText(ctx, config.fragmentInterval, "10-20", InputType.TYPE_CLASS_TEXT) { value ->
            config.fragmentInterval = value
            SharedStore.saveConfig(config)
            saveConfigAndRefresh()
        }.apply { (layoutParams as? LinearLayout.LayoutParams)?.topMargin = Ui.dp(ctx, 4) })
        Ui.addRowItem(delaySplitRow, delayCol, 1f)

        val maxSplitCol = LinearLayout(ctx).apply { orientation = LinearLayout.VERTICAL }
        maxSplitCol.addView(Ui.text(ctx, "Số mảnh tối đa:", 11f, AppColors.TEXT_SUB, bold = true))
        maxSplitCol.addView(Ui.editText(ctx, config.fragmentMaxSplit, "Trống = tự do", InputType.TYPE_CLASS_TEXT) { value ->
            config.fragmentMaxSplit = value
            SharedStore.saveConfig(config)
            saveConfigAndRefresh()
        }.apply { (layoutParams as? LinearLayout.LayoutParams)?.topMargin = Ui.dp(ctx, 4) })
        Ui.addRowItem(delaySplitRow, maxSplitCol, 1f, 10)
        fragCard.addView(delaySplitRow)

        fragCard.addView(Ui.text(ctx, "Mẹo: bật Spoof SNI (chuẩn chống DPI) không cần Fragment vẫn tự tách TLS record; bật Fragment khi bị chặn mạnh.", 10f, AppColors.TEXT_SUB).apply {
            setPadding(0, Ui.dp(ctx, 8), 0, 0)
        })
    }
    root.addView(fragCard)

    // ==================== 4. TUNNEL OPTIONS ====================
    val tunCard = Ui.card(ctx, 14)
    tunCard.addView(Ui.sectionTitle(ctx, "CHẾ ĐỘ ĐƯỜNG HẦM (TUNNEL)"))
    tunCard.addView(toggleRowBlock(ctx, "Chuyển tiếp UDP (Game / DNS / QUIC)", null, config.enableUdp) { v ->
        config.enableUdp = v
        SharedStore.saveConfig(config)
        saveConfigAndRefresh()
    })
    tunCard.addView(toggleRowBlock(ctx, "Bỏ qua mạng LAN nội bộ (Chống loop Hotspot)", null, config.bypassLan) { v ->
        config.bypassLan = v
        SharedStore.saveConfig(config)
        saveConfigAndRefresh()
    })
    tunCard.addView(toggleRowBlock(ctx, "Chặn quảng cáo & tracker (AdBlock Quốc tế + VN)", null, config.blockAds) { v ->
        config.blockAds = v
        SharedStore.saveConfig(config)
        saveConfigAndRefresh()
    })
    tunCard.addView(toggleRowBlock(ctx, "Tự kết nối lại sau khi khởi động máy / khóa máy", null, config.onDemandKeepAlive) { v ->
        config.onDemandKeepAlive = v
        SharedStore.saveConfig(config)
        saveConfigAndRefresh()
    })
    tunCard.addView(toggleRowBlock(
        ctx,
        "Tự đổi sang máy chủ dự phòng khi mất mạng (Auto-Failover)",
        "Tự kiểm tra ngầm mỗi 25s, nếu đứt 3 lần liên tiếp sẽ tự chọn máy chủ sống nhanh nhất (ưu tiên node đã Ghim ★).",
        config.autoFailover
    ) { v ->
        config.autoFailover = v
        SharedStore.saveConfig(config)
        saveConfigAndRefresh()
    })
    root.addView(tunCard)

    // ==================== 4B. HOTSPOT / LAN PROXY SHARE (2-IN-1 v5.4) ====================
    val shareCard = Ui.card(ctx, 14)
    shareCard.addView(Ui.sectionTitle(ctx, "📡 TRẠM PHÁT VPN QUA HOTSPOT / WI-FI LAN (2 TRONG 1)", AppColors.EMERALD))
    shareCard.addView(toggleRowBlock(
        ctx,
        "Mở cổng SOCKS5 & HTTP trên LAN / Hotspot (0.0.0.0)",
        "Cho phép iPhone, Laptop hoặc máy khác kết nối Hotspot của máy này sử dụng luôn đường truyền VPN + Spoof SNI + Fragment.",
        config.enableLanShare
    ) { v ->
        config.enableLanShare = v
        SharedStore.saveConfig(config)
        saveConfigAndRefresh()
        rebuildCurrentTab()
    })
    if (config.enableLanShare) {
        val portRow = Ui.hRow(ctx).apply { setPadding(0, Ui.dp(ctx, 8), 0, 0) }
        val sCol = LinearLayout(ctx).apply { orientation = LinearLayout.VERTICAL }
        sCol.addView(Ui.text(ctx, "Cổng SOCKS5 (1024-65535):", 11f, AppColors.TEXT_SUB, bold = true))
        sCol.addView(Ui.editText(ctx, config.lanShareSocksPort.toString(), "1080", InputType.TYPE_CLASS_NUMBER) { v ->
            v.trim().toIntOrNull()?.let { p ->
                if (p in 1024..65535) {
                    config.lanShareSocksPort = p
                    SharedStore.saveConfig(config)
                    saveConfigAndRefresh()
                }
            }
        }.apply { (layoutParams as? LinearLayout.LayoutParams)?.topMargin = Ui.dp(ctx, 4) })
        Ui.addRowItem(portRow, sCol, 1f)

        val hCol = LinearLayout(ctx).apply { orientation = LinearLayout.VERTICAL }
        hCol.addView(Ui.text(ctx, "Cổng HTTP (1024-65535):", 11f, AppColors.TEXT_SUB, bold = true))
        hCol.addView(Ui.editText(ctx, config.lanShareHttpPort.toString(), "8080", InputType.TYPE_CLASS_NUMBER) { v ->
            v.trim().toIntOrNull()?.let { p ->
                if (p in 1024..65535) {
                    config.lanShareHttpPort = p
                    SharedStore.saveConfig(config)
                    saveConfigAndRefresh()
                }
            }
        }.apply { (layoutParams as? LinearLayout.LayoutParams)?.topMargin = Ui.dp(ctx, 4) })
        Ui.addRowItem(portRow, hCol, 1f, 10)
        shareCard.addView(portRow)

        val ips = NetworkDiagnostics.detectShareableLanIps(ctx)
        val mainIp = ips.firstOrNull()?.second ?: "192.168.43.1"
        val summary = if (ips.isEmpty()) {
            "Chưa bật Hotspot/Wi-Fi — mặc định Hotspot Android thường là 192.168.43.1"
        } else {
            ips.joinToString("\n") { (lbl, ip) -> "• $lbl: socks5://$ip:${config.lanShareSocksPort} | http://$ip:${config.lanShareHttpPort}" }
        }
        shareCard.addView(Ui.text(ctx, summary, 11f, AppColors.CYAN, mono = true).apply {
            setPadding(0, Ui.dp(ctx, 8), 0, 0)
        })
        val qrRow = Ui.hRow(ctx).apply { setPadding(0, Ui.dp(ctx, 8), 0, 0) }
        Ui.addRowItem(qrRow, Ui.actionButton(ctx, "📷 Hiện QR SOCKS5 cho iPhone", AppColors.EMERALD, heightDp = 36, textSizeSp = 11.5f) {
            showHotspotShareQrDialog(mainIp, isHttp = false)
        }, 1f)
        Ui.addRowItem(qrRow, Ui.actionButton(ctx, "📷 Hiện QR HTTP", AppColors.BLUE, heightDp = 36, textSizeSp = 11.5f) {
            showHotspotShareQrDialog(mainIp, isHttp = true)
        }, 0.85f, 8)
        shareCard.addView(qrRow)
    }
    root.addView(shareCard)

    // ==================== 5. CUSTOM BLOCKED DOMAINS ====================
    val blockCard = Ui.card(ctx, 14)
    val blockHead = Ui.hRow(ctx)
    Ui.addRowItem(blockHead, Ui.sectionTitle(ctx, "TÊN MIỀN TỰ CHẶN THÊM (BLOCKLIST)"), 1f)
    blockHead.addView(Ui.smallButton(ctx, "+ Chặn cập nhật iOS/Android", AppColors.PILL_DARK, AppColors.AMBER, 28) {
        val extras = XrayBridge.iosAndroidUpdateBlockDomains.split(",").map { it.trim() }.filter { it.isNotEmpty() }
        val existing = config.blockedDomains.split(",", ";", "\n").map { it.trim() }.filter { it.isNotEmpty() }.toMutableList()
        for (d in extras) {
            if (!existing.contains(d)) existing.add(d)
        }
        config.blockedDomains = existing.joinToString(", ")
        SharedStore.saveConfig(config)
        saveConfigAndRefresh()
        rebuildCurrentTab()
    })
    blockCard.addView(blockHead)
    blockCard.addView(Ui.editText(
        ctx,
        config.blockedDomains,
        "vd: ads.example.com, mesu.apple.com",
        InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_URI
    ) { value ->
        config.blockedDomains = value
        SharedStore.saveConfig(config)
        saveConfigAndRefresh()
    }.apply { (layoutParams as? LinearLayout.LayoutParams)?.topMargin = Ui.dp(ctx, 8) })
    root.addView(blockCard)

    // ==================== 6. DNS ====================
    val dnsCard = Ui.card(ctx, 14)
    dnsCard.addView(Ui.sectionTitle(ctx, "MÁY CHỦ DNS (Xray tự động bọc DoH qua proxy)"))
    dnsCard.addView(Ui.editText(
        ctx,
        config.dnsServer,
        "1.1.1.1, 8.8.8.8",
        InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_URI
    ) { value ->
        config.dnsServer = value
        SharedStore.saveConfig(config)
        saveConfigAndRefresh()
    }.apply { (layoutParams as? LinearLayout.LayoutParams)?.topMargin = Ui.dp(ctx, 8) })

    val dnsRow = Ui.hRow(ctx).apply { setPadding(0, Ui.dp(ctx, 8), 0, 0) }
    val dnsChips = listOf(
        "Cloudflare" to "1.1.1.1, 1.0.0.1",
        "Google" to "8.8.8.8, 8.8.4.4",
        "Quad9" to "9.9.9.9"
    )
    dnsChips.forEachIndexed { idx, (label, servers) ->
        val btn = TextView(ctx).apply {
            text = label
            gravity = Gravity.CENTER
            setTextColor(AppColors.TEXT_MAIN)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 11f)
            setTypeface(Typeface.DEFAULT, Typeface.BOLD)
            background = Ui.roundedBg(ctx, if (config.dnsServer == servers) AppColors.BLUE else AppColors.PILL_DARK, 8)
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, Ui.dp(ctx, 34))
            isClickable = true
            setOnClickListener {
                config.dnsServer = servers
                SharedStore.saveConfig(config)
                saveConfigAndRefresh()
                rebuildCurrentTab()
            }
        }
        Ui.addRowItem(dnsRow, btn, 1f, if (idx == 0) 0 else 8)
    }
    dnsCard.addView(dnsRow)
    root.addView(dnsCard)

    // ==================== 7. MTU ====================
    val mtuCard = Ui.card(ctx, 14)
    mtuCard.addView(Ui.sectionTitle(ctx, "KÍCH THƯỚC GÓI MTU (MẶC ĐỊNH: 1500)"))
    val mtuRow = Ui.hRow(ctx).apply { setPadding(0, Ui.dp(ctx, 8), 0, 0) }
    val mtuVals = listOf(1280, 1350, 1400, 1500)
    mtuVals.forEachIndexed { idx, valMtu ->
        val btn = TextView(ctx).apply {
            text = valMtu.toString()
            gravity = Gravity.CENTER
            setTextColor(AppColors.TEXT_MAIN)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f)
            setTypeface(Typeface.MONOSPACE, Typeface.BOLD)
            background = Ui.roundedBg(ctx, if (config.mtu == valMtu) AppColors.BLUE else AppColors.PILL_DARK, 8)
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, Ui.dp(ctx, 36))
            isClickable = true
            setOnClickListener {
                config.mtu = valMtu
                SharedStore.saveConfig(config)
                saveConfigAndRefresh()
                rebuildCurrentTab()
            }
        }
        Ui.addRowItem(mtuRow, btn, 1f, if (idx == 0) 0 else 6)
    }
    mtuCard.addView(mtuRow)
    root.addView(mtuCard)

    // ==================== 8. CUSTOM BYPASS DOMAINS ====================
    val bypassCard = Ui.card(ctx, 14)
    bypassCard.addView(Ui.sectionTitle(ctx, "TÊN MIỀN BỎ QUA TÙY CHỈNH (XRAY & HTTP)"))
    bypassCard.addView(Ui.editText(
        ctx,
        config.bypassDomains,
        "captive.apple.com, *.local",
        InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_URI
    ) { value ->
        config.bypassDomains = value
        SharedStore.saveConfig(config)
        saveConfigAndRefresh()
    }.apply { (layoutParams as? LinearLayout.LayoutParams)?.topMargin = Ui.dp(ctx, 8) })
    root.addView(bypassCard)

    // ==================== APPLY / RESET BUTTONS ====================
    val applyBtn = Ui.actionButton(ctx, "↻ Áp dụng & Kết nối lại", AppColors.EMERALD, heightDp = 44, textSizeSp = 13f, radiusDp = 11) {
        restartVpnIfConnected()
    }
    (applyBtn.layoutParams as? LinearLayout.LayoutParams)?.topMargin = Ui.dp(ctx, 14)
    root.addView(applyBtn)

    val resetBtn = Ui.actionButton(ctx, "♻️ Xóa cache DNS & Reset kết nối", AppColors.PILL_DARK, AppColors.CYAN, heightDp = 42, textSizeSp = 13f, radiusDp = 11) {
        resetConnections()
    }
    (resetBtn.layoutParams as? LinearLayout.LayoutParams)?.topMargin = Ui.dp(ctx, 8)
    root.addView(resetBtn)

    scroll.setOnScrollChangeListener { _, _, scrollY, _, _ -> ScrollMemory.routing = scrollY }
    scroll.post { scroll.scrollTo(0, ScrollMemory.routing) }
    return scroll
}

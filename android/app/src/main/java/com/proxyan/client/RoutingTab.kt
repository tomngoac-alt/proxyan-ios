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

    // ==================== 0. 1-TAP RULE PRESETS (v5.7) ====================
    val presetCard = Ui.card(ctx, 14)
    presetCard.addView(Ui.sectionTitle(ctx, "⚡ PRESET QUY TẮC 1 CHẠM (v5.7)", AppColors.CYAN))
    presetCard.addView(View(ctx).apply { layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, Ui.dp(ctx, 8)) })
    val allPresets = RulePreset.values()
    for (rowIdx in allPresets.indices step 2) {
        val row = Ui.hRow(ctx).apply { setPadding(0, 0, 0, Ui.dp(ctx, 6)) }
        for (colOffset in 0..1) {
            val idx = rowIdx + colOffset
            if (idx >= allPresets.size) break
            val preset = allPresets[idx]
            val box = LinearLayout(ctx).apply {
                orientation = LinearLayout.VERTICAL
                background = Ui.roundedBg(ctx, AppColors.PILL_DARK, 10, AppColors.BORDER_DARK, 1)
                setPadding(Ui.dp(ctx, 9), Ui.dp(ctx, 8), Ui.dp(ctx, 9), Ui.dp(ctx, 8))
                isClickable = true
                setOnClickListener {
                    preset.applyTo(config)
                    SharedStore.saveConfig(config)
                    saveConfigAndRefresh()
                    VpnManager.infoBanner = "✓ Đã áp Preset: ${preset.title}"
                    rebuildCurrentTab()
                }
            }
            box.addView(Ui.text(ctx, preset.title, 12f, AppColors.TEXT_MAIN, bold = true))
            box.addView(Ui.text(ctx, preset.subtitle, 9.5f, AppColors.TEXT_SUB).apply { setPadding(0, Ui.dp(ctx, 3), 0, 0) })
            Ui.addRowItem(row, box, 1f, if (colOffset == 0) 0 else 8)
        }
        presetCard.addView(row)
    }
    root.addView(presetCard)

    // ==================== 0A. PER-APP SPLIT TUNNELING (ANDROID v5.7) ====================
    val perAppCard = Ui.card(ctx, 14)
    perAppCard.addView(Ui.sectionTitle(ctx, "📱 CHỌN APP ĐI THẲNG / QUA VPN (PER-APP SPLIT TUNNELING)", AppColors.EMERALD))
    perAppCard.addView(View(ctx).apply { layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, Ui.dp(ctx, 8)) })
    for (mode in PerAppSplitMode.values()) {
        perAppCard.addView(selectableRow(ctx, mode.displayName, null, config.perAppMode == mode) {
            config.perAppMode = mode
            SharedStore.saveConfig(config)
            saveConfigAndRefresh()
            rebuildCurrentTab()
        })
    }
    val selectedAppCount = config.perAppPackages.split(",", ";", "\n").map { it.trim() }.filter { it.isNotEmpty() }.distinct().size
    val appBtnRow = Ui.hRow(ctx).apply { setPadding(0, Ui.dp(ctx, 6), 0, 0) }
    Ui.addRowItem(appBtnRow, Ui.actionButton(ctx, "📱 Chọn ứng dụng ($selectedAppCount đã chọn)", AppColors.BLUE, heightDp = 36, textSizeSp = 11.5f) {
        showPerAppPickerDialog()
    }, 1f)
    Ui.addRowItem(appBtnRow, Ui.actionButton(ctx, "🇻🇳 Bỏ qua app VN/Bank", AppColors.EMERALD, heightDp = 36, textSizeSp = 11.5f) {
        val existing = config.perAppPackages.split(",", ";", "\n").map { it.trim() }.filter { it.isNotEmpty() }.toMutableSet()
        existing.addAll(SharedStore.defaultVnBankAndCommonPackages)
        config.perAppPackages = existing.sorted().joinToString(", ")
        config.perAppMode = PerAppSplitMode.BYPASS_SELECTED
        SharedStore.saveConfig(config)
        saveConfigAndRefresh()
        VpnManager.infoBanner = "✓ Đã bật bỏ qua ${existing.size} app VN & Ngân hàng"
        rebuildCurrentTab()
    }, 1f, 8)
    perAppCard.addView(appBtnRow)
    root.addView(perAppCard)

    // ==================== 0B. CLOUDFLARE WARP 1-TAP & BATCH SUB OPTIMIZER (v5.7) ====================
    val warpOptCard = Ui.card(ctx, 14)
    warpOptCard.addView(Ui.sectionTitle(ctx, "☁️ CLOUDFLARE WARP 1 CHẠM & TỐI ƯU TOÀN BỘ SUB (v5.7)", AppColors.EMERALD))
    val warpBtn = Ui.actionButton(
        ctx,
        if (isGeneratingWarp) "⏳ Đang tạo WARP WireGuard..." else "☁️ Tạo profile Cloudflare WARP miễn phí (1 chạm)",
        AppColors.BLUE,
        heightDp = 38,
        textSizeSp = 12f
    ) {
        generateWarpProfile()
    }
    (warpBtn.layoutParams as? LinearLayout.LayoutParams)?.topMargin = Ui.dp(ctx, 8)
    warpOptCard.addView(warpBtn)
    warpOptCard.addView(Ui.divider(ctx))
    warpOptCard.addView(toggleRowBlock(
        ctx,
        "Tự gắn IP sạch Cloudflare cho node WS/TLS chậm (>300ms)",
        null,
        optimizeWithCleanIp
    ) { v ->
        optimizeWithCleanIp = v
    })
    val optSubBtn = Ui.actionButton(
        ctx,
        if (isOptimizingSub) "⏳ Đang ping & tối ưu Sub..." else "⚡ Tối ưu toàn bộ Sub (Ping + Xóa chết)",
        AppColors.EMERALD,
        heightDp = 38,
        textSizeSp = 12f
    ) {
        optimizeAllSubs(optimizeWithCleanIp)
    }
    (optSubBtn.layoutParams as? LinearLayout.LayoutParams)?.topMargin = Ui.dp(ctx, 8)
    warpOptCard.addView(optSubBtn)
    liveUpdaters.add {
        warpBtn.text = if (isGeneratingWarp) "⏳ Đang tạo WARP WireGuard..." else "☁️ Tạo profile Cloudflare WARP miễn phí (1 chạm)"
        optSubBtn.text = if (isOptimizingSub) "⏳ Đang ping & tối ưu Sub..." else "⚡ Tối ưu toàn bộ Sub (Ping + Xóa chết)"
    }
    root.addView(warpOptCard)

    // ==================== 0C. PROXY CHAIN (2-HOP) & MULTI-NODE SERVICE ROUTING (v5.7) ====================
    fun profileNameById(idStr: String): String {
        val clean = idStr.trim()
        if (clean.isEmpty()) return "Mặc định (Node chính)"
        return profiles.firstOrNull { it.id.equals(clean, ignoreCase = true) }?.displayFlagAndName ?: "Mặc định (Node chính)"
    }
    fun showNodePicker(title: String, onPicked: (String) -> Unit) {
        val labels = (listOf("Mặc định (Không chọn)") + profiles.map { it.displayFlagAndName }).toTypedArray()
        android.app.AlertDialog.Builder(ctx)
            .setTitle(title)
            .setItems(labels) { _, which ->
                val chosenId = if (which == 0) "" else profiles[which - 1].id
                onPicked(chosenId)
                SharedStore.saveConfig(config)
                saveConfigAndRefresh()
                rebuildCurrentTab()
            }
            .setNegativeButton("Đóng", null)
            .show()
    }
    fun nodePickerRow(title: String, currentId: String, onPicked: (String) -> Unit): LinearLayout {
        val r = Ui.hRow(ctx).apply { setPadding(0, Ui.dp(ctx, 6), 0, 0) }
        Ui.addRowItem(r, Ui.text(ctx, title, 12f, AppColors.TEXT_SUB, bold = true), 1f)
        r.addView(Ui.smallButton(ctx, profileNameById(currentId), AppColors.PILL_DARK, AppColors.CYAN, 30) {
            showNodePicker(title, onPicked)
        })
        return r
    }

    val chainCard = Ui.card(ctx, 14)
    chainCard.addView(Ui.sectionTitle(ctx, "🔗 BẮC CẦU 2 TẦNG (PROXY CHAIN) & ĐỊNH TUYẾN ĐA NODE (v5.7)", AppColors.CYAN))
    chainCard.addView(toggleRowBlock(
        ctx,
        "Bật Bắc cầu 2 tầng (Entry → Exit Node)",
        "Lưu lượng đi qua Node trung gian (Entry) trước khi tới Node chính (Exit) bằng Xray proxySettings.",
        config.chainEnabled
    ) { v ->
        config.chainEnabled = v
        SharedStore.saveConfig(config)
        saveConfigAndRefresh()
        rebuildCurrentTab()
    })
    if (config.chainEnabled) {
        chainCard.addView(nodePickerRow("Node trung gian (Entry):", config.chainEntryProfileId) { config.chainEntryProfileId = it })
    }
    chainCard.addView(Ui.divider(ctx))
    chainCard.addView(toggleRowBlock(
        ctx,
        "Định tuyến đa node theo dịch vụ (AI / Media / Mạng XH)",
        null,
        config.serviceRoutingEnabled
    ) { v ->
        config.serviceRoutingEnabled = v
        SharedStore.saveConfig(config)
        saveConfigAndRefresh()
        rebuildCurrentTab()
    })
    if (config.serviceRoutingEnabled) {
        chainCard.addView(nodePickerRow("🤖 AI (ChatGPT/Claude/Gemini):", config.serviceAiProfileId) { config.serviceAiProfileId = it })
        chainCard.addView(nodePickerRow("🎬 Media (YouTube/TikTok/Netflix):", config.serviceMediaProfileId) { config.serviceMediaProfileId = it })
        chainCard.addView(nodePickerRow("💬 XH (Telegram/Discord/FB/X):", config.serviceSocialProfileId) { config.serviceSocialProfileId = it })
    }
    root.addView(chainCard)

    // ==================== 0D. LIVE TRAFFIC / DOMAIN INSPECTOR (v5.7) ====================
    val inspCard = Ui.card(ctx, 14)
    val inspTop = Ui.hRow(ctx)
    Ui.addRowItem(inspTop, Ui.sectionTitle(ctx, "🔎 GIÁM SÁT TÊN MIỀN TRỰC TIẾP (TRAFFIC INSPECTOR)", AppColors.EMERALD), 1f)
    inspTop.addView(Ui.smallButton(ctx, "Làm mới", AppColors.PILL_DARK, AppColors.CYAN, 28) {
        refreshTrafficRecords()
    })
    inspTop.addView(Ui.smallButton(ctx, "Xóa", AppColors.PILL_DARK, AppColors.RED, 28) {
        clearTrafficRecords()
    }.apply { Ui.setMargins(this, 6, 0, 0, 0) })
    inspCard.addView(inspTop)
    inspCard.addView(toggleRowBlock(
        ctx,
        "Ghi nhận tên miền đang kết nối (Xray Access Log)",
        null,
        config.enableTrafficInspector
    ) { v ->
        config.enableTrafficInspector = v
        SharedStore.saveConfig(config)
        saveConfigAndRefresh()
    })
    val inspBox = LinearLayout(ctx).apply {
        orientation = LinearLayout.VERTICAL
        layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
            topMargin = Ui.dp(ctx, 8)
        }
    }
    inspCard.addView(inspBox)
    fun renderTrafficInspector() {
        inspBox.removeAllViews()
        if (trafficRecords.isEmpty()) {
            inspBox.addView(Ui.text(
                ctx,
                if (config.enableTrafficInspector) "Bật kết nối VPN rồi bấm Làm mới để xem tên miền đi qua Proxy / Direct / Block."
                else "Bật công tắc trên và kết nối lại VPN để theo dõi & chặn/cho phép tên miền 1 chạm.",
                11f,
                AppColors.TEXT_SUB
            ))
            return
        }
        for (rec in trafficRecords.take(20)) {
            val badgeBg = when (rec.outboundTag) {
                "block" -> AppColors.RED
                "direct" -> AppColors.EMERALD
                else -> AppColors.BLUE
            }
            val itemBox = LinearLayout(ctx).apply {
                orientation = LinearLayout.VERTICAL
                background = Ui.roundedBg(ctx, AppColors.PILL_DARK, 8)
                setPadding(Ui.dp(ctx, 8), Ui.dp(ctx, 7), Ui.dp(ctx, 8), Ui.dp(ctx, 7))
                layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                    bottomMargin = Ui.dp(ctx, 6)
                }
            }
            val topLine = Ui.hRow(ctx)
            val tagTv = TextView(ctx).apply {
                text = rec.outboundTag.uppercase(java.util.Locale.US)
                setTextColor(AppColors.TEXT_MAIN)
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 9.5f)
                setTypeface(Typeface.MONOSPACE, Typeface.BOLD)
                background = Ui.roundedBg(ctx, badgeBg, 4)
                setPadding(Ui.dp(ctx, 6), Ui.dp(ctx, 2), Ui.dp(ctx, 6), Ui.dp(ctx, 2))
                layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                    rightMargin = Ui.dp(ctx, 6)
                }
            }
            topLine.addView(tagTv)
            Ui.addRowItem(topLine, Ui.text(ctx, "${rec.host}${if (rec.port.isEmpty()) "" else ":${rec.port}"}", 11.5f, AppColors.TEXT_MAIN, bold = true, mono = true), 1f)
            topLine.addView(Ui.text(ctx, rec.time, 9.5f, AppColors.TEXT_SUB, mono = true).apply {
                layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT)
            })
            itemBox.addView(topLine)
            val actRow = Ui.hRow(ctx).apply { setPadding(0, Ui.dp(ctx, 6), 0, 0) }
            actRow.addView(Ui.smallButton(ctx, "✓ Allow", AppColors.BG_DARK, AppColors.EMERALD, 26) {
                addInspectorDomainRule(rec.host, "allow")
            })
            actRow.addView(Ui.smallButton(ctx, "→ Direct", AppColors.BG_DARK, AppColors.CYAN, 26) {
                addInspectorDomainRule(rec.host, "direct")
            }.apply { Ui.setMargins(this, 6, 0, 0, 0) })
            actRow.addView(Ui.smallButton(ctx, "✕ Block", AppColors.BG_DARK, AppColors.RED, 26) {
                addInspectorDomainRule(rec.host, "block")
            }.apply { Ui.setMargins(this, 6, 0, 0, 0) })
            itemBox.addView(actRow)
            inspBox.addView(itemBox)
        }
    }
    renderTrafficInspector()
    liveUpdaters.add { renderTrafficInspector() }
    root.addView(inspCard)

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
    if (config.routingMode == RoutingMode.BYPASS_VN) {
        routeCard.addView(Ui.text(
            ctx,
            "✓ Chế độ Bỏ qua VN v5.5 đã tích hợp sẵn 1.274 dải CIDR IP Việt Nam (VNNIC/APNIC) + tên miền .vn, Ngân hàng, Zalo, Game VN đi thẳng 100%.",
            10.5f,
            AppColors.EMERALD
        ).apply { setPadding(0, Ui.dp(ctx, 4), 0, 0) })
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

    // ==================== 2B. BUG HOST & CLEAN IP SCANNER (v5.5) ====================
    val scanCard = Ui.card(ctx, 14)
    scanCard.addView(Ui.sectionTitle(ctx, "🔍 QUÉT BUG HOST 4G & IP SẠCH CLOUDFLARE (1 CHẠM)", AppColors.EMERALD))
    scanCard.addView(Ui.text(
        ctx,
        "Đo độ trễ TLS :443 thực tế ngay trên SIM/Wi-Fi hiện tại để tìm Bug Host nhanh nhất hoặc đổi sang IP sạch Cloudflare gần nhất (SGN/SIN/HKG):",
        11f,
        AppColors.TEXT_SUB
    ).apply { setPadding(0, Ui.dp(ctx, 6), 0, 0) })
    val scanBtnRow = Ui.hRow(ctx).apply { setPadding(0, Ui.dp(ctx, 8), 0, 0) }
    val scanBugBtn = Ui.actionButton(ctx, if (isScanningBugHosts) "⏳ Đang quét SNI..." else "🔍 Quét Bug Host 4G", AppColors.BLUE, heightDp = 36, textSizeSp = 12f) {
        if (!isScanningBugHosts) runBugHostScan()
    }
    val scanCfBtn = Ui.actionButton(ctx, if (isScanningCleanIps) "⏳ Đang quét CF..." else "⚡ Quét IP Sạch CF", AppColors.EMERALD, heightDp = 36, textSizeSp = 12f) {
        if (!isScanningCleanIps) runCleanIpScan()
    }
    Ui.addRowItem(scanBtnRow, scanBugBtn, 1f)
    Ui.addRowItem(scanBtnRow, scanCfBtn, 1f, 8)
    scanCard.addView(scanBtnRow)

    val scanResultsBox = LinearLayout(ctx).apply {
        orientation = LinearLayout.VERTICAL
        layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT)
    }
    scanCard.addView(scanResultsBox)

    fun renderScanResults() {
        scanResultsBox.removeAllViews()
        scanBugBtn.text = if (isScanningBugHosts) "⏳ Đang quét SNI..." else "🔍 Quét Bug Host 4G"
        scanCfBtn.text = if (isScanningCleanIps) "⏳ Đang quét CF..." else "⚡ Quét IP Sạch CF"
        if (bugHostResults.isNotEmpty()) {
            scanResultsBox.addView(Ui.text(ctx, "Kết quả Bug Host TLS :443 nhanh nhất:", 10.5f, AppColors.CYAN, bold = true).apply {
                setPadding(0, Ui.dp(ctx, 10), 0, Ui.dp(ctx, 4))
            })
            for (item in bugHostResults.take(6)) {
                val r = LinearLayout(ctx).apply {
                    orientation = LinearLayout.HORIZONTAL
                    gravity = Gravity.CENTER_VERTICAL
                    background = Ui.roundedBg(ctx, AppColors.PILL_DARK, 8)
                    setPadding(Ui.dp(ctx, 8), Ui.dp(ctx, 7), Ui.dp(ctx, 6), Ui.dp(ctx, 7))
                    layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                        bottomMargin = Ui.dp(ctx, 5)
                    }
                }
                val col = LinearLayout(ctx).apply { orientation = LinearLayout.VERTICAL }
                col.addView(Ui.text(ctx, "${item.target} • ${item.latencyMs} ms", 11.5f, AppColors.TEXT_MAIN, bold = true, mono = true))
                col.addView(Ui.text(ctx, item.tag, 10f, AppColors.TEXT_SUB))
                Ui.addRowItem(r, col, 1f)
                r.addView(Ui.smallButton(ctx, "Dùng SNI", AppColors.BLUE, AppColors.TEXT_MAIN, 28) {
                    applyBugHostAsSpoofSni(item.target)
                })
                r.addView(Ui.smallButton(ctx, "Gắn Node", AppColors.EMERALD, AppColors.TEXT_MAIN, 28) {
                    applyBugHostToActiveNode(item.target)
                }.apply { Ui.setMargins(this, 5, 0, 0, 0) })
                scanResultsBox.addView(r)
            }
        }
        if (cleanIpResults.isNotEmpty()) {
            scanResultsBox.addView(Ui.text(ctx, "Kết quả IP Sạch Cloudflare mở cổng 443 nhanh nhất:", 10.5f, AppColors.EMERALD, bold = true).apply {
                setPadding(0, Ui.dp(ctx, 8), 0, Ui.dp(ctx, 4))
            })
            for (item in cleanIpResults.take(6)) {
                val r = LinearLayout(ctx).apply {
                    orientation = LinearLayout.HORIZONTAL
                    gravity = Gravity.CENTER_VERTICAL
                    background = Ui.roundedBg(ctx, AppColors.PILL_DARK, 8)
                    setPadding(Ui.dp(ctx, 8), Ui.dp(ctx, 7), Ui.dp(ctx, 6), Ui.dp(ctx, 7))
                    layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                        bottomMargin = Ui.dp(ctx, 5)
                    }
                }
                Ui.addRowItem(r, Ui.text(ctx, "${item.target} [${item.tag}] • ${item.latencyMs} ms", 11.5f, AppColors.TEXT_MAIN, bold = true, mono = true), 1f)
                r.addView(Ui.smallButton(ctx, "Đổi IP Node", AppColors.EMERALD, AppColors.TEXT_MAIN, 28) {
                    applyCleanIpToActiveNode(item.target)
                })
                scanResultsBox.addView(r)
            }
        }
    }
    renderScanResults()
    liveUpdaters.add { renderScanResults() }
    root.addView(scanCard)

    // ==================== 2C. CARRIER AUTO-PROFILE (v5.6) ====================
    val carrierCard = Ui.card(ctx, 14)
    carrierCard.addView(Ui.sectionTitle(ctx, "📡 TỰ ĐỘNG NHẬN DIỆN NHÀ MẠNG (CARRIER AUTO-PROFILE)", AppColors.CYAN))
    carrierCard.addView(toggleRowBlock(
        ctx,
        "Tự nhận diện & gợi ý tối ưu theo nhà mạng",
        "Nhận diện Viettel, VNPT/VinaPhone, FPT, MobiFone, Vietnamobile, CMC từ IP công khai để gợi ý SNI, Bug Host và Clean IP tối ưu.",
        config.carrierAutoProfile
    ) { v ->
        config.carrierAutoProfile = v
        SharedStore.saveConfig(config)
        saveConfigAndRefresh()
    })
    val detectCarrierBtn = Ui.actionButton(ctx, "📡 Nhận diện nhà mạng ngay", AppColors.BLUE, heightDp = 36, textSizeSp = 12f) {
        detectCurrentCarrier()
    }
    (detectCarrierBtn.layoutParams as? LinearLayout.LayoutParams)?.topMargin = Ui.dp(ctx, 8)
    carrierCard.addView(detectCarrierBtn)
    val carrierInfoBox = LinearLayout(ctx).apply {
        orientation = LinearLayout.VERTICAL
        layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
            topMargin = Ui.dp(ctx, 8)
        }
    }
    carrierCard.addView(carrierInfoBox)
    fun renderCarrierUi() {
        carrierInfoBox.removeAllViews()
        val prof = detectedCarrier
        if (prof != null) {
            val box = LinearLayout(ctx).apply {
                orientation = LinearLayout.VERTICAL
                background = Ui.roundedBg(ctx, AppColors.PILL_DARK, 9)
                setPadding(Ui.dp(ctx, 10), Ui.dp(ctx, 8), Ui.dp(ctx, 10), Ui.dp(ctx, 8))
            }
            box.addView(Ui.text(ctx, "Nhà mạng: ${prof.carrierName}", 13f, AppColors.EMERALD, bold = true))
            box.addView(Ui.text(ctx, "SNI gợi ý: ${prof.recommendedSni}", 12f, AppColors.TEXT_MAIN, bold = true, mono = true).apply { setPadding(0, Ui.dp(ctx, 4), 0, 0) })
            box.addView(Ui.text(ctx, "Bug Host: ${prof.recommendedBugHosts.joinToString(", ")}", 11f, AppColors.TEXT_SUB, mono = true).apply { setPadding(0, Ui.dp(ctx, 3), 0, 0) })
            box.addView(Ui.text(ctx, "Clean IP: ${prof.recommendedCleanIps.joinToString(", ")}", 11f, AppColors.TEXT_SUB, mono = true).apply { setPadding(0, Ui.dp(ctx, 3), 0, 0) })
            box.addView(Ui.text(ctx, "💡 ${prof.tip}", 11f, AppColors.TEXT_SUB).apply { setPadding(0, Ui.dp(ctx, 4), 0, 0) })
            val applyBtn = Ui.actionButton(ctx, "⚡ Áp SNI + Anti-DPI theo nhà mạng", AppColors.EMERALD, heightDp = 36, textSizeSp = 12f) {
                applyCarrierSuggestion()
            }
            (applyBtn.layoutParams as? LinearLayout.LayoutParams)?.topMargin = Ui.dp(ctx, 8)
            box.addView(applyBtn)
            carrierInfoBox.addView(box)
        } else if (detectedCarrierRaw.isNotEmpty()) {
            carrierInfoBox.addView(Ui.text(ctx, "Nhà mạng: $detectedCarrierRaw", 12f, AppColors.TEXT_MAIN, bold = true))
        }
    }
    renderCarrierUi()
    liveUpdaters.add { renderCarrierUi() }
    root.addView(carrierCard)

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

    fragCard.addView(toggleRowBlock(
        ctx,
        "Tự động vượt chặn DPI (Auto-DPI Bypass)",
        "Nếu kết nối được nhưng đường truyền bị chặn/đứt và chưa bật chống DPI, tự bật Fragment + Auto Spoof SNI một lần và kết nối lại.",
        config.autoDpiBypass
    ) { v ->
        config.autoDpiBypass = v
        SharedStore.saveConfig(config)
        saveConfigAndRefresh()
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

    // ==================== 4. MULTIPLEX (MUX/XUDP) & UDP NOISE (v5.5) ====================
    val muxCard = Ui.card(ctx, 14)
    muxCard.addView(Ui.sectionTitle(ctx, "TĂNG TỐC MULTIPLEX (MUX/XUDP) & CHỐNG CHẶN UDP", AppColors.CYAN))
    muxCard.addView(toggleRowBlock(
        ctx,
        "Gộp luồng Multiplex (Mux + XUDP Full-Cone NAT)",
        "Giảm độ trễ mở trang mới & ổn định cổng NAT UDP cho game/gọi thoại. Tự động giữ an toàn cho VLESS Vision.",
        config.enableMux
    ) { v ->
        config.enableMux = v
        SharedStore.saveConfig(config)
        saveConfigAndRefresh()
        rebuildCurrentTab()
    })
    if (config.enableMux) {
        val muxRow = Ui.hRow(ctx).apply { setPadding(0, Ui.dp(ctx, 8), 0, 0) }
        val concs = listOf(4, 8, 16)
        concs.forEachIndexed { idx, conc ->
            val btn = TextView(ctx).apply {
                text = "$conc luồng"
                gravity = Gravity.CENTER
                setTextColor(AppColors.TEXT_MAIN)
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 11f)
                setTypeface(Typeface.MONOSPACE, Typeface.BOLD)
                background = Ui.roundedBg(ctx, if (config.muxConcurrency == conc) AppColors.BLUE else AppColors.PILL_DARK, 8)
                layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, Ui.dp(ctx, 32))
                isClickable = true
                setOnClickListener {
                    config.muxConcurrency = conc
                    SharedStore.saveConfig(config)
                    saveConfigAndRefresh()
                    rebuildCurrentTab()
                }
            }
            Ui.addRowItem(muxRow, btn, 1f, if (idx == 0) 0 else 6)
        }
        muxCard.addView(muxRow)
    }

    muxCard.addView(Ui.divider(ctx))

    muxCard.addView(toggleRowBlock(
        ctx,
        "Bật gói mồi UDP Noise (Chống bóp QUIC / HY2 / WG)",
        null,
        config.enableUdpNoise
    ) { v ->
        config.enableUdpNoise = v
        SharedStore.saveConfig(config)
        saveConfigAndRefresh()
        rebuildCurrentTab()
    })
    if (config.enableUdpNoise) {
        val noiseRow = Ui.hRow(ctx).apply { setPadding(0, Ui.dp(ctx, 8), 0, 0) }
        val presets = listOf("Nhẹ (16-64)" to "16-64", "Chuẩn (32-128)" to "32-128", "Mạnh (64-256)" to "64-256")
        presets.forEachIndexed { idx, (lbl, valStr) ->
            val btn = TextView(ctx).apply {
                text = lbl
                gravity = Gravity.CENTER
                setTextColor(AppColors.TEXT_MAIN)
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 10.5f)
                setTypeface(Typeface.DEFAULT, Typeface.BOLD)
                background = Ui.roundedBg(ctx, if (config.udpNoiseLength == valStr) AppColors.EMERALD else AppColors.PILL_DARK, 8)
                layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, Ui.dp(ctx, 32))
                isClickable = true
                setOnClickListener {
                    config.udpNoiseLength = valStr
                    SharedStore.saveConfig(config)
                    saveConfigAndRefresh()
                    rebuildCurrentTab()
                }
            }
            Ui.addRowItem(noiseRow, btn, 1f, if (idx == 0) 0 else 6)
        }
        muxCard.addView(noiseRow)
    }
    root.addView(muxCard)

    // ==================== 4B. SMART AUTO-VPN THEO WI-FI / 4G (v5.5) ====================
    val autoCard = Ui.card(ctx, 14)
    autoCard.addView(Ui.sectionTitle(ctx, "📶 TỰ ĐỘNG BẬT / TẮT VPN THEO WI-FI & 4G", AppColors.EMERALD))
    autoCard.addView(View(ctx).apply { layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, Ui.dp(ctx, 8)) })
    for (mode in SmartAutoVpnMode.values()) {
        autoCard.addView(selectableRow(ctx, mode.displayName, null, config.smartAutoVpnMode == mode) {
            config.smartAutoVpnMode = mode
            SharedStore.saveConfig(config)
            if (mode == SmartAutoVpnMode.OFF) {
                VpnManager.infoBanner = "Đã tắt Smart Auto-VPN"
            } else {
                SmartAutoVpnWatcher.scheduleEvaluate(ctx, 400L)
                VpnManager.infoBanner = "✓ Đã bật Smart Auto-VPN"
            }
            rebuildCurrentTab()
        })
    }
    if (config.smartAutoVpnMode == SmartAutoVpnMode.EXCEPT_TRUSTED_WIFI) {
        val curSsid = NetworkDiagnostics.currentConnectedWifiSsid(ctx)
        autoCard.addView(labelText(ctx, "Tên các Wi-Fi tin cậy không cần bật VPN (phân cách bằng dấu phẩy):"))
        autoCard.addView(Ui.editText(
            ctx,
            config.trustedWifiSsids,
            "vd: Wifi_Nha, VanPhong_5G",
            InputType.TYPE_CLASS_TEXT
        ) { value ->
            config.trustedWifiSsids = value
            SharedStore.saveConfig(config)
            saveConfigAndRefresh()
        })
        if (!curSsid.isNullOrEmpty()) {
            autoCard.addView(Ui.smallButton(ctx, "➕ Thêm Wi-Fi hiện tại ($curSsid)", AppColors.PILL_DARK, AppColors.CYAN, 30) {
                val existing = config.trustedWifiSsids.split(",", ";", "\n").map { it.trim() }.filter { it.isNotEmpty() }.toMutableList()
                if (existing.none { it.equals(curSsid, ignoreCase = true) }) existing.add(curSsid)
                config.trustedWifiSsids = existing.joinToString(", ")
                SharedStore.saveConfig(config)
                saveConfigAndRefresh()
                rebuildCurrentTab()
            }.apply { (layoutParams as? LinearLayout.LayoutParams)?.topMargin = Ui.dp(ctx, 8) })
        }
    }

    autoCard.addView(Ui.divider(ctx))
    autoCard.addView(labelText(ctx, "Tự động bật VPN khi vào các Wi-Fi chỉ định (SSID, phân cách bằng dấu phẩy):"))
    autoCard.addView(Ui.editText(
        ctx,
        config.wifiAutoOnSsids,
        "vd: Nha_Cap, Quan_5G",
        InputType.TYPE_CLASS_TEXT
    ) { value ->
        config.wifiAutoOnSsids = value
        SharedStore.saveConfig(config)
        saveConfigAndRefresh()
    })
    val curSsidForAuto = NetworkDiagnostics.currentConnectedWifiSsid(ctx)
    if (!curSsidForAuto.isNullOrEmpty()) {
        autoCard.addView(Ui.smallButton(ctx, "➕ Thêm Wi-Fi hiện tại ($curSsidForAuto)", AppColors.PILL_DARK, AppColors.CYAN, 30) {
            val existing = config.wifiAutoOnSsids.split(",", ";", "\n").map { it.trim() }.filter { it.isNotEmpty() }.toMutableList()
            if (existing.none { it.equals(curSsidForAuto, ignoreCase = true) }) existing.add(curSsidForAuto)
            config.wifiAutoOnSsids = existing.joinToString(", ")
            SharedStore.saveConfig(config)
            saveConfigAndRefresh()
            SmartAutoVpnWatcher.scheduleEvaluate(ctx, 300L)
            rebuildCurrentTab()
        }.apply { (layoutParams as? LinearLayout.LayoutParams)?.topMargin = Ui.dp(ctx, 8) })
    }
    root.addView(autoCard)

    // ==================== 5. TUNNEL OPTIONS ====================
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
    tunCard.addView(toggleRowBlock(ctx, "🎮 Chế độ Gaming (TCP Keep-Alive nhanh, giảm ping)", null, config.gamingMode) { v ->
        config.gamingMode = v
        SharedStore.saveConfig(config)
        saveConfigAndRefresh()
    })
    tunCard.addView(toggleRowBlock(ctx, "🌙 Tiết kiệm pin / Ngủ thông minh (Smart Sleep)", null, config.smartSleep) { v ->
        config.smartSleep = v
        SharedStore.saveConfig(config)
        saveConfigAndRefresh()
        if (VpnManager.isActiveOrBusy()) doStartVpn(true)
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
    tunCard.addView(toggleRowBlock(
        ctx,
        "⚡ Tự chuyển node nhanh hơn khi Ping > 400ms (Smart Latency)",
        "Tự kiểm tra độ trễ định kỳ và chuyển sang node Ghim ★ nhanh hơn nếu ping hiện tại quá cao.",
        config.smartLatencySwitch
    ) { v ->
        config.smartLatencySwitch = v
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
    Ui.addRowItem(blockHead, Ui.sectionTitle(ctx, "TÊN MIỀN / IP CIDR / TỪ KHÓA TỰ CHẶN (BLOCKLIST)"), 1f)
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

    blockCard.addView(labelText(ctx, "Mức chặn quảng cáo & tracker tự động:"))
    for (level in AdBlockLevel.values()) {
        blockCard.addView(selectableRow(ctx, level.shortLabel, level.detailLabel, config.adBlockLevel == level) {
            config.adBlockLevel = level
            config.blockAds = level != AdBlockLevel.OFF
            SharedStore.saveConfig(config)
            saveConfigAndRefresh()
            rebuildCurrentTab()
        })
    }

    blockCard.addView(Ui.editText(
        ctx,
        config.blockedDomains,
        "domain, IP/CIDR (1.2.3.0/24), keyword:ads, *banner*",
        InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_URI
    ) { value ->
        config.blockedDomains = value
        SharedStore.saveConfig(config)
        saveConfigAndRefresh()
    }.apply { (layoutParams as? LinearLayout.LayoutParams)?.topMargin = Ui.dp(ctx, 8) })

    blockCard.addView(Ui.divider(ctx))
    blockCard.addView(labelText(ctx, "Danh sách cho phép (Allowlist — luôn đi thẳng, ưu tiên trước chặn):"))
    blockCard.addView(Ui.editText(
        ctx,
        config.allowDomains,
        "vd: zalo.me, momo.vn, *.vietcombank.com.vn",
        InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_URI
    ) { value ->
        config.allowDomains = value
        SharedStore.saveConfig(config)
        saveConfigAndRefresh()
    })

    blockCard.addView(Ui.divider(ctx))
    blockCard.addView(labelText(ctx, "Nhập Hosts/AdGuard Blocklist từ URL (tối đa 8000 tên miền):"))
    val blockUrlRow = Ui.hRow(ctx)
    val blockUrlEt = Ui.editText(
        ctx,
        blocklistUrlDraft,
        "https://.../hosts.txt",
        InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_URI
    ) { v ->
        blocklistUrlDraft = v
    }
    Ui.addRowItem(blockUrlRow, blockUrlEt, 1f)
    val blockDlBtn = Ui.smallButton(ctx, if (isDownloadingBlocklist) "⏳" else "Tải", AppColors.BLUE, AppColors.TEXT_MAIN, 40) {
        downloadBlocklist(blocklistUrlDraft)
    }.apply { Ui.setMargins(this, 8, 0, 0, 0) }
    blockUrlRow.addView(blockDlBtn)
    blockCard.addView(blockUrlRow)
    val blockStatusBox = LinearLayout(ctx).apply {
        orientation = LinearLayout.VERTICAL
        layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
            topMargin = Ui.dp(ctx, 6)
        }
    }
    blockCard.addView(blockStatusBox)
    fun renderBlockStatus() {
        blockStatusBox.removeAllViews()
        blockDlBtn.text = if (isDownloadingBlocklist) "⏳" else "Tải"
        val count = SharedStore.customBlocklistRuleCount()
        if (count > 0 || blocklistImportStatus.isNotEmpty()) {
            val row = Ui.hRow(ctx)
            val msg = blocklistImportStatus.ifEmpty { "Đang dùng $count tên miền từ URL" }
            Ui.addRowItem(row, Ui.text(ctx, msg, 11f, AppColors.CYAN, bold = true), 1f)
            if (count > 0) {
                row.addView(Ui.smallButton(ctx, "Xóa", AppColors.PILL_DARK, AppColors.RED, 28) {
                    SharedStore.saveCustomBlocklist("")
                    blocklistImportStatus = "Đã xóa danh sách chặn nhập từ URL"
                    renderBlockStatus()
                })
            }
            blockStatusBox.addView(row)
        }
    }
    renderBlockStatus()
    liveUpdaters.add { renderBlockStatus() }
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

    dnsCard.addView(Ui.divider(ctx))
    dnsCard.addView(labelText(ctx, "Chế độ mã hóa DNS (DNS Privacy):"))
    for (mode in DnsPrivacyMode.values()) {
        dnsCard.addView(selectableRow(ctx, mode.shortLabel, mode.detailLabel, config.dnsPrivacyMode == mode) {
            config.dnsPrivacyMode = mode
            SharedStore.saveConfig(config)
            saveConfigAndRefresh()
            rebuildCurrentTab()
        })
    }
    dnsCard.addView(toggleRowBlock(
        ctx,
        "FakeDNS (tránh rò rỉ DNS, tự hồi phục nếu lỗi)",
        null,
        config.enableFakeDns
    ) { v ->
        config.enableFakeDns = v
        SharedStore.saveConfig(config)
        saveConfigAndRefresh()
    })
    root.addView(dnsCard)

    // ==================== 6B. DNS LEAK & STUN UDP CHECK (v5.5) ====================
    val dnsTestCard = Ui.card(ctx, 14)
    val dnsTestTop = Ui.hRow(ctx)
    Ui.addRowItem(dnsTestTop, Ui.sectionTitle(ctx, "KIỂM TRA RÒ RỈ DNS & UDP STUN THỰC TẾ"), 1f)
    val dnsTestBtn = Ui.smallButton(ctx, if (isCheckingDnsUdp) "Đang đo..." else "▶ Kiểm tra", AppColors.EMERALD, AppColors.TEXT_MAIN, 30) {
        runDnsAndUdpCheck()
    }
    dnsTestCard.addView(dnsTestTop.apply { addView(dnsTestBtn) })
    val dnsResBox = LinearLayout(ctx).apply {
        orientation = LinearLayout.VERTICAL
        layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
            topMargin = Ui.dp(ctx, 6)
        }
    }
    dnsTestCard.addView(dnsResBox)
    fun renderDnsUdpUi() {
        dnsTestBtn.text = if (isCheckingDnsUdp) "Đang đo..." else "▶ Kiểm tra"
        dnsResBox.removeAllViews()
        val res = dnsUdpResult
        if (res == null) {
            dnsResBox.addView(Ui.text(
                ctx,
                if (isCheckingDnsUdp) "Đang kiểm tra DNS leak và gửi gói STUN UDP..." else "Bấm Kiểm tra để xem DNS đầu ra có bị lộ không và UDP (game/QUIC/HY2) có thông không.",
                11f,
                AppColors.TEXT_SUB
            ))
            return
        }
        dnsResBox.addView(Ui.text(ctx, res.dnsResolverText, 12f, if (res.isDnsSafe) AppColors.EMERALD else AppColors.AMBER, bold = true))
        dnsResBox.addView(Ui.text(ctx, res.udpStatusText, 12f, if (res.isUdpOk) AppColors.EMERALD else AppColors.RED, bold = true).apply {
            setPadding(0, Ui.dp(ctx, 4), 0, 0)
        })
    }
    renderDnsUdpUi()
    liveUpdaters.add { renderDnsUdpUi() }
    root.addView(dnsTestCard)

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
    val mtuProbeBtn = Ui.actionButton(ctx, if (isProbingMtu) "⏳ Đang dò MTU đường truyền..." else "📡 Dò MTU tự động (Path MTU)", AppColors.EMERALD, heightDp = 36, textSizeSp = 12f) {
        if (!isProbingMtu) probeMtu()
    }
    (mtuProbeBtn.layoutParams as? LinearLayout.LayoutParams)?.topMargin = Ui.dp(ctx, 8)
    mtuCard.addView(mtuProbeBtn)
    val mtuResBox = LinearLayout(ctx).apply {
        orientation = LinearLayout.VERTICAL
        layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
            topMargin = Ui.dp(ctx, 8)
        }
    }
    mtuCard.addView(mtuResBox)
    fun renderMtuProbe() {
        mtuProbeBtn.text = if (isProbingMtu) "⏳ Đang dò MTU đường truyền..." else "📡 Dò MTU tự động (Path MTU)"
        mtuResBox.removeAllViews()
        val res = mtuProbeResult ?: return
        val row = Ui.hRow(ctx)
        Ui.addRowItem(row, Ui.text(ctx, "MTU phát hiện: ${res.detectedMtu} → TUN khuyến nghị: ${res.recommendedTunMtu}", 11f, AppColors.CYAN, bold = true, mono = true), 1f)
        row.addView(Ui.smallButton(ctx, "Áp dụng", AppColors.BLUE, AppColors.TEXT_MAIN, 28) {
            config.mtu = res.recommendedTunMtu
            SharedStore.saveConfig(config)
            VpnManager.infoBanner = "✓ Đã áp MTU ${res.recommendedTunMtu}"
            rebuildCurrentTab()
        })
        mtuResBox.addView(row)
    }
    renderMtuProbe()
    liveUpdaters.add { renderMtuProbe() }
    root.addView(mtuCard)

    // ==================== 8. CUSTOM BYPASS DOMAINS ====================
    val bypassCard = Ui.card(ctx, 14)
    bypassCard.addView(Ui.sectionTitle(ctx, "ĐI THẲNG TÙY CHỈNH (TÊN MIỀN • IP/CIDR • KEYWORD)"))
    bypassCard.addView(Ui.editText(
        ctx,
        config.bypassDomains,
        "captive.apple.com, 103.28.0.0/16, keyword:bank",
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

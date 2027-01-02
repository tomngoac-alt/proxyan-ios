package com.proxyan.client

import android.content.Context
import android.content.Intent
import android.content.res.ColorStateList
import android.net.Uri
import android.text.InputType
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.TextView
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

private fun openExternalUrl(ctx: Context, url: String) {
    try {
        ctx.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)))
    } catch (t: Throwable) {
        android.widget.Toast.makeText(ctx, "Không mở được trình duyệt: ${t.localizedMessage}", android.widget.Toast.LENGTH_SHORT).show()
    }
}

private fun settingsToggleBlock(
    ctx: Context,
    title: String,
    subtitle: String?,
    checked: Boolean,
    onChange: (Boolean) -> Unit
): LinearLayout {
    val row = Ui.toggleRow(ctx, title, subtitle, checked, onChange)
    (row.layoutParams as? LinearLayout.LayoutParams)?.topMargin = Ui.dp(ctx, 8)
    return row
}

private fun settingsFragChip(
    ctx: Context,
    label: String,
    len: String,
    delay: String,
    selected: Boolean,
    onClick: () -> Unit
): TextView {
    return TextView(ctx).apply {
        text = label
        gravity = Gravity.CENTER
        setTextColor(AppColors.TEXT_MAIN)
        setTextSize(TypedValue.COMPLEX_UNIT_SP, 11f)
        setTypeface(android.graphics.Typeface.DEFAULT, android.graphics.Typeface.BOLD)
        background = Ui.roundedBg(ctx, if (selected) AppColors.EMERALD else AppColors.PILL_DARK, 7)
        setPadding(Ui.dp(ctx, 8), Ui.dp(ctx, 8), Ui.dp(ctx, 8), Ui.dp(ctx, 8))
        layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply {
            rightMargin = Ui.dp(ctx, 4)
        }
        isClickable = true
        setOnClickListener { onClick() }
    }
}

fun MainActivity.buildSettingsTab(): View {
    val ctx = this
    val (scroll, root) = Ui.tabScroll(ctx)

    root.addView(Ui.text(ctx, "Cài đặt & Sao lưu", 20f, AppColors.TEXT_MAIN, bold = true).apply {
        setPadding(0, 0, 0, Ui.dp(ctx, 8))
    })

    // ==================== APP PREFERENCES ====================
    val appCard = Ui.card(ctx, 14).apply { (layoutParams as? LinearLayout.LayoutParams)?.topMargin = 0 }
    appCard.addView(Ui.sectionTitle(ctx, "ỨNG DỤNG"))
    appCard.addView(settingsToggleBlock(
        ctx,
        "Tự giữ kết nối khi khóa máy / khởi động lại (On-Demand)",
        null,
        config.onDemandKeepAlive
    ) { v ->
        config.onDemandKeepAlive = v
        SharedStore.saveConfig(config)
        saveConfigAndRefresh()
    })
    appCard.addView(settingsToggleBlock(
        ctx,
        "Tự kiểm tra IP sau khi kết nối",
        null,
        isAutoCheckIpEnabled()
    ) { v ->
        setAutoCheckIpEnabled(v)
    })
    appCard.addView(settingsToggleBlock(
        ctx,
        "Tự làm mới ngầm gói Sub sau mỗi 12 giờ",
        null,
        config.autoRefreshSubsOnLaunch
    ) { v ->
        config.autoRefreshSubsOnLaunch = v
        SharedStore.saveConfig(config)
        saveConfigAndRefresh()
    })
    appCard.addView(settingsToggleBlock(
        ctx,
        "Tự đổi sang máy chủ dự phòng khi server chết (Auto-Failover)",
        "Tự kiểm tra ngầm mỗi 25s, đứt 3 lần liên tiếp sẽ tự nhảy sang node sống nhanh nhất (ưu tiên node đã Ghim ★).",
        config.autoFailover
    ) { v ->
        config.autoFailover = v
        SharedStore.saveConfig(config)
        saveConfigAndRefresh()
        if (VpnManager.isActiveOrBusy()) doStartVpn(true)
    })
    appCard.addView(settingsToggleBlock(
        ctx,
        "⚡ Tự chuyển node nhanh hơn khi Ping > 400ms (Smart Latency)",
        "Định kỳ kiểm tra độ trễ ngầm, tự động đổi sang node Ghim ★ nhanh hơn nếu mạng hiện tại chậm kéo dài.",
        config.smartLatencySwitch
    ) { v ->
        config.smartLatencySwitch = v
        SharedStore.saveConfig(config)
        saveConfigAndRefresh()
        if (VpnManager.isActiveOrBusy()) doStartVpn(true)
    })
    appCard.addView(settingsToggleBlock(
        ctx,
        "📡 Phát VPN qua Hotspot / LAN (SOCKS5 :${config.lanShareSocksPort} & HTTP :${config.lanShareHttpPort})",
        "Cho iPhone / Laptop nối Hotspot dùng chung đường truyền VPN của máy này.",
        config.enableLanShare
    ) { v ->
        config.enableLanShare = v
        SharedStore.saveConfig(config)
        saveConfigAndRefresh()
        if (VpnManager.isActiveOrBusy()) doStartVpn(true) else rebuildCurrentTab()
    })

    appCard.addView(Ui.divider(ctx))

    val battStatusTv = Ui.text(ctx, "", 11.5f, AppColors.EMERALD, bold = true).apply {
        setPadding(0, Ui.dp(ctx, 2), 0, Ui.dp(ctx, 6))
    }
    appCard.addView(battStatusTv)
    val sysBtnRow = Ui.hRow(ctx)
    val battBtn = Ui.actionButton(ctx, "🔋 Tắt tối ưu Pin", AppColors.AMBER, heightDp = 36, textSizeSp = 11.5f) {
        requestIgnoreBatteryOptimizations()
    }
    Ui.addRowItem(sysBtnRow, battBtn, 1f)
    Ui.addRowItem(sysBtnRow, Ui.actionButton(ctx, "📲 Thêm ô Bật nhanh", AppColors.BLUE, heightDp = 36, textSizeSp = 11.5f) {
        requestAddQuickSettingsTile()
    }, 1f, 8)
    appCard.addView(sysBtnRow)

    fun updateSysBatteryUi() {
        val ignored = NetworkDiagnostics.isIgnoringBatteryOptimizations(ctx)
        if (ignored) {
            battStatusTv.text = "✓ Đã miễn tối ưu hóa Pin — VPN chạy nền ban đêm ổn định, không bị Xiaomi/Oppo/Samsung tắt ngầm."
            battStatusTv.setTextColor(AppColors.EMERALD)
            battBtn.text = "✓ Đã tắt tối ưu Pin"
            battBtn.background = Ui.roundedBg(ctx, AppColors.PILL_DARK, 9)
        } else {
            battStatusTv.text = "⚠ Chưa tắt tối ưu hóa Pin — hãy bấm nút bên dưới để hệ thống không giết VPN khi tắt màn hình."
            battStatusTv.setTextColor(AppColors.AMBER)
            battBtn.text = "🔋 Tắt tối ưu Pin (1 chạm)"
            battBtn.background = Ui.roundedBg(ctx, AppColors.AMBER, 9)
        }
    }
    updateSysBatteryUi()
    liveUpdaters.add { updateSysBatteryUi() }
    root.addView(appCard)

    // ==================== THEME SELECTOR (v6.1) ====================
    val themeCard = Ui.card(ctx, 14)
    themeCard.addView(Ui.sectionTitle(ctx, "🎨 GIAO DIỆN (THEME — v6.1)", AppColors.CYAN))
    val themeRow = Ui.hRow(ctx).apply { setPadding(0, Ui.dp(ctx, 8), 0, 0) }
    val curTheme = SharedStore.appThemeMode
    AppThemeMode.values().forEachIndexed { idx, mode ->
        val b = Ui.actionButton(ctx, mode.displayName, if (curTheme == mode) AppColors.EMERALD else AppColors.PILL_DARK, heightDp = 36, textSizeSp = 11.5f) {
            SharedStore.appThemeMode = mode
            AppColors.applyTheme(mode)
            VpnManager.infoBanner = "✓ Đã chuyển giao diện: ${mode.displayName}"
            rebuildCurrentTab()
        }
        Ui.addRowItem(themeRow, b, 1f, if (idx == 0) 0 else 8)
    }
    themeCard.addView(themeRow)
    root.addView(themeCard)

    // ==================== APP LOCK & LOG PRIVACY (v5.6) ====================
    val lockCard = Ui.card(ctx, 14)
    lockCard.addView(Ui.sectionTitle(ctx, "🔒 KHÓA ỨNG DỤNG & BẢO MẬT NHẬT KÝ (v5.6)", AppColors.CYAN))
    if (SharedStore.appLockEnabled && SharedStore.appLockPinHash.isNotEmpty()) {
        lockCard.addView(Ui.text(ctx, "Đã bật khóa (PIN 4 số${if (SharedStore.appLockBiometricEnabled) " + Sinh trắc học" else ""}) — Tự khóa khi rời app.", 12f, AppColors.EMERALD, bold = true).apply {
            setPadding(0, Ui.dp(ctx, 8), 0, 0)
        })
        if (android.os.Build.VERSION.SDK_INT >= 28) {
            lockCard.addView(settingsToggleBlock(
                ctx,
                "Mở khóa bằng Vân tay / Khuôn mặt (Biometric)",
                null,
                SharedStore.appLockBiometricEnabled
            ) { v ->
                SharedStore.appLockBiometricEnabled = v
                rebuildCurrentTab()
            })
        }
        val lockBtnRow = Ui.hRow(ctx).apply { setPadding(0, Ui.dp(ctx, 8), 0, 0) }
        Ui.addRowItem(lockBtnRow, Ui.actionButton(ctx, "🔒 Khóa ngay", AppColors.BLUE, heightDp = 34, textSizeSp = 11.5f) {
            lockAppNow()
            VpnManager.infoBanner = "🔒 Đã khóa ứng dụng"
            rebuildCurrentTab()
        }, 1f)
        Ui.addRowItem(lockBtnRow, Ui.actionButton(ctx, "Tắt khóa (xóa PIN)", AppColors.PILL_DARK, AppColors.RED, heightDp = 34, textSizeSp = 11.5f) {
            disableAppLock()
            rebuildCurrentTab()
        }, 1f, 8)
        lockCard.addView(lockBtnRow)
    } else {
        lockCard.addView(Ui.text(ctx, "Nhập mã PIN 4 số để bật khóa ứng dụng:", 12f, AppColors.TEXT_SUB).apply {
            setPadding(0, Ui.dp(ctx, 6), 0, 0)
        })
        val pinEt = Ui.editText(ctx, appLockPinDraft, "PIN 4 chữ số", InputType.TYPE_CLASS_NUMBER or InputType.TYPE_NUMBER_VARIATION_PASSWORD) { value ->
            appLockPinDraft = value.filter { it.isDigit() }.take(4)
        }.apply {
            filters = arrayOf(android.text.InputFilter.LengthFilter(4))
            (layoutParams as? LinearLayout.LayoutParams)?.topMargin = Ui.dp(ctx, 6)
        }
        lockCard.addView(pinEt)
        val setPinBtn = Ui.actionButton(ctx, "Bật khóa ứng dụng", AppColors.BLUE, heightDp = 36, textSizeSp = 12f) {
            if (setAppLockPin(appLockPinDraft)) {
                appLockPinDraft = ""
            }
            rebuildCurrentTab()
        }
        (setPinBtn.layoutParams as? LinearLayout.LayoutParams)?.topMargin = Ui.dp(ctx, 8)
        lockCard.addView(setPinBtn)
    }
    val lockMsg = if (appLockError.isNotEmpty()) appLockError else appLockMessage
    if (lockMsg.isNotEmpty()) {
        lockCard.addView(Ui.text(ctx, lockMsg, 11f, if (appLockError.isNotEmpty()) AppColors.RED else AppColors.EMERALD, bold = true).apply {
            setPadding(0, Ui.dp(ctx, 6), 0, 0)
        })
    }
    lockCard.addView(Ui.divider(ctx))
    lockCard.addView(settingsToggleBlock(
        ctx,
        "Ẩn thông tin nhạy cảm trong nhật ký (Hide Log Secrets)",
        "Tự che IP, URL, token/uuid/password/SNI khi xem hoặc copy nhật ký.",
        config.hideLogSecrets
    ) { v ->
        config.hideLogSecrets = v
        SharedStore.saveConfig(config)
        rebuildCurrentTab()
    })
    root.addView(lockCard)

    // ==================== SCHEDULE AUTO ON/OFF (v5.6) ====================
    val schedCard = Ui.card(ctx, 14)
    schedCard.addView(Ui.sectionTitle(ctx, "⏰ HẸN GIỜ TỰ BẬT / TẮT VPN (SCHEDULE)", AppColors.EMERALD))
    schedCard.addView(settingsToggleBlock(
        ctx,
        "Bật lịch tự động theo khung giờ",
        "Hỗ trợ qua đêm (vd 23:00 → 07:00). Tự kiểm tra mỗi 30 giây.",
        config.scheduleEnabled
    ) { v ->
        config.scheduleEnabled = v
        SharedStore.saveConfig(config)
        SmartAutoVpnWatcher.scheduleEvaluate(ctx, 300L)
        rebuildCurrentTab()
    })
    if (config.scheduleEnabled) {
        fun fmtMin(m: Int): String = String.format(Locale.US, "%02d:%02d", m / 60, m % 60)
        fun parseMin(s: String, fallback: Int): Int {
            val parts = s.trim().split(":")
            val h = parts.getOrNull(0)?.trim()?.toIntOrNull() ?: return fallback
            val mn = parts.getOrNull(1)?.trim()?.toIntOrNull() ?: return fallback
            if (h !in 0..23 || mn !in 0..59) return fallback
            return h * 60 + mn
        }
        val timeRow = Ui.hRow(ctx).apply { setPadding(0, Ui.dp(ctx, 8), 0, 0) }
        val startCol = LinearLayout(ctx).apply { orientation = LinearLayout.VERTICAL }
        startCol.addView(Ui.text(ctx, "Bắt đầu (HH:mm):", 11f, AppColors.TEXT_SUB, bold = true))
        startCol.addView(Ui.editText(ctx, fmtMin(config.scheduleStartMinute), "07:00", InputType.TYPE_CLASS_DATETIME) { v ->
            val parsed = parseMin(v, config.scheduleStartMinute)
            if (parsed != config.scheduleStartMinute) {
                config.scheduleStartMinute = parsed
                SharedStore.saveConfig(config)
            }
        }.apply { (layoutParams as? LinearLayout.LayoutParams)?.topMargin = Ui.dp(ctx, 4) })
        Ui.addRowItem(timeRow, startCol, 1f)
        val endCol = LinearLayout(ctx).apply { orientation = LinearLayout.VERTICAL }
        endCol.addView(Ui.text(ctx, "Kết thúc (HH:mm):", 11f, AppColors.TEXT_SUB, bold = true))
        endCol.addView(Ui.editText(ctx, fmtMin(config.scheduleEndMinute), "23:00", InputType.TYPE_CLASS_DATETIME) { v ->
            val parsed = parseMin(v, config.scheduleEndMinute)
            if (parsed != config.scheduleEndMinute) {
                config.scheduleEndMinute = parsed
                SharedStore.saveConfig(config)
            }
        }.apply { (layoutParams as? LinearLayout.LayoutParams)?.topMargin = Ui.dp(ctx, 4) })
        Ui.addRowItem(timeRow, endCol, 1f, 10)
        schedCard.addView(timeRow)
        schedCard.addView(Ui.text(ctx, "Khung giờ ${fmtMin(config.scheduleStartMinute)} → ${fmtMin(config.scheduleEndMinute)} (hỗ trợ qua đêm)", 11f, AppColors.CYAN, bold = true, mono = true).apply {
            setPadding(0, Ui.dp(ctx, 6), 0, 0)
        })
    }
    root.addView(schedCard)

    // ==================== MAGIC V2RAY QUICK CARD ====================
    val magicCard = Ui.card(ctx, 14)
    magicCard.addView(Ui.sectionTitle(ctx, "SPOOF SNI & CHỐNG CHẶN DPI (MAGIC V2RAY)", AppColors.CYAN))
    magicCard.addView(settingsToggleBlock(
        ctx,
        "Tự động Spoof SNI",
        null,
        config.autoSpoofSni
    ) { v ->
        config.autoSpoofSni = v
        SharedStore.saveConfig(config)
        saveConfigAndRefresh()
        rebuildCurrentTab()
    })
    magicCard.addView(settingsToggleBlock(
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
        magicCard.addView(Ui.editText(
            ctx,
            config.spoofSni,
            "Tên miền SNI giả (vd: www.speedtest.com)",
            InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_URI
        ) { value ->
            config.spoofSni = value
            SharedStore.saveConfig(config)
            saveConfigAndRefresh()
        }.apply { (layoutParams as? LinearLayout.LayoutParams)?.topMargin = Ui.dp(ctx, 8) })

        val magicPresets = listOf(
            "Speedtest" to "www.speedtest.com",
            "TikTok" to "m.tiktok.com",
            "YouTube" to "m.youtube.com",
            "Zalo" to "zalo.me",
            "Liên Quân" to "dl.kgvn.garenanow.com",
            "Facebook" to "m.facebook.com"
        )
        val magicChips = magicPresets.map { (label, domain) ->
            val active = XrayBridge.cleanDomainInput(config.spoofSni) == domain
            Ui.chip(ctx, label, active, AppColors.BLUE) {
                config.spoofSni = domain
                SharedStore.saveConfig(config)
                saveConfigAndRefresh()
                rebuildCurrentTab()
            }
        }
        magicCard.addView(Ui.horizontalChips(ctx, magicChips).apply {
            (layoutParams as? LinearLayout.LayoutParams)?.topMargin = Ui.dp(ctx, 8)
        })
    }

    magicCard.addView(Ui.divider(ctx))

    magicCard.addView(settingsToggleBlock(
        ctx,
        "Bật phân mảnh chống DPI (Anti-DPI Fragment)",
        null,
        config.enableTlsFragment
    ) { v ->
        config.enableTlsFragment = v
        SharedStore.saveConfig(config)
        saveConfigAndRefresh()
        rebuildCurrentTab()
    })
    if (config.enableTlsFragment) {
        val fragRow = LinearLayout(ctx).apply {
            orientation = LinearLayout.HORIZONTAL
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                topMargin = Ui.dp(ctx, 8)
            }
        }
        val presets = listOf(
            Triple("Magic Chuẩn", "50-100", "10-20"),
            Triple("Cắt sâu SNI", "1-3, 10-20, 50-100", "10-20"),
            Triple("Nhẹ / Nhanh", "100-200", "5-10")
        )
        for ((label, len, delay) in presets) {
            val chip = settingsFragChip(ctx, label, len, delay, config.fragmentLength == len) {
                config.fragmentLength = len
                config.fragmentInterval = delay
                SharedStore.saveConfig(config)
                saveConfigAndRefresh()
                rebuildCurrentTab()
            }
            fragRow.addView(chip)
        }
        magicCard.addView(fragRow)
    }

    val magicSummaryTv = Ui.text(ctx, "", 11f, AppColors.TEXT_SUB).apply {
        setPadding(0, Ui.dp(ctx, 8), 0, 0)
    }
    magicCard.addView(magicSummaryTv)
    fun updateMagicSummary() {
        val parts = mutableListOf<String>()
        if (config.enableSpoofSni && config.spoofSni.trim().isNotEmpty()) {
            parts.add("SNI giả: ${config.spoofSni.trim()}")
        } else if (config.autoSpoofSni) {
            parts.add("Tự động Spoof SNI")
        }
        if (config.enableTlsFragment) {
            parts.add("Fragment: ${config.fragmentPackets} (${config.fragmentLength})")
        }
        val status = if (parts.isEmpty()) "Đang tắt" else parts.joinToString(" • ")
        magicSummaryTv.text = "Trạng thái: $status. Tinh chỉnh chi tiết (Phương thức Spoof, verifyPeerCertByName, packets 1-3, maxSplit) ở tab Quy tắc."
    }
    updateMagicSummary()
    liveUpdaters.add { updateMagicSummary() }
    root.addView(magicCard)

    // ==================== SPEEDTEST CARD ====================
    val speedCard = Ui.card(ctx, 14)
    speedCard.addView(Ui.sectionTitle(ctx, "ĐO TỐC ĐỘ MẠNG (DOWNLOAD SPEEDTEST)"))
    val speedValTv = UiX.centerText(ctx, "-- Mbps", 26f, AppColors.CYAN, bold = true, mono = true).apply {
        setPadding(0, Ui.dp(ctx, 6), 0, Ui.dp(ctx, 6))
    }
    speedCard.addView(speedValTv)
    val speedPb = ProgressBar(ctx, null, android.R.attr.progressBarStyleHorizontal).apply {
        max = 1000
        progressTintList = ColorStateList.valueOf(AppColors.CYAN)
        layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, Ui.dp(ctx, 14))
    }
    speedCard.addView(speedPb)
    val speedInfoTv = Ui.text(ctx, "Bấm Bắt đầu để đo tốc độ tải xuống thực tế qua đường truyền hiện tại.", 11f, AppColors.TEXT_SUB).apply {
        setPadding(0, Ui.dp(ctx, 6), 0, 0)
    }
    speedCard.addView(speedInfoTv)
    val speedBtn = Ui.actionButton(ctx, "▶ Bắt đầu đo tốc độ", AppColors.BLUE, heightDp = 38, textSizeSp = 12f) {
        toggleSpeedtest()
    }
    (speedBtn.layoutParams as? LinearLayout.LayoutParams)?.topMargin = Ui.dp(ctx, 10)
    speedCard.addView(speedBtn)
    fun updateSpeedUi() {
        val mbps = speedtestMbps
        speedValTv.text = when {
            mbps != null -> String.format(Locale.US, "%.1f Mbps", mbps)
            isSpeedtesting -> "Đang đo..."
            else -> "-- Mbps"
        }
        speedPb.progress = (speedtestProgress.coerceIn(0.0, 1.0) * 1000).toInt()
        speedInfoTv.text = speedtestInfo.ifEmpty { "Bấm Bắt đầu để đo tốc độ tải xuống thực tế qua đường truyền hiện tại." }
        speedBtn.text = if (isSpeedtesting) "■ Dừng đo tốc độ" else "▶ Bắt đầu đo tốc độ"
        speedBtn.background = Ui.roundedBg(ctx, if (isSpeedtesting) AppColors.RED else AppColors.BLUE, 9)
    }
    updateSpeedUi()
    liveUpdaters.add { updateSpeedUi() }
    root.addView(speedCard)

    // ==================== SERVICE UNLOCK CHECK CARD ====================
    val svcCard = Ui.card(ctx, 14)
    val svcTop = Ui.hRow(ctx)
    Ui.addRowItem(svcTop, Ui.sectionTitle(ctx, "KIỂM TRA CHẶN DỊCH VỤ (GOOGLE / YOUTUBE / TIKTOK / CHATGPT / TELEGRAM)"), 1f)
    val svcBtn = Ui.smallButton(ctx, if (isCheckingServices) "Đang kiểm tra..." else "▶ Kiểm tra", AppColors.BLUE, AppColors.TEXT_MAIN, 30) {
        runServiceUnlockCheck()
    }
    svcTop.addView(svcBtn)
    svcCard.addView(svcTop)
    val svcContainer = LinearLayout(ctx).apply {
        orientation = LinearLayout.VERTICAL
        layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
            topMargin = Ui.dp(ctx, 4)
        }
    }
    svcCard.addView(svcContainer)
    fun updateServicesUi() {
        svcBtn.text = if (isCheckingServices) "Đang kiểm tra..." else "▶ Kiểm tra"
        svcContainer.removeAllViews()
        if (serviceResults.isEmpty()) {
            svcContainer.addView(Ui.text(
                ctx,
                if (isCheckingServices) "Đang kiểm tra 5 dịch vụ..." else "Bấm Kiểm tra để xem dịch vụ nào bị chặn qua đường truyền hiện tại.",
                11f,
                AppColors.TEXT_SUB
            ).apply { setPadding(0, Ui.dp(ctx, 6), 0, 0) })
            return
        }
        for (item in serviceResults) {
            val r = LinearLayout(ctx).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER_VERTICAL
                layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                    topMargin = Ui.dp(ctx, 6)
                }
            }
            r.addView(Ui.text(ctx, item.name, 12f, AppColors.TEXT_MAIN, bold = true), LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f))
            val statusText: String
            val statusColor: Int
            when (val s = item.status) {
                is ServiceStatus.Ok -> { statusText = "✓ THÔNG (${s.ms} ms)"; statusColor = AppColors.EMERALD }
                is ServiceStatus.Restricted -> { statusText = "⚠ BỊ CHẶN (403/451)"; statusColor = AppColors.AMBER }
                is ServiceStatus.Unreachable -> { statusText = "✕ KHÔNG KẾT NỐI"; statusColor = AppColors.RED }
            }
            r.addView(Ui.text(ctx, statusText, 11f, statusColor, bold = true, mono = true).apply {
                gravity = Gravity.END
                layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1.4f)
            })
            svcContainer.addView(r)
        }
    }
    updateServicesUi()
    liveUpdaters.add { updateServicesUi() }
    root.addView(svcCard)

    // ==================== BACKUP & RESTORE CARD ====================
    val backupCard = Ui.card(ctx, 14)
    backupCard.addView(Ui.sectionTitle(ctx, "SAO LƯU & KHÔI PHỤC (MÁY CHỦ + SUB + QUY TẮC)"))
    val bRow1 = Ui.hRow(ctx).apply { setPadding(0, Ui.dp(ctx, 9), 0, 0) }
    Ui.addRowItem(bRow1, Ui.actionButton(ctx, "📤 Xuất file .json", AppColors.BLUE, heightDp = 38, textSizeSp = 12f) {
        exportBackupFile()
    }, 1f)
    Ui.addRowItem(bRow1, Ui.actionButton(ctx, "📥 Nhập file .json", AppColors.EMERALD, heightDp = 38, textSizeSp = 12f) {
        importBackupFile()
    }, 1f, 8)
    backupCard.addView(bRow1)
    val bRow2 = Ui.hRow(ctx).apply { setPadding(0, Ui.dp(ctx, 8), 0, 0) }
    Ui.addRowItem(bRow2, Ui.actionButton(ctx, "📋 Copy JSON Backup", AppColors.PILL_DARK, AppColors.CYAN, heightDp = 34, textSizeSp = 11f) {
        copyBackupClipboard()
    }, 1f)
    Ui.addRowItem(bRow2, Ui.actionButton(ctx, "📥 Khôi phục từ Clipboard", AppColors.PILL_DARK, AppColors.TEXT_MAIN, heightDp = 34, textSizeSp = 11f) {
        pasteBackupClipboard()
    }, 1f, 8)
    backupCard.addView(bRow2)

    backupCard.addView(Ui.divider(ctx))
    backupCard.addView(Ui.sectionTitle(ctx, "🔐 SAO LƯU MÃ HÓA AES-256 BẰNG MẬT KHẨU (iOS ↔ ANDROID)", AppColors.CYAN))
    val encPwdEt = Ui.editText(ctx, backupPasswordDraft, "Nhập mật khẩu mã hóa / giải mã backup", InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD) { v ->
        backupPasswordDraft = v
    }.apply { (layoutParams as? LinearLayout.LayoutParams)?.topMargin = Ui.dp(ctx, 8) }
    backupCard.addView(encPwdEt)
    val bRow3 = Ui.hRow(ctx).apply { setPadding(0, Ui.dp(ctx, 8), 0, 0) }
    Ui.addRowItem(bRow3, Ui.actionButton(ctx, "🔐 Copy mã hóa AES-256", AppColors.BLUE, heightDp = 34, textSizeSp = 11f) {
        copyEncryptedBackupClipboard(backupPasswordDraft)
    }, 1f)
    Ui.addRowItem(bRow3, Ui.actionButton(ctx, "🔓 Giải mã & Khôi phục", AppColors.EMERALD, heightDp = 34, textSizeSp = 11f) {
        restoreEncryptedBackupClipboard(backupPasswordDraft)
    }, 1f, 8)
    backupCard.addView(bRow3)
    root.addView(backupCard)

    // ==================== SHORTCUTS URL SCHEME CARD ====================
    val scCard = Ui.card(ctx, 14)
    scCard.addView(Ui.sectionTitle(ctx, "PHÍM TẮT & TỰ ĐỘNG HÓA (URL SCHEME / SHORTCUTS)"))
    scCard.addView(Ui.text(ctx, "Dùng Tasker, MacroDroid, Bixby Routines hoặc icon phím tắt để bật/tắt VPN nhanh:", 11f, AppColors.TEXT_SUB).apply {
        setPadding(0, Ui.dp(ctx, 6), 0, Ui.dp(ctx, 4))
    })
    val schemes = listOf(
        "Bật VPN ngay" to "proxyan://connect",
        "Tự chọn node nhanh nhất & nối" to "proxyan://fast",
        "Ngắt kết nối VPN" to "proxyan://disconnect",
        "Đảo Bật / Tắt VPN" to "proxyan://toggle",
        "Chuyển chế độ Bỏ qua VN" to "proxyan://mode?type=vn"
    )
    for ((title, url) in schemes) {
        val r = LinearLayout(ctx).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            background = Ui.roundedBg(ctx, AppColors.BG_DARK, 8)
            setPadding(Ui.dp(ctx, 9), Ui.dp(ctx, 7), Ui.dp(ctx, 7), Ui.dp(ctx, 7))
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                topMargin = Ui.dp(ctx, 5)
            }
        }
        val col = LinearLayout(ctx).apply { orientation = LinearLayout.VERTICAL }
        col.addView(Ui.text(ctx, title, 12f, AppColors.TEXT_MAIN, bold = true))
        col.addView(Ui.text(ctx, url, 11f, AppColors.CYAN, mono = true))
        Ui.addRowItem(r, col, 1f)
        r.addView(Ui.smallButton(ctx, "Copy", AppColors.PILL_DARK, AppColors.TEXT_MAIN, 28) {
            copyToClipboard("Proxyan Shortcut", url, "✓ Đã copy $url")
        })
        scCard.addView(r)
    }
    root.addView(scCard)

    // ==================== UPDATE CARD ====================
    val upCard = Ui.card(ctx, 14)
    val upTop = Ui.hRow(ctx)
    Ui.addRowItem(upTop, Ui.sectionTitle(ctx, "CẬP NHẬT ỨNG DỤNG (v$currentVersion)"), 1f)
    val checkBtn = Ui.smallButton(ctx, if (isCheckingUpdate) "Đang kiểm tra..." else "🔄 Kiểm tra ngay", AppColors.PILL_DARK, AppColors.CYAN, 28) {
        checkForUpdates(false)
    }
    upTop.addView(checkBtn)
    upCard.addView(upTop)
    upCard.addView(Ui.text(ctx, "Core: Xray $xrayVersion • Android VpnService + libXray", 11f, AppColors.EMERALD, mono = true).apply {
        setPadding(0, Ui.dp(ctx, 6), 0, 0)
    })
    val upStatusTv = Ui.text(ctx, "", 12f, AppColors.TEXT_SUB).apply {
        setPadding(0, Ui.dp(ctx, 6), 0, 0)
    }
    upCard.addView(upStatusTv)
    val upPb = ProgressBar(ctx, null, android.R.attr.progressBarStyleHorizontal).apply {
        max = 1000
        progressTintList = ColorStateList.valueOf(AppColors.EMERALD)
        layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, Ui.dp(ctx, 12)).apply {
            topMargin = Ui.dp(ctx, 6)
        }
        visibility = View.GONE
    }
    upCard.addView(upPb)
    val upProgressTv = Ui.text(ctx, "", 11f, AppColors.CYAN, mono = true).apply {
        setPadding(0, Ui.dp(ctx, 4), 0, 0)
        visibility = View.GONE
    }
    upCard.addView(upProgressTv)
    val upActionTv = Ui.text(ctx, "", 12f, AppColors.CYAN).apply {
        setPadding(0, Ui.dp(ctx, 4), 0, 0)
    }
    upCard.addView(upActionTv)
    val upBtnRow = Ui.hRow(ctx).apply { setPadding(0, Ui.dp(ctx, 8), 0, 0) }
    val dlApkBtn = Ui.actionButton(ctx, "⬇ Tải & Cài APK mới", AppColors.EMERALD, heightDp = 36, textSizeSp = 12f) {
        if (updateInfo != null) {
            openUpdateDownload()
        } else {
            openExternalUrl(ctx, "https://github.com/tomngoac-alt/proxyan-ios/releases")
        }
    }
    Ui.addRowItem(upBtnRow, dlApkBtn, 1f)
    Ui.addRowItem(upBtnRow, Ui.actionButton(ctx, "🌐 Trang GitHub (iOS + Android)", AppColors.BLUE, heightDp = 36, textSizeSp = 11f) {
        val info = updateInfo
        if (info != null) {
            openReleasePage()
        } else {
            openExternalUrl(ctx, "https://github.com/tomngoac-alt/proxyan-ios/releases")
        }
    }, 1.25f, 8)
    upCard.addView(upBtnRow)

    fun updateUpdateUi() {
        upStatusTv.text = updateStatus
        upStatusTv.setTextColor(if (updateInfo != null) AppColors.EMERALD else AppColors.TEXT_SUB)
        upPb.visibility = if (isDownloadingUpdate) View.VISIBLE else View.GONE
        upPb.progress = (updateDownloadProgress.coerceIn(0.0, 1.0) * 1000).toInt()
        upProgressTv.visibility = if (isDownloadingUpdate || updateDownloadBytesText.isNotEmpty()) View.VISIBLE else View.GONE
        upProgressTv.text = updateDownloadBytesText
        upActionTv.text = updateActionMessage
        upActionTv.visibility = if (updateActionMessage.isNotEmpty()) View.VISIBLE else View.GONE
        checkBtn.text = if (isCheckingUpdate) "Đang kiểm tra..." else "🔄 Kiểm tra ngay"
        dlApkBtn.text = if (isDownloadingUpdate) "■ Hủy tải APK" else "⬇ Tải & Cài đặt APK mới (Trong App)"
        dlApkBtn.background = Ui.roundedBg(ctx, if (isDownloadingUpdate) AppColors.RED else AppColors.EMERALD, 9)
    }
    updateUpdateUi()
    liveUpdaters.add { updateUpdateUi() }
    root.addView(upCard)

    // ==================== SUBSCRIPTION QUOTAS ====================
    val groupsWithQuota = subGroups.filter { it.quota != null }
    if (groupsWithQuota.isNotEmpty()) {
        val quotaCard = Ui.card(ctx, 14)
        quotaCard.addView(Ui.sectionTitle(ctx, "HẠN MỨC CÁC GÓI SUBSCRIPTION"))
        val df = SimpleDateFormat("dd/MM/yyyy", Locale.US)
        for (grp in groupsWithQuota) {
            val q = grp.quota ?: continue
            val box = LinearLayout(ctx).apply {
                orientation = LinearLayout.VERTICAL
                background = Ui.roundedBg(ctx, AppColors.PILL_DARK, 9)
                setPadding(Ui.dp(ctx, 10), Ui.dp(ctx, 8), Ui.dp(ctx, 10), Ui.dp(ctx, 8))
                layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                    topMargin = Ui.dp(ctx, 8)
                }
            }
            box.addView(Ui.text(ctx, grp.name, 13f, AppColors.EMERALD, bold = true))
            if (q.total != null && q.total!! > 0) {
                val used = (q.upload ?: 0L) + (q.download ?: 0L)
                box.addView(Ui.text(ctx, "Đã dùng: ${SharedStore.formatBytes(used)} / ${SharedStore.formatBytes(q.total!!)}", 12f, AppColors.TEXT_MAIN, bold = true, mono = true))
            }
            if (q.expireEpoch != null && q.expireEpoch!! > 0) {
                box.addView(Ui.text(ctx, "Hết hạn: ${df.format(Date((q.expireEpoch!! * 1000).toLong()))}", 11f, AppColors.CYAN))
            }
            quotaCard.addView(box)
        }
        root.addView(quotaCard)
    }

    // ==================== TRAFFIC STATS ====================
    val trCard = Ui.card(ctx, 14)
    val trTop = Ui.hRow(ctx)
    Ui.addRowItem(trTop, Ui.sectionTitle(ctx, "THỐNG KÊ DUNG LƯỢNG"), 1f)
    trTop.addView(Ui.smallButton(ctx, "Đặt lại tổng", AppColors.PILL_DARK, AppColors.RED, 28) {
        SharedStore.resetLifetimeTraffic()
        refreshLiveLabels()
        toast("Đã đặt lại tổng dung lượng")
    })
    trCard.addView(trTop)
    val trRow = Ui.hRow(ctx).apply { setPadding(0, Ui.dp(ctx, 10), 0, 0) }
    val sCol = LinearLayout(ctx).apply { orientation = LinearLayout.VERTICAL }
    sCol.addView(Ui.text(ctx, "Phiên hiện tại", 11f, AppColors.TEXT_SUB))
    val sessionValTv = Ui.text(ctx, "0 B", 16f, AppColors.TEXT_MAIN, bold = true)
    val sessionSubTv = Ui.text(ctx, "↑ 0 B  ↓ 0 B", 11f, AppColors.TEXT_SUB)
    sCol.addView(sessionValTv)
    sCol.addView(sessionSubTv)
    Ui.addRowItem(trRow, sCol, 1f)
    val lCol = LinearLayout(ctx).apply { orientation = LinearLayout.VERTICAL; gravity = Gravity.END }
    lCol.addView(Ui.text(ctx, "Tổng tích lũy", 11f, AppColors.TEXT_SUB).apply { gravity = Gravity.END })
    val lifeValTv = Ui.text(ctx, "0 B", 16f, AppColors.EMERALD, bold = true).apply { gravity = Gravity.END }
    val lifeSubTv = Ui.text(ctx, "↑ 0 B  ↓ 0 B", 11f, AppColors.TEXT_SUB, mono = true).apply { gravity = Gravity.END }
    lCol.addView(lifeValTv)
    lCol.addView(lifeSubTv)
    Ui.addRowItem(trRow, lCol, 1f, 8)
    trCard.addView(trRow)

    // v7.0: Today / 7d / 30d daily traffic stats strip
    val dayRow = Ui.hRow(ctx).apply { setPadding(0, Ui.dp(ctx, 8), 0, 0) }
    fun makeDayBox(label: String, color: Int): Pair<LinearLayout, TextView> {
        val box = LinearLayout(ctx).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            background = Ui.roundedBg(ctx, AppColors.PILL_DARK, 8)
            setPadding(Ui.dp(ctx, 6), Ui.dp(ctx, 6), Ui.dp(ctx, 6), Ui.dp(ctx, 6))
        }
        box.addView(Ui.text(ctx, label, 9f, AppColors.TEXT_SUB, bold = true).apply { gravity = Gravity.CENTER })
        val tv = Ui.text(ctx, "0 B", 11.5f, color, bold = true, mono = true).apply { gravity = Gravity.CENTER }
        box.addView(tv)
        return box to tv
    }
    val (todayBox, todayValTv) = makeDayBox("HÔM NAY", AppColors.CYAN)
    val (d7Box, d7ValTv) = makeDayBox("7 NGÀY", AppColors.TEXT_MAIN)
    val (d30Box, d30ValTv) = makeDayBox("30 NGÀY", AppColors.EMERALD)
    Ui.addRowItem(dayRow, todayBox, 1f)
    Ui.addRowItem(dayRow, d7Box, 1f, 6)
    Ui.addRowItem(dayRow, d30Box, 1f, 6)
    trCard.addView(dayRow)

    // v7.0: Daily Data Limit Guard presets
    trCard.addView(Ui.text(ctx, "Hạn mức Data mỗi ngày (cảnh báo / tự ngắt):", 11f, AppColors.TEXT_SUB, bold = true).apply {
        setPadding(0, Ui.dp(ctx, 10), 0, Ui.dp(ctx, 4))
    })
    val limitPresets = listOf("Tắt" to 0, "1 GB" to 1024, "3 GB" to 3072, "5 GB" to 5120, "10 GB" to 10240)
    val limitChips = limitPresets.map { (lbl, mb) ->
        Ui.chip(ctx, lbl, config.dailyDataLimitMB == mb, AppColors.BLUE) {
            config.dailyDataLimitMB = mb
            SharedStore.saveConfig(config)
            saveConfigAndRefresh()
            rebuildCurrentTab()
        }
    }
    trCard.addView(Ui.horizontalChips(ctx, limitChips))
    if (config.dailyDataLimitMB > 0) {
        trCard.addView(settingsToggleBlock(
            ctx,
            "🛑 Tự ngắt VPN khi vượt hạn mức ngày (${config.dailyDataLimitMB} MB)",
            null,
            config.autoStopOnDataLimit
        ) { v ->
            config.autoStopOnDataLimit = v
            SharedStore.saveConfig(config)
            saveConfigAndRefresh()
        })
    }

    fun updateTrafficUi() {
        val su = VpnManager.sessionUp
        val sd = VpnManager.sessionDown
        sessionValTv.text = SharedStore.formatBytes(su + sd)
        sessionSubTv.text = "↑ ${SharedStore.formatBytes(su)}  ↓ ${SharedStore.formatBytes(sd)}"
        val lu = SharedStore.lifetimeUp
        val ld = SharedStore.lifetimeDown
        lifeValTv.text = SharedStore.formatBytes(lu + ld)
        lifeSubTv.text = "↑ ${SharedStore.formatBytes(lu)}  ↓ ${SharedStore.formatBytes(ld)}"
        todayValTv.text = SharedStore.formatBytes(SharedStore.todayTrafficBytes())
        d7ValTv.text = SharedStore.formatBytes(SharedStore.lastDaysTrafficBytes(7))
        d30ValTv.text = SharedStore.formatBytes(SharedStore.lastDaysTrafficBytes(30))
    }
    updateTrafficUi()
    liveUpdaters.add { updateTrafficUi() }
    root.addView(trCard)

    // ==================== IP CLEANLINESS SCORE & DEEP UNLOCK (v7.0) ====================
    val ipQualCard = Ui.card(ctx, 14)
    ipQualCard.addView(Ui.sectionTitle(ctx, "🌐 KIỂM TRA IP SẠCH & MỞ KHÓA DỊCH VỤ (v7.0)", AppColors.EMERALD))
    val ipQualBtn = Ui.actionButton(
        ctx,
        if (isCheckingIpQuality) "⏳ Đang chấm điểm IP & kiểm tra AI/Netflix/TikTok..." else "🌐 Kiểm tra IP Sạch & Mở khóa (AI • Netflix • TikTok)",
        AppColors.EMERALD,
        heightDp = 38,
        textSizeSp = 12f
    ) {
        if (!isCheckingIpQuality) runIpQualityCheck()
    }
    (ipQualBtn.layoutParams as? LinearLayout.LayoutParams)?.topMargin = Ui.dp(ctx, 8)
    ipQualCard.addView(ipQualBtn)
    val ipQualBox = LinearLayout(ctx).apply {
        orientation = LinearLayout.VERTICAL
        layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
            topMargin = Ui.dp(ctx, 8)
        }
    }
    ipQualCard.addView(ipQualBox)
    fun renderIpQual() {
        ipQualBtn.text = if (isCheckingIpQuality) "⏳ Đang chấm điểm IP & kiểm tra AI/Netflix/TikTok..." else "🌐 Kiểm tra IP Sạch & Mở khóa (AI • Netflix • TikTok)"
        ipQualBox.removeAllViews()
        val rep = ipQualityReport
        if (rep == null) {
            ipQualBox.addView(Ui.text(
                ctx,
                if (isCheckingIpQuality) "Đang phân loại IP dân cư/Datacenter và kiểm tra ChatGPT, Claude, Gemini, Netflix Full/Originals, TikTok..." else "Bấm để chấm điểm độ sạch IP (0–100) và kiểm tra mở khóa AI, Netflix, TikTok, YouTube, Telegram.",
                11f,
                AppColors.TEXT_SUB
            ))
            return
        }
        val hdr = Ui.hRow(ctx)
        Ui.addRowItem(hdr, Ui.text(ctx, rep.ipTypeLabel, 12f, if (rep.isCleanResidential) AppColors.EMERALD else AppColors.AMBER, bold = true), 1f)
        val scoreBg = when {
            rep.score >= 80 -> AppColors.EMERALD
            rep.score >= 60 -> AppColors.AMBER
            else -> AppColors.RED
        }
        hdr.addView(TextView(ctx).apply {
            text = "Điểm sạch: ${rep.score}/100"
            setTextColor(AppColors.TEXT_MAIN)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 11f)
            setTypeface(android.graphics.Typeface.MONOSPACE, android.graphics.Typeface.BOLD)
            background = Ui.roundedBg(ctx, scoreBg, 6)
            setPadding(Ui.dp(ctx, 8), Ui.dp(ctx, 3), Ui.dp(ctx, 8), Ui.dp(ctx, 3))
        })
        ipQualBox.addView(hdr)
        ipQualBox.addView(Ui.text(ctx, "${rep.ip} • ${rep.country}${if (rep.isp.isEmpty()) "" else " • ${rep.isp}"}", 10.5f, AppColors.TEXT_SUB, mono = true).apply {
            setPadding(0, Ui.dp(ctx, 4), 0, Ui.dp(ctx, 4))
        })
        fun qLine(title: String, value: String, color: Int) {
            val r = Ui.hRow(ctx).apply { setPadding(0, Ui.dp(ctx, 3), 0, 0) }
            Ui.addRowItem(r, Ui.text(ctx, title, 11f, AppColors.TEXT_SUB, bold = true), 0.7f)
            Ui.addRowItem(r, Ui.text(ctx, value, 11f, color, bold = true), 1.6f, 6)
            ipQualBox.addView(r)
        }
        qLine("Netflix", rep.netflixStatus, if (rep.netflixStatus.startsWith("✓")) AppColors.EMERALD else AppColors.AMBER)
        qLine("AI", rep.aiSummary, if (rep.aiSummary.startsWith("✓")) AppColors.EMERALD else AppColors.RED)
        qLine("TikTok", rep.tiktokStatus, if (rep.tiktokStatus.startsWith("✓")) AppColors.EMERALD else AppColors.AMBER)
        val svcChips = rep.services.map { svc ->
            val ok = svc.status is ServiceStatus.Ok
            Ui.chip(ctx, "${if (ok) "✓" else "✕"} ${svc.name.replace(" AI", "")}", ok, AppColors.EMERALD) {}
        }
        ipQualBox.addView(Ui.horizontalChips(ctx, svcChips).apply {
            (layoutParams as? LinearLayout.LayoutParams)?.topMargin = Ui.dp(ctx, 6)
        })
    }
    renderIpQual()
    liveUpdaters.add { renderIpQual() }
    root.addView(ipQualCard)

    // ==================== DIAGNOSTICS ====================
    val diagCard = Ui.card(ctx, 14)
    diagCard.addView(Ui.sectionTitle(ctx, "CHẨN ĐOÁN HỆ THỐNG"))
    diagCard.addView(Ui.text(ctx, "Core: Xray $xrayVersion (libXray Android)", 11f, AppColors.EMERALD, mono = true).apply {
        setPadding(0, Ui.dp(ctx, 6), 0, 0)
    })
    val wifi = NetworkDiagnostics.detectWifiSubnet(ctx)
    diagCard.addView(Ui.text(ctx, "Wi-Fi Android: ${wifi?.deviceIp ?: "Đang dùng 4G / Chưa nối Wi-Fi"}", 11f, AppColors.TEXT_MAIN, mono = true).apply {
        setPadding(0, Ui.dp(ctx, 4), 0, 0)
    })
    diagCard.addView(Ui.text(ctx, "Gateway Hotspot: ${wifi?.suggestedGatewayIp ?: "--"}", 11f, AppColors.CYAN, mono = true).apply {
        setPadding(0, Ui.dp(ctx, 2), 0, 0)
    })
    diagCard.addView(Ui.text(ctx, "Tự hồi phục đổi mạng (Wi-Fi/4G) & DNS Bootstrap: Đang bật", 11f, AppColors.EMERALD).apply {
        setPadding(0, Ui.dp(ctx, 4), 0, 0)
    })
    diagCard.addView(Ui.text(ctx, "Ngắt gần nhất: ${VpnManager.lastDisconnectReason}", 11f, AppColors.TEXT_SUB).apply {
        setPadding(0, Ui.dp(ctx, 4), 0, 0)
    })
    diagCard.addView(Ui.actionButton(ctx, "♻️ Reset cache DNS / kết nối", AppColors.PILL_DARK, AppColors.CYAN, heightDp = 34, textSizeSp = 12f) {
        resetConnections()
    }.apply { (layoutParams as? LinearLayout.LayoutParams)?.topMargin = Ui.dp(ctx, 8) })
    root.addView(diagCard)

    // ==================== ONE-TAP FULL DIAGNOSTICS (v5.6) ====================
    val fullDiagCard = Ui.card(ctx, 14)
    fullDiagCard.addView(Ui.sectionTitle(ctx, "🩺 CHẨN ĐOÁN TOÀN DIỆN 1 CHẠM (v5.6)", AppColors.CYAN))
    val fullDiagBtn = Ui.actionButton(
        ctx,
        if (isRunningDiagnostics) "⏳ Đang chẩn đoán toàn diện..." else "🩺 Chẩn đoán toàn diện (IPv4/6 • DNS • UDP • MTU • Nhà mạng)",
        AppColors.BLUE,
        heightDp = 38,
        textSizeSp = 12f
    ) {
        if (!isRunningDiagnostics) runFullDiagnostics()
    }
    (fullDiagBtn.layoutParams as? LinearLayout.LayoutParams)?.topMargin = Ui.dp(ctx, 8)
    fullDiagCard.addView(fullDiagBtn)
    val fullDiagBox = LinearLayout(ctx).apply {
        orientation = LinearLayout.VERTICAL
        layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
            topMargin = Ui.dp(ctx, 8)
        }
    }
    fullDiagCard.addView(fullDiagBox)
    fun renderFullDiag() {
        fullDiagBtn.text = if (isRunningDiagnostics) "⏳ Đang chẩn đoán toàn diện..." else "🩺 Chẩn đoán toàn diện (IPv4/6 • DNS • UDP • MTU • Nhà mạng)"
        fullDiagBox.removeAllViews()
        val d = fullDiagnostics
        if (d == null) {
            fullDiagBox.addView(Ui.text(
                ctx,
                if (isRunningDiagnostics) "Đang kiểm tra IPv4/IPv6, DNS leak, UDP STUN, MTU và nhà mạng..." else "Bấm Chẩn đoán để xem tổng hợp IPv4/6, DNS, UDP, MTU, nhà mạng và độ trễ 1.1.1.1",
                11f,
                AppColors.TEXT_SUB
            ))
            return
        }
        fun diagLine(title: String, value: String, color: Int) {
            val row = Ui.hRow(ctx).apply { setPadding(0, Ui.dp(ctx, 4), 0, 0) }
            Ui.addRowItem(row, Ui.text(ctx, title, 11f, AppColors.TEXT_SUB, bold = true), 0.75f)
            Ui.addRowItem(row, Ui.text(ctx, value, 11f, color, bold = true, mono = true), 1.6f, 6)
            fullDiagBox.addView(row)
        }
        diagLine("IPv4 / Nhà mạng", if (d.carrierText.isEmpty()) d.ipv4 else "${d.ipv4} • ${d.carrierText}", AppColors.TEXT_MAIN)
        diagLine("IPv6 Leak", d.ipv6Status, if (d.isIpv6Leaking) AppColors.AMBER else AppColors.EMERALD)
        diagLine("DNS", d.dnsResolverText, if (d.isDnsSafe) AppColors.EMERALD else AppColors.AMBER)
        diagLine("UDP / STUN", d.udpStatusText, if (d.isUdpOk) AppColors.EMERALD else AppColors.AMBER)
        diagLine("MTU đường truyền", d.mtuText, AppColors.CYAN)
        d.latencyMs?.let { lat ->
            diagLine("Ping 1.1.1.1:443", "$lat ms", if (lat < 150) AppColors.EMERALD else AppColors.AMBER)
        }
        val rec = d.recommendedMtu
        if (rec != null && rec != config.mtu) {
            val applyMtu = Ui.smallButton(ctx, "Áp dụng MTU khuyến nghị $rec", AppColors.EMERALD, AppColors.TEXT_MAIN, 30) {
                config.mtu = rec
                SharedStore.saveConfig(config)
                VpnManager.infoBanner = "✓ Đã áp MTU khuyến nghị $rec"
                rebuildCurrentTab()
            }
            (applyMtu.layoutParams as? LinearLayout.LayoutParams)?.topMargin = Ui.dp(ctx, 8)
            fullDiagBox.addView(applyMtu)
        }
    }
    renderFullDiag()
    liveUpdaters.add { renderFullDiag() }
    root.addView(fullDiagCard)

    // ==================== LOGS ====================
    val logCard = Ui.card(ctx, 14)
    val logTop = Ui.hRow(ctx)
    Ui.addRowItem(logTop, Ui.sectionTitle(ctx, "NHẬT KÝ GẦN ĐÂY"), 1f)
    logTop.addView(Ui.smallButton(ctx, "Copy", AppColors.PILL_DARK, AppColors.CYAN, 28) {
        copyToClipboard("Proxyan Logs", logsText, "✓ Đã copy nhật ký")
    })
    logTop.addView(Ui.smallButton(ctx, "Xóa", AppColors.PILL_DARK, AppColors.RED, 28) {
        SharedStore.clearLogs()
        logsText = SharedStore.readLogs()
        rebuildCurrentTab()
    }.apply { Ui.setMargins(this, 6, 0, 0, 0) })
    logCard.addView(logTop)
    logCard.addView(Ui.text(ctx, logsText, 10.5f, AppColors.TEXT_SUB, mono = true).apply {
        setPadding(0, Ui.dp(ctx, 8), 0, 0)
    })
    root.addView(logCard)

    // ==================== ABOUT ====================
    val aboutCard = Ui.card(ctx, 14)
    aboutCard.addView(Ui.sectionTitle(ctx, "VỀ ỨNG DỤNG"))
    aboutCard.addView(Ui.text(
        ctx,
        "Proxyan Client v$currentVersion — Bản Android dùng chung bộ tính năng với iOS: Xray-core (VLESS/VMess/Trojan/SS/HY2/WG) + SOCKS5/HTTP, VpnService TUN toàn thiết bị, Spoof SNI & chống chặn DPI kiểu Magic V2Ray (FinalMask Fragment), nhập Clash YAML/Sub/QR, Speedtest, kiểm tra chặn dịch vụ, sao lưu & phím tắt proxyan://.",
        11f,
        AppColors.TEXT_SUB
    ).apply { setPadding(0, Ui.dp(ctx, 6), 0, 0) })
    root.addView(aboutCard)

    scroll.setOnScrollChangeListener { _, _, scrollY, _, _ -> ScrollMemory.settings = scrollY }
    scroll.post { scroll.scrollTo(0, ScrollMemory.settings) }
    return scroll
}

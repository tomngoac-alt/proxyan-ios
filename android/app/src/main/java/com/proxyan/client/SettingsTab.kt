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
    fun updateTrafficUi() {
        val su = VpnManager.sessionUp
        val sd = VpnManager.sessionDown
        sessionValTv.text = SharedStore.formatBytes(su + sd)
        sessionSubTv.text = "↑ ${SharedStore.formatBytes(su)}  ↓ ${SharedStore.formatBytes(sd)}"
        val lu = SharedStore.lifetimeUp
        val ld = SharedStore.lifetimeDown
        lifeValTv.text = SharedStore.formatBytes(lu + ld)
        lifeSubTv.text = "↑ ${SharedStore.formatBytes(lu)}  ↓ ${SharedStore.formatBytes(ld)}"
    }
    updateTrafficUi()
    liveUpdaters.add { updateTrafficUi() }
    root.addView(trCard)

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

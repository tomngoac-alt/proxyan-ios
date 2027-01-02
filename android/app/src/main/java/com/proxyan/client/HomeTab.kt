package com.proxyan.client

import android.app.AlertDialog
import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Typeface
import android.text.InputType
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.EditText
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

fun MainActivity.buildHomeTab(): View {
    val ctx = this
    val (scroll, root) = Ui.tabScroll(ctx)

    // ==================== HERO / STATUS CARD ====================
    val hero = Ui.card(ctx, 14)

    val topRow = Ui.hRow(ctx)
    Ui.addRowItem(topRow, Ui.text(ctx, "PROXYAN CLIENT", 12f, AppColors.CYAN, bold = true), 1f)
    topRow.addView(Ui.text(ctx, "v$currentVersion", 11f, AppColors.TEXT_SUB, mono = true).apply {
        layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT)
    })
    hero.addView(topRow)

    val status = VpnManager.status
    val statusLabel: String
    val statusColor: Int
    when (status) {
        VpnStatus.CONNECTED -> { statusLabel = "● Đã kết nối VPN"; statusColor = AppColors.EMERALD }
        VpnStatus.CONNECTING -> { statusLabel = "◌ Đang kết nối..."; statusColor = AppColors.AMBER }
        VpnStatus.DISCONNECTING -> { statusLabel = "Đang ngắt kết nối..."; statusColor = AppColors.AMBER }
        VpnStatus.ERROR -> { statusLabel = "✕ Lỗi kết nối"; statusColor = AppColors.RED }
        else -> { statusLabel = "○ Chưa kết nối"; statusColor = AppColors.TEXT_SUB }
    }
    hero.addView(UiX.centerText(ctx, statusLabel, 13f, statusColor, bold = true).apply {
        setPadding(0, Ui.dp(ctx, 6), 0, Ui.dp(ctx, 4))
    })

    val isConnected = status == VpnStatus.CONNECTED
    val isBusy = status == VpnStatus.CONNECTING || status == VpnStatus.DISCONNECTING
    val connectColor = if (isConnected || isBusy) AppColors.RED else AppColors.BLUE
    val connectLabel = when {
        isConnected -> "■ Ngắt kết nối VPN"
        isBusy -> "⏳ Đang xử lý..."
        else -> "⚡ Kết nối VPN"
    }
    hero.addView(Ui.actionButton(ctx, connectLabel, connectColor, heightDp = 50, textSizeSp = 15f, radiusDp = 13) {
        toggleVpn()
    })

    val timerTv = UiX.centerText(ctx, "--:--:--", 22f, AppColors.TEXT_MAIN, bold = true, mono = true).apply {
        setPadding(0, Ui.dp(ctx, 8), 0, 0)
    }
    hero.addView(timerTv)
    val speedTv = UiX.centerText(ctx, "", 12f, AppColors.CYAN, bold = true, mono = true).apply {
        setPadding(0, Ui.dp(ctx, 2), 0, Ui.dp(ctx, 2))
    }
    hero.addView(speedTv)
    val statsTv = UiX.centerText(ctx, "", 11f, AppColors.TEXT_SUB, mono = true)
    hero.addView(statsTv)

    // v7.0 Live Speed Graph (Canvas real-time ↑/↓ sparkline)
    val speedGraphWrap = LinearLayout(ctx).apply {
        orientation = LinearLayout.VERTICAL
        background = Ui.roundedBg(ctx, AppColors.PILL_DARK, 9)
        setPadding(Ui.dp(ctx, 8), Ui.dp(ctx, 6), Ui.dp(ctx, 8), Ui.dp(ctx, 6))
        layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
            topMargin = Ui.dp(ctx, 6)
        }
    }
    val graphHdr = Ui.hRow(ctx)
    Ui.addRowItem(graphHdr, Ui.text(ctx, "📈 BIỂU ĐỒ TỐC ĐỘ THỜI GIAN THỰC", 9f, AppColors.TEXT_SUB, bold = true), 1f)
    val graphPeakTv = Ui.text(ctx, "Đỉnh: 0 B/s", 9f, AppColors.TEXT_SUB, mono = true)
    graphHdr.addView(graphPeakTv)
    speedGraphWrap.addView(graphHdr)
    val speedGraphView = LiveSpeedGraphView(ctx).apply {
        layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, Ui.dp(ctx, 44)).apply {
            topMargin = Ui.dp(ctx, 3)
        }
    }
    speedGraphWrap.addView(speedGraphView)
    hero.addView(speedGraphWrap)

    fun updateHeroStats() {
        val st = VpnManager.status
        if (st == VpnStatus.CONNECTED && VpnManager.connectedAtMs > 0) {
            val secs = ((System.currentTimeMillis() - VpnManager.connectedAtMs) / 1000L).toInt()
            timerTv.text = SharedStore.formatDuration(secs)
            speedTv.visibility = View.VISIBLE
            speedTv.text = "↑ ${SharedStore.formatBytes(VpnManager.speedUp)}/s   ↓ ${SharedStore.formatBytes(VpnManager.speedDown)}/s"
            statsTv.text = "Phiên: ↑ ${SharedStore.formatBytes(VpnManager.sessionUp)}  ↓ ${SharedStore.formatBytes(VpnManager.sessionDown)}  •  Tổng: ${SharedStore.formatBytes(SharedStore.lifetimeUp + SharedStore.lifetimeDown)}"
            speedGraphWrap.visibility = View.VISIBLE
            val maxD = VpnManager.speedHistoryDown.maxOrNull() ?: 0L
            val maxU = VpnManager.speedHistoryUp.maxOrNull() ?: 0L
            val peak = maxOf(1024L, maxOf(maxD, maxU))
            graphPeakTv.text = "Đỉnh: ${SharedStore.formatBytes(peak)}/s"
            speedGraphView.updateSamples(VpnManager.speedHistoryDown, VpnManager.speedHistoryUp)
        } else {
            timerTv.text = if (st == VpnStatus.CONNECTING) "Đang nối..." else "--:--:--"
            speedTv.visibility = View.GONE
            speedGraphWrap.visibility = View.GONE
            statsTv.text = "Tổng dung lượng: ${SharedStore.formatBytes(SharedStore.lifetimeUp + SharedStore.lifetimeDown)}"
        }
    }
    updateHeroStats()
    liveUpdaters.add { updateHeroStats() }

    hero.addView(Ui.divider(ctx))

    val activeProfile = profiles.firstOrNull { isProfileSelected(it) }
    val srvRow = Ui.hRow(ctx)
    srvRow.addView(UiX.badge(ctx, config.protocolType).apply {
        Ui.setMargins(this, 0, 0, 6, 0)
    })
    val srvCol = LinearLayout(ctx).apply { orientation = LinearLayout.VERTICAL }
    srvCol.addView(Ui.text(ctx, activeProfile?.displayFlagAndName ?: "Máy chủ hiện tại", 13f, AppColors.TEXT_MAIN, bold = true))
    srvCol.addView(Ui.text(ctx, "${config.host}:${config.port}", 11f, AppColors.TEXT_SUB, mono = true))
    Ui.addRowItem(srvRow, srvCol, 1f, 6)

    val pingLabel = when {
        isPingingOne -> "Đang đo..."
        activePingMs != null && activePingMs!! > 0 -> "• ${activePingMs} ms"
        else -> "• Ping"
    }
    val pingColor = when {
        activePingMs != null && activePingMs!! > 0 -> if (activePingMs!! < 150) AppColors.EMERALD else AppColors.AMBER
        else -> AppColors.CYAN
    }
    srvRow.addView(Ui.smallButton(ctx, pingLabel, AppColors.BG_DARK, pingColor, 30) {
        val target = activeProfile ?: profiles.firstOrNull { isProfileSelected(it) }
        if (target != null) pingProfile(target) else toast("Chưa có máy chủ để đo ping")
    })
    hero.addView(srvRow)

    val dpiTags = mutableListOf<String>()
    if (config.nodeSpoofSni.trim().isNotEmpty() && config.protocolType.usesXrayCore) {
        dpiTags.add("NodeSNI:${XrayBridge.cleanDomainInput(config.nodeSpoofSni)}")
    } else if (config.enableSpoofSni && config.spoofSni.trim().isNotEmpty() && config.protocolType.usesXrayCore) {
        dpiTags.add("SNI:${XrayBridge.cleanDomainInput(config.spoofSni)}")
    } else if (config.autoSpoofSni && config.protocolType.usesXrayCore) {
        dpiTags.add("AutoSpoof")
    }
    if (config.enableTlsFragment && config.protocolType.usesXrayCore) {
        dpiTags.add("Frag:${config.fragmentPackets} (${config.fragmentLength})")
    }
    if (config.enableMux) {
        dpiTags.add("Mux:${config.muxConcurrency}")
    }
    if (config.enableUdpNoise) {
        dpiTags.add("UDPNoise")
    }
    if (config.smartAutoVpnMode != SmartAutoVpnMode.OFF) {
        dpiTags.add(
            when (config.smartAutoVpnMode) {
                SmartAutoVpnMode.CELLULAR_ONLY -> "SmartAuto:4G"
                SmartAutoVpnMode.EXCEPT_TRUSTED_WIFI -> "SmartAuto:Wi-Fi tin cậy"
                else -> ""
            }
        )
    }
    if (config.autoFailover) {
        dpiTags.add("Auto-Failover")
    }
    if (config.enableLanShare) {
        dpiTags.add("📡 Hotspot :${config.lanShareSocksPort}/:${config.lanShareHttpPort}")
    }
    if (dpiTags.isNotEmpty()) {
        hero.addView(Ui.text(ctx, "🛡 ${dpiTags.joinToString(" • ")}", 10f, AppColors.EMERALD, bold = true).apply {
            setPadding(0, Ui.dp(ctx, 6), 0, 0)
        })
    }

    val ctrlRow = Ui.hRow(ctx)
    Ui.addRowItem(ctrlRow, Ui.actionButton(ctx, "↻ Kết nối lại", AppColors.PILL_DARK, AppColors.TEXT_MAIN, heightDp = 34, textSizeSp = 11f, radiusDp = 8) {
        restartVpnIfConnected()
    }, 1f)
    Ui.addRowItem(ctrlRow, Ui.actionButton(ctx, "♻️ Reset DNS", AppColors.PILL_DARK, AppColors.CYAN, heightDp = 34, textSizeSp = 11f, radiusDp = 8) {
        resetConnections()
    }, 1f, 8)
    (ctrlRow.layoutParams as? LinearLayout.LayoutParams)?.topMargin = Ui.dp(ctx, 10)
    hero.addView(ctrlRow)
    root.addView(hero)

    // ==================== BANNERS ====================
    if (VpnManager.infoBanner.isNotEmpty()) {
        root.addView(Ui.text(ctx, VpnManager.infoBanner, 12f, AppColors.EMERALD).apply {
            setPadding(0, Ui.dp(ctx, 8), 0, 0)
        })
    }
    val curErr = VpnManager.lastError
    if (!curErr.isNullOrEmpty()) {
        val errRow = Ui.hRow(ctx).apply { setPadding(0, Ui.dp(ctx, 6), 0, 0) }
        Ui.addRowItem(errRow, Ui.text(ctx, "Lỗi: $curErr", 12f, AppColors.RED), 1f)
        errRow.addView(Ui.smallButton(ctx, "✕", AppColors.PILL_DARK, AppColors.RED, 26) {
            VpnManager.lastError = null
            rebuildCurrentTab()
        })
        root.addView(errRow)
    }

    // ==================== UPDATE BANNER ====================
    updateInfo?.let { info ->
        val upCard = Ui.card(ctx, 12)
        upCard.addView(Ui.text(ctx, "✨ Có bản cập nhật mới v${info.version}", 13f, AppColors.TEXT_MAIN, bold = true))
        val upPb = android.widget.ProgressBar(ctx, null, android.R.attr.progressBarStyleHorizontal).apply {
            max = 1000
            progressTintList = android.content.res.ColorStateList.valueOf(AppColors.EMERALD)
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, Ui.dp(ctx, 10)).apply {
                topMargin = Ui.dp(ctx, 6)
            }
            visibility = if (isDownloadingUpdate) View.VISIBLE else View.GONE
        }
        upCard.addView(upPb)
        val upProgressTv = Ui.text(ctx, updateDownloadBytesText, 11f, AppColors.CYAN, mono = true).apply {
            setPadding(0, Ui.dp(ctx, 4), 0, 0)
            visibility = if (isDownloadingUpdate || updateDownloadBytesText.isNotEmpty()) View.VISIBLE else View.GONE
        }
        upCard.addView(upProgressTv)
        val upRow = Ui.hRow(ctx).apply { setPadding(0, Ui.dp(ctx, 8), 0, 0) }
        val dlBtn = Ui.actionButton(ctx, "⬇ Tải & Cài APK", AppColors.EMERALD, heightDp = 34, textSizeSp = 12f) {
            openUpdateDownload()
        }
        Ui.addRowItem(upRow, dlBtn, 1f)
        Ui.addRowItem(upRow, Ui.actionButton(ctx, "GitHub", AppColors.BLUE, heightDp = 34, textSizeSp = 12f) {
            openReleasePage()
        }, 0.55f, 8)
        upCard.addView(upRow)
        root.addView(upCard)
        fun refreshUpdateBanner() {
            upPb.visibility = if (isDownloadingUpdate) View.VISIBLE else View.GONE
            upPb.progress = (updateDownloadProgress.coerceIn(0.0, 1.0) * 1000).toInt()
            upProgressTv.visibility = if (isDownloadingUpdate || updateDownloadBytesText.isNotEmpty()) View.VISIBLE else View.GONE
            upProgressTv.text = if (updateActionMessage.isNotEmpty()) "${updateActionMessage}${if (isDownloadingUpdate && updateDownloadBytesText.isNotEmpty()) " • $updateDownloadBytesText" else ""}" else updateDownloadBytesText
            dlBtn.text = if (isDownloadingUpdate) "■ Hủy tải" else "⬇ Tải & Cài APK"
            dlBtn.background = Ui.roundedBg(ctx, if (isDownloadingUpdate) AppColors.RED else AppColors.EMERALD, 9)
        }
        refreshUpdateBanner()
        liveUpdaters.add { refreshUpdateBanner() }
    }

    // ==================== PUBLIC IP CARD ====================
    val ipCard = Ui.card(ctx, 12)
    val ipRow = Ui.hRow(ctx)
    val ipCol = LinearLayout(ctx).apply { orientation = LinearLayout.VERTICAL }
    ipCol.addView(Ui.sectionTitle(ctx, "IP HIỆN TẠI"))
    val ipValTv = Ui.text(ctx, "", 13f, AppColors.EMERALD, bold = true, mono = true).apply {
        setPadding(0, Ui.dp(ctx, 3), 0, 0)
    }
    val ipSubTv = Ui.text(ctx, "", 11f, AppColors.TEXT_SUB)
    ipCol.addView(ipValTv)
    ipCol.addView(ipSubTv)
    Ui.addRowItem(ipRow, ipCol, 1f)
    ipRow.addView(Ui.smallButton(ctx, if (publicIpLoading) "..." else "↻", AppColors.PILL_DARK, AppColors.CYAN, 34) {
        refreshPublicIp()
    })
    ipCard.addView(ipRow)

    fun updateIpUi() {
        if (publicIpLoading) {
            ipValTv.text = "Đang kiểm tra IP..."
            ipValTv.setTextColor(AppColors.CYAN)
            ipSubTv.text = "Vui lòng đợi trong giây lát"
        } else if (publicIpError.isNotEmpty()) {
            ipValTv.text = publicIpError
            ipValTv.setTextColor(AppColors.AMBER)
            ipSubTv.text = "Bấm ↻ để thử lại"
        } else {
            val info = publicIpInfo
            if (info != null) {
                ipValTv.text = "${info.ip} • ${info.country}"
                ipValTv.setTextColor(AppColors.EMERALD)
                ipSubTv.text = info.isp.ifEmpty { "Đầu ra Internet hiện tại" }
            } else {
                ipValTv.text = "Bấm làm mới để kiểm tra IP đầu ra"
                ipValTv.setTextColor(AppColors.TEXT_SUB)
                ipSubTv.text = ""
            }
        }
    }
    updateIpUi()
    liveUpdaters.add { updateIpUi() }
    root.addView(ipCard)

    // ==================== HOTSPOT / LAN VPN SHARE CARD (2-IN-1 v5.4) ====================
    val lanCard = Ui.card(ctx, 12)
    lanCard.addView(Ui.toggleRow(
        ctx,
        "📡 Phát VPN qua Hotspot / Wi-Fi LAN",
        "Biến Android thành trạm phát SOCKS5 :${config.lanShareSocksPort} & HTTP :${config.lanShareHttpPort} cho iPhone/Laptop xài chung VPN.",
        config.enableLanShare
    ) { enabled ->
        config.enableLanShare = enabled
        SharedStore.saveConfig(config)
        saveConfigAndRefresh()
        if (VpnManager.isActiveOrBusy()) doStartVpn(true) else rebuildCurrentTab()
    })
    if (config.enableLanShare) {
        val shareIps = NetworkDiagnostics.detectShareableLanIps(ctx)
        val primaryIp = shareIps.firstOrNull()?.second ?: "192.168.43.1"
        val ipLines = if (shareIps.isEmpty()) {
            "Bật Điểm truy cập cá nhân (Hotspot) hoặc Wi-Fi — mặc định Android Hotspot: 192.168.43.1:${config.lanShareSocksPort}"
        } else {
            shareIps.joinToString("\n") { (lbl, ip) ->
                "• $lbl: socks5://$ip:${config.lanShareSocksPort}  |  http://$ip:${config.lanShareHttpPort}"
            }
        }
        lanCard.addView(Ui.text(ctx, ipLines, 11f, AppColors.EMERALD, bold = true, mono = true).apply {
            setPadding(0, Ui.dp(ctx, 8), 0, 0)
        })
        val lanBtnRow = Ui.hRow(ctx).apply { setPadding(0, Ui.dp(ctx, 8), 0, 0) }
        Ui.addRowItem(lanBtnRow, Ui.actionButton(ctx, "📷 QR SOCKS5 cho iPhone", AppColors.EMERALD, heightDp = 35, textSizeSp = 11f) {
            showHotspotShareQrDialog(primaryIp, isHttp = false)
        }, 1.2f)
        Ui.addRowItem(lanBtnRow, Ui.actionButton(ctx, "📋 Copy S5", AppColors.PILL_DARK, AppColors.CYAN, heightDp = 35, textSizeSp = 11f) {
            val link = "socks5://$primaryIp:${config.lanShareSocksPort}#Proxyan-Hotspot"
            copyToClipboard("Proxyan Hotspot", link, "✓ Đã copy $link")
        }, 0.8f, 6)
        Ui.addRowItem(lanBtnRow, Ui.actionButton(ctx, "📷 QR HTTP", AppColors.BLUE, heightDp = 35, textSizeSp = 11f) {
            showHotspotShareQrDialog(primaryIp, isHttp = true)
        }, 0.85f, 6)
        lanCard.addView(lanBtnRow)
    }
    root.addView(lanCard)

    // ==================== QUICK ACTIONS ====================
    val quickRow = Ui.hRow(ctx).apply { setPadding(0, Ui.dp(ctx, 12), 0, 0) }
    Ui.addRowItem(quickRow, Ui.actionButton(ctx, "⚡ Tự chọn nhanh nhất", AppColors.BLUE, heightDp = 40, textSizeSp = 12f, radiusDp = 10) {
        autoSelectFastest()
    }, 1f)
    Ui.addRowItem(quickRow, Ui.actionButton(ctx, "📶 Đo ping tất cả", AppColors.PILL_DARK, AppColors.CYAN, heightDp = 40, textSizeSp = 12f, radiusDp = 10) {
        if (!isPingingAll) pingAll() else toast("Đang đo ping...")
    }, 1f, 8)
    root.addView(quickRow)

    val ioRow = Ui.hRow(ctx).apply { setPadding(0, Ui.dp(ctx, 8), 0, 0) }
    Ui.addRowItem(ioRow, Ui.actionButton(ctx, "📷 Quét QR", AppColors.PILL_DARK, heightDp = 36, textSizeSp = 12f) {
        launchQrScan()
    }, 1f)
    Ui.addRowItem(ioRow, Ui.actionButton(ctx, "🖼 QR từ ảnh", AppColors.PILL_DARK, heightDp = 36, textSizeSp = 12f) {
        launchGalleryQr()
    }, 1f, 6)
    Ui.addRowItem(ioRow, Ui.actionButton(ctx, "📋 Dán", AppColors.PILL_DARK, heightDp = 36, textSizeSp = 12f) {
        pasteFromClipboard()
    }, 0.8f, 6)
    Ui.addRowItem(ioRow, Ui.actionButton(ctx, "➕ Thêm", AppColors.EMERALD, heightDp = 36, textSizeSp = 12f) {
        showAddProfileDialog(null)
    }, 0.85f, 6)
    root.addView(ioRow)

    // ==================== SERVER LIST SECTION ====================
    val serverHeader = Ui.hRow(ctx).apply { setPadding(0, Ui.dp(ctx, 16), 0, Ui.dp(ctx, 6)) }
    Ui.addRowItem(serverHeader, Ui.sectionTitle(ctx, "MÁY CHỦ (${profiles.size})"), 1f)
    val deadIds = deadUnpinnedIds()
    if (deadIds.isNotEmpty()) {
        serverHeader.addView(Ui.smallButton(ctx, "🧹 Dọn (${deadIds.size})", AppColors.RED, AppColors.TEXT_MAIN, 28) {
            confirmCleanDeadNodes()
        })
    }
    root.addView(serverHeader)

    val listContainer = LinearLayout(ctx).apply {
        orientation = LinearLayout.VERTICAL
        layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT)
    }

    fun renderServerList() {
        listContainer.removeAllViews()
        val q = searchQuery.trim().lowercase(Locale.US)
        val filtered = profiles.filter { item ->
            val grpOk = groupFilter == "all" || item.subscriptionId == groupFilter
            val flagOk = countryFilter.isEmpty() || item.displayFlagAndName.startsWith(countryFilter)
            val qOk = q.isEmpty() ||
                item.name.lowercase(Locale.US).contains(q) ||
                item.config.host.lowercase(Locale.US).contains(q) ||
                "${item.config.port}".contains(q) ||
                (item.groupName ?: "").lowercase(Locale.US).contains(q)
            grpOk && flagOk && qOk
        }
        val sorted = filtered.sortedWith(Comparator { a, b ->
            if (a.isPinned != b.isPinned) return@Comparator if (a.isPinned) -1 else 1
            if (sortByPing) {
                val pa = profilePings[a.id]?.let { if (it > 0) it else Int.MAX_VALUE - 1 } ?: Int.MAX_VALUE
                val pb = profilePings[b.id]?.let { if (it > 0) it else Int.MAX_VALUE - 1 } ?: Int.MAX_VALUE
                if (pa != pb) return@Comparator pa.compareTo(pb)
            }
            0
        })
        if (sorted.isEmpty()) {
            listContainer.addView(Ui.text(ctx, "Không có máy chủ phù hợp. Hãy nhập QR, dán link hoặc thêm gói Sub.", 12f, AppColors.TEXT_SUB).apply {
                setPadding(0, Ui.dp(ctx, 8), 0, 0)
            })
            return
        }
        val compact = config.compactServerList
        for (item in sorted) {
            val active = isProfileSelected(item)
            val borderColor = when {
                active -> AppColors.EMERALD
                item.isPinned -> AppColors.AMBER
                else -> AppColors.BORDER_DARK
            }
            val vPad = Ui.dp(ctx, if (compact) 5 else 8)
            val row = LinearLayout(ctx).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER_VERTICAL
                background = Ui.roundedBg(ctx, AppColors.PILL_DARK, if (compact) 8 else 11, borderColor, if (active) 2 else 1)
                setPadding(Ui.dp(ctx, 8), vPad, Ui.dp(ctx, 5), vPad)
                layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                    bottomMargin = Ui.dp(ctx, if (compact) 4 else 6)
                }
            }

            val left = LinearLayout(ctx).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER_VERTICAL
                isClickable = true
                setOnClickListener { selectProfile(item) }
                setOnLongClickListener { showProfileActionsDialog(item); true }
            }
            left.addView(UiX.badge(ctx, item.config.protocolType))
            val infoCol = LinearLayout(ctx).apply { orientation = LinearLayout.VERTICAL }
            infoCol.setPadding(Ui.dp(ctx, 7), 0, Ui.dp(ctx, 4), 0)
            infoCol.addView(Ui.text(ctx, item.displayFlagAndName, if (compact) 12f else 13f, AppColors.TEXT_MAIN, bold = true).apply {
                maxLines = 1
            })
            if (!compact) {
                val subLine = buildString {
                    if (!item.groupName.isNullOrEmpty()) append(item.groupName).append(" • ")
                    append(item.config.host).append(":").append(item.config.port)
                    if (item.config.nodeSpoofSni.trim().isNotEmpty()) {
                        append(" • SNI:").append(item.config.nodeSpoofSni.trim())
                    }
                }
                infoCol.addView(Ui.text(ctx, subLine, 10f, AppColors.TEXT_SUB, mono = true))
            }
            left.addView(infoCol, LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f))
            row.addView(left, LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f))

            val pVal = profilePings[item.id]
            val pingStr: String
            val pingClr: Int
            when {
                isPingingAll -> { pingStr = "..."; pingClr = AppColors.CYAN }
                pVal != null && pVal > 0 -> {
                    pingStr = "${pVal}ms"
                    pingClr = if (pVal < 150) AppColors.EMERALD else AppColors.AMBER
                }
                pVal != null -> { pingStr = "Lỗi"; pingClr = AppColors.RED }
                active -> { pingStr = "✓"; pingClr = AppColors.EMERALD }
                else -> { pingStr = "—"; pingClr = AppColors.TEXT_DIM }
            }
            val pingTv = TextView(ctx).apply {
                text = pingStr
                gravity = Gravity.CENTER
                setTextColor(pingClr)
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 10f)
                setTypeface(Typeface.MONOSPACE, Typeface.BOLD)
                background = Ui.roundedBg(ctx, AppColors.BG_DARK, 5)
                setPadding(Ui.dp(ctx, 5), Ui.dp(ctx, 3), Ui.dp(ctx, 5), Ui.dp(ctx, 3))
                layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                    rightMargin = Ui.dp(ctx, 2)
                }
                isClickable = true
                setOnClickListener { pingProfile(item) }
            }
            row.addView(pingTv)

            val pinBtn = TextView(ctx).apply {
                text = if (item.isPinned) "★" else "☆"
                setTextColor(if (item.isPinned) AppColors.AMBER else AppColors.TEXT_DIM)
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 16f)
                setPadding(Ui.dp(ctx, 5), Ui.dp(ctx, 3), Ui.dp(ctx, 5), Ui.dp(ctx, 3))
                setOnClickListener { togglePinProfile(item.id) }
            }
            row.addView(pinBtn)

            val moreBtn = TextView(ctx).apply {
                text = "⋮"
                setTextColor(AppColors.TEXT_SUB)
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 17f)
                setTypeface(Typeface.DEFAULT, Typeface.BOLD)
                setPadding(Ui.dp(ctx, 5), Ui.dp(ctx, 2), Ui.dp(ctx, 5), Ui.dp(ctx, 2))
                setOnClickListener { showProfileActionsDialog(item) }
            }
            row.addView(moreBtn)

            listContainer.addView(row)
        }
    }

    val searchEt = Ui.editText(ctx, searchQuery, "🔍 Tìm tên, host, port hoặc gói Sub...", InputType.TYPE_CLASS_TEXT) { q ->
        searchQuery = q
        renderServerList()
    }
    root.addView(searchEt)

    val chipsRow1 = mutableListOf<View>()
    chipsRow1.add(Ui.chip(ctx, if (sortByPing) "⬇ Đang xếp theo Ping" else "⬇ Xếp theo Ping", sortByPing, AppColors.BLUE) {
        sortByPing = !sortByPing
        rebuildCurrentTab()
    })
    chipsRow1.add(Ui.chip(ctx, if (isPingingAll) "⏳ Đang đo ping..." else "📶 Đo ping", isPingingAll, AppColors.BLUE) {
        if (!isPingingAll) pingAll()
    })
    chipsRow1.add(Ui.chip(ctx, "⚡ Chọn nhanh nhất", false, AppColors.EMERALD) {
        autoSelectFastest()
    })
    chipsRow1.add(Ui.chip(ctx, if (config.compactServerList) "☰ Gọn" else "▤ Đủ", config.compactServerList, AppColors.EMERALD) {
        config.compactServerList = !config.compactServerList
        SharedStore.saveConfig(config)
        rebuildCurrentTab()
    })
    root.addView(Ui.horizontalChips(ctx, chipsRow1).apply {
        (layoutParams as? LinearLayout.LayoutParams)?.topMargin = Ui.dp(ctx, 8)
    })

    val chipsRow2 = mutableListOf<View>()
    chipsRow2.add(Ui.chip(ctx, "Tất cả (${profiles.size})", groupFilter == "all") {
        groupFilter = "all"
        rebuildCurrentTab()
    })
    for (grp in subGroups) {
        chipsRow2.add(Ui.chip(ctx, "${grp.name} (${grp.nodeCount})", groupFilter == grp.id) {
            groupFilter = grp.id
            rebuildCurrentTab()
        })
    }
    root.addView(Ui.horizontalChips(ctx, chipsRow2).apply {
        (layoutParams as? LinearLayout.LayoutParams)?.topMargin = Ui.dp(ctx, 6)
    })

    // v6.1: 1-Tap Country Filter chips auto-extracted from node flags
    val availFlags = mutableListOf<String>()
    for (p in profiles) {
        val tok = p.displayFlagAndName.split(" ").firstOrNull().orEmpty()
        if (tok.isNotEmpty() && CountryFlagDetector.hasExistingFlag(tok) && tok != "🌐" && tok != "📱" && !availFlags.contains(tok)) {
            availFlags.add(tok)
        }
    }
    if (availFlags.isNotEmpty()) {
        val countryChips = mutableListOf<View>()
        countryChips.add(Ui.chip(ctx, "🌍 Mọi nước", countryFilter.isEmpty(), AppColors.EMERALD) {
            countryFilter = ""
            rebuildCurrentTab()
        })
        for (fl in availFlags) {
            countryChips.add(Ui.chip(ctx, fl, countryFilter == fl, AppColors.EMERALD) {
                countryFilter = if (countryFilter == fl) "" else fl
                rebuildCurrentTab()
            })
        }
        root.addView(Ui.horizontalChips(ctx, countryChips).apply {
            (layoutParams as? LinearLayout.LayoutParams)?.topMargin = Ui.dp(ctx, 6)
        })
    }

    listContainer.setPadding(0, Ui.dp(ctx, 10), 0, 0)
    root.addView(listContainer)
    renderServerList()

    // ==================== SUBSCRIPTION GROUPS ====================
    val subCard = Ui.card(ctx, 13)
    val subTop = Ui.hRow(ctx)
    Ui.addRowItem(subTop, Ui.sectionTitle(ctx, "GÓI SUBSCRIPTION (CLASH YAML & V2RAY)"), 1f)
    subTop.addView(Ui.smallButton(ctx, if (isImportingSub) "⏳ Đang tải..." else "🔄 Làm mới tất cả", AppColors.PILL_DARK, AppColors.CYAN, 28) {
        if (!isImportingSub) {
            if (subGroups.isEmpty()) toast("Chưa có gói Sub nào") else refreshAllSubscriptions(false)
        }
    })
    subCard.addView(subTop)

    val subUrlEt = Ui.editText(ctx, "", "Dán URL Sub (Clash YAML / Base64 / V2Ray)...", InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_URI).apply {
        (layoutParams as? LinearLayout.LayoutParams)?.topMargin = Ui.dp(ctx, 8)
    }
    subCard.addView(subUrlEt)

    val subBtn = Ui.actionButton(ctx, if (isImportingSub) "⏳ Đang tải Subscription..." else "➕ Nhập Subscription", AppColors.EMERALD, heightDp = 36, textSizeSp = 12f) {
        if (!isImportingSub) {
            val u = subUrlEt.text.toString().trim()
            if (u.isEmpty()) toast("Vui lòng dán URL Subscription") else importNewSubscription(u, "")
        }
    }
    (subBtn.layoutParams as? LinearLayout.LayoutParams)?.topMargin = Ui.dp(ctx, 6)
    subCard.addView(subBtn)

    val sErr = subError
    if (!sErr.isNullOrEmpty()) {
        subCard.addView(Ui.text(ctx, "⚠ $sErr", 12f, AppColors.RED).apply {
            setPadding(0, Ui.dp(ctx, 6), 0, 0)
        })
    }

    if (subGroups.isEmpty()) {
        subCard.addView(Ui.text(ctx, "Chưa có gói Sub nào. Dán URL V2Ray/Clash vào ô trên để nhập.", 11f, AppColors.TEXT_SUB).apply {
            setPadding(0, Ui.dp(ctx, 8), 0, 0)
        })
    } else {
        val df = SimpleDateFormat("dd/MM/yyyy", Locale.US)
        for (grp in subGroups) {
            val gBox = LinearLayout(ctx).apply {
                orientation = LinearLayout.VERTICAL
                background = Ui.roundedBg(ctx, AppColors.PILL_DARK, 9)
                setPadding(Ui.dp(ctx, 10), Ui.dp(ctx, 9), Ui.dp(ctx, 8), Ui.dp(ctx, 9))
                layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                    topMargin = Ui.dp(ctx, 8)
                }
            }
            val gRow = Ui.hRow(ctx)
            val gCol = LinearLayout(ctx).apply { orientation = LinearLayout.VERTICAL }
            gCol.addView(Ui.text(ctx, grp.name, 13f, AppColors.EMERALD, bold = true))
            val ageSec = maxOf(0L, (System.currentTimeMillis() / 1000.0 - grp.updatedAtEpoch).toLong())
            val updatedStr = when {
                ageSec < 60 -> "vừa xong"
                ageSec < 3600 -> "${ageSec / 60} phút trước"
                ageSec < 86400 -> "${ageSec / 3600} giờ trước"
                else -> "${ageSec / 86400} ngày trước"
            }
            gCol.addView(Ui.text(ctx, "${grp.nodeCount} máy chủ • Cập nhật: $updatedStr", 11f, AppColors.TEXT_SUB))
            Ui.addRowItem(gRow, gCol, 1f)
            val isRefreshingThis = refreshingSubId == grp.id
            gRow.addView(Ui.smallButton(ctx, if (isRefreshingThis) "..." else "🔄", AppColors.BG_DARK, AppColors.CYAN, 30) {
                if (!isImportingSub) refreshSubscriptionGroup(grp)
            })
            gRow.addView(Ui.smallButton(ctx, "🗑", AppColors.BG_DARK, AppColors.RED, 30) {
                confirmDeleteSubGroup(grp)
            }.apply { Ui.setMargins(this, 5, 0, 0, 0) })
            gBox.addView(gRow)

            val q = grp.quota
            if (q != null) {
                if (q.total != null && q.total!! > 0) {
                    val used = (q.upload ?: 0L) + (q.download ?: 0L)
                    gBox.addView(Ui.text(ctx, "Đã dùng: ${SharedStore.formatBytes(used)} / ${SharedStore.formatBytes(q.total!!)}", 11f, AppColors.TEXT_MAIN, bold = true, mono = true).apply {
                        setPadding(0, Ui.dp(ctx, 5), 0, 0)
                    })
                }
                if (q.expireEpoch != null && q.expireEpoch!! > 0) {
                    val dateStr = df.format(Date((q.expireEpoch!! * 1000).toLong()))
                    gBox.addView(Ui.text(ctx, "Hết hạn: $dateStr", 11f, AppColors.CYAN).apply {
                        setPadding(0, Ui.dp(ctx, 2), 0, 0)
                    })
                }
            }
            subCard.addView(gBox)
        }
    }
    root.addView(subCard)

    scroll.setOnScrollChangeListener { _, _, scrollY, _, _ -> ScrollMemory.home = scrollY }
    scroll.post { scroll.scrollTo(0, ScrollMemory.home) }
    return scroll
}

fun MainActivity.confirmCleanDeadNodes() {
    val dead = deadUnpinnedIds()
    if (dead.isEmpty()) {
        toast("Không có máy chủ chết nào để dọn")
        return
    }
    AlertDialog.Builder(this)
        .setTitle("Dọn máy chủ không phản hồi")
        .setMessage("Xóa ${dead.size} máy chủ không phản hồi (giữ lại các máy chủ đã ghim)?")
        .setPositiveButton("Dọn sạch") { _, _ -> performCleanDeadNodes() }
        .setNegativeButton("Hủy", null)
        .show()
}

fun MainActivity.confirmDeleteSubGroup(grp: SubscriptionGroup) {
    AlertDialog.Builder(this)
        .setTitle("Xóa gói Sub")
        .setMessage("Xóa gói \"${grp.name}\" và ${grp.nodeCount} máy chủ thuộc gói này?")
        .setPositiveButton("Xóa") { _, _ -> deleteSubscriptionGroup(grp) }
        .setNegativeButton("Hủy", null)
        .show()
}

fun MainActivity.showSubscriptionDialog(prefillUrl: String = "") {
    val ctx = this
    val box = LinearLayout(ctx).apply {
        orientation = LinearLayout.VERTICAL
        setPadding(Ui.dp(ctx, 20), Ui.dp(ctx, 8), Ui.dp(ctx, 20), Ui.dp(ctx, 8))
    }
    box.addView(Ui.text(ctx, "URL Subscription (V2Ray / Base64 / Clash YAML):", 12f, AppColors.TEXT_SUB).apply {
        setPadding(0, 0, 0, Ui.dp(ctx, 6))
    })
    val urlEt = Ui.editText(ctx, prefillUrl, "https://...", InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_URI)
    box.addView(urlEt)
    box.addView(Ui.text(ctx, "Tên gói (tùy chọn — trống = tự lấy từ server):", 12f, AppColors.TEXT_SUB).apply {
        setPadding(0, Ui.dp(ctx, 10), 0, Ui.dp(ctx, 6))
    })
    val nameEt = Ui.editText(ctx, "", "VD: Gói Viettel", InputType.TYPE_CLASS_TEXT)
    box.addView(nameEt)
    val row = Ui.hRow(ctx).apply { setPadding(0, Ui.dp(ctx, 12), 0, 0) }
    val holder = arrayOfNulls<AlertDialog>(1)
    Ui.addRowItem(row, Ui.actionButton(ctx, "➕ Nhập Subscription", AppColors.EMERALD, heightDp = 38, textSizeSp = 12f) {
        val u = urlEt.text.toString().trim()
        if (u.isEmpty()) {
            toast("Vui lòng nhập URL Subscription")
        } else {
            holder[0]?.dismiss()
            importNewSubscription(u, nameEt.text.toString().trim())
        }
    }, 1f)
    Ui.addRowItem(row, Ui.actionButton(ctx, "Hủy", AppColors.PILL_DARK, heightDp = 38, textSizeSp = 12f) {
        holder[0]?.dismiss()
    }, 0.45f, 8)
    box.addView(row)
    val dlg = AlertDialog.Builder(ctx).setTitle("Thêm gói Subscription").setView(box).create()
    holder[0] = dlg
    dlg.show()
}

fun MainActivity.showProfileActionsDialog(item: SavedProxyProfile) {
    val ctx = this
    val options = arrayOf("📋 Copy link chia sẻ", "📷 Hiện mã QR", "✏️ Chỉnh sửa", "⚡ Đo Ping", "🗑 Xóa máy chủ")
    AlertDialog.Builder(ctx)
        .setTitle(item.displayFlagAndName)
        .setItems(options) { _, which ->
            when (which) {
                0 -> copyToClipboard("Proxyan Share", item.config.toShareLink(item.name), "✓ Đã copy link ${item.name}")
                1 -> showProfileQrDialog(item)
                2 -> showAddProfileDialog(item)
                3 -> pingProfile(item)
                4 -> deleteProfile(item.id)
            }
        }
        .setNegativeButton("Đóng", null)
        .show()
}

fun MainActivity.showProfileQrDialog(item: SavedProxyProfile) {
    val ctx = this
    val link = item.config.toShareLink(item.name)
    val bmp = QrHelper.generateQrBitmap(link, 720)
    if (bmp == null) {
        toast("Không tạo được mã QR cho ${item.name}")
        return
    }
    val box = LinearLayout(ctx).apply {
        orientation = LinearLayout.VERTICAL
        gravity = Gravity.CENTER_HORIZONTAL
        setPadding(Ui.dp(ctx, 18), Ui.dp(ctx, 10), Ui.dp(ctx, 18), Ui.dp(ctx, 8))
    }
    val iv = ImageView(ctx).apply {
        setImageBitmap(bmp)
        layoutParams = LinearLayout.LayoutParams(Ui.dp(ctx, 230), Ui.dp(ctx, 230))
    }
    box.addView(iv)
    box.addView(Ui.text(ctx, link, 10f, AppColors.TEXT_SUB, mono = true).apply {
        setPadding(0, Ui.dp(ctx, 8), 0, 0)
    })
    val row = Ui.hRow(ctx).apply { setPadding(0, Ui.dp(ctx, 10), 0, 0) }
    Ui.addRowItem(row, Ui.actionButton(ctx, "📤 Chia sẻ ảnh QR", AppColors.EMERALD, heightDp = 36, textSizeSp = 12f) {
        QrHelper.shareQrBitmap(ctx, bmp, item.name)
    }, 1f)
    Ui.addRowItem(row, Ui.actionButton(ctx, "📋 Copy link", AppColors.BLUE, heightDp = 36, textSizeSp = 12f) {
        copyToClipboard("Proxyan Share", link, "✓ Đã copy link ${item.name}")
    }, 0.8f, 8)
    box.addView(row)
    AlertDialog.Builder(ctx).setTitle(item.displayFlagAndName).setView(box).setNegativeButton("Đóng", null).show()
}

fun MainActivity.showAddProfileDialog(existing: SavedProxyProfile? = null) {
    val ctx = this
    var chosenProto = existing?.config?.protocolType ?: ProxyProtocol.SOCKS5
    var vFields = if (chosenProto.usesXrayCore) {
        XrayNodeInspector.parse(existing?.config?.rawUri ?: "", chosenProto) ?: XrayNodeInspector.defaultFields(chosenProto)
    } else {
        XrayNodeInspector.defaultFields(ProxyProtocol.VLESS)
    }
    var isSyncingRaw = false

    val scroll = ScrollView(ctx)
    val box = LinearLayout(ctx).apply {
        orientation = LinearLayout.VERTICAL
        setPadding(Ui.dp(ctx, 18), Ui.dp(ctx, 6), Ui.dp(ctx, 18), Ui.dp(ctx, 6))
    }

    fun addField(parent: LinearLayout, label: String, et: EditText) {
        parent.addView(Ui.text(ctx, label, 11.5f, AppColors.TEXT_SUB, bold = true).apply {
            setPadding(0, Ui.dp(ctx, 8), 0, Ui.dp(ctx, 4))
        })
        parent.addView(et)
    }

    val nameEt = Ui.editText(ctx, existing?.name ?: "", "Tên máy chủ (vd: Singapore VIP)", InputType.TYPE_CLASS_TEXT)
    addField(box, "Tên hiển thị:", nameEt)

    box.addView(Ui.text(ctx, "Giao thức:", 11.5f, AppColors.TEXT_SUB, bold = true).apply { setPadding(0, Ui.dp(ctx, 8), 0, Ui.dp(ctx, 4)) })
    val protoRow = LinearLayout(ctx).apply { orientation = LinearLayout.HORIZONTAL }
    val protoScroll = android.widget.HorizontalScrollView(ctx).apply {
        isHorizontalScrollBarEnabled = false
        layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT)
    }
    protoScroll.addView(protoRow)
    box.addView(protoScroll)

    // Direct SOCKS5 / HTTP container
    val directBox = LinearLayout(ctx).apply { orientation = LinearLayout.VERTICAL }
    val hostEt = Ui.editText(ctx, existing?.config?.host ?: "192.168.43.1", "192.168.43.1 hoặc domain", InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_URI)
    addField(directBox, "Địa chỉ Host / IP:", hostEt)
    val portEt = Ui.editText(ctx, (existing?.config?.port ?: 1080).toString(), "1080", InputType.TYPE_CLASS_NUMBER)
    addField(directBox, "Cổng (Port):", portEt)
    val userEt = Ui.editText(ctx, existing?.config?.username ?: "", "Tùy chọn (SOCKS5/HTTP)", InputType.TYPE_CLASS_TEXT)
    addField(directBox, "Username (tùy chọn):", userEt)
    val passEt = Ui.editText(ctx, existing?.config?.password ?: "", "Tùy chọn (SOCKS5/HTTP)", InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD)
    addField(directBox, "Password (tùy chọn):", passEt)
    box.addView(directBox)

    // Xray container (Raw Link + Visual Node Editor + Per-Node Spoof SNI)
    val xrayBox = LinearLayout(ctx).apply { orientation = LinearLayout.VERTICAL }
    val rawEt = Ui.editText(ctx, existing?.config?.rawUri ?: "", "vless://... / vmess://... / trojan://... / ss://... / hy2://... / wg://...", InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_URI)
    addField(xrayBox, "Link gốc Xray (tự đồng bộ 2 chiều với bảng chỉnh sửa bên dưới):", rawEt)

    val visualContainer = LinearLayout(ctx).apply {
        orientation = LinearLayout.VERTICAL
        background = Ui.roundedBg(ctx, AppColors.CARD_DARK, 11, AppColors.BORDER_DARK, 1)
        setPadding(Ui.dp(ctx, 11), Ui.dp(ctx, 10), Ui.dp(ctx, 11), Ui.dp(ctx, 11))
        layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
            topMargin = Ui.dp(ctx, 10)
        }
    }
    xrayBox.addView(visualContainer)

    val nodeSpoofContainer = LinearLayout(ctx).apply {
        orientation = LinearLayout.VERTICAL
        background = Ui.roundedBg(ctx, AppColors.CARD_DARK, 11, AppColors.BORDER_DARK, 1)
        setPadding(Ui.dp(ctx, 11), Ui.dp(ctx, 10), Ui.dp(ctx, 11), Ui.dp(ctx, 11))
        layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
            topMargin = Ui.dp(ctx, 10)
        }
    }
    nodeSpoofContainer.addView(Ui.sectionTitle(ctx, "🛡 SPOOF SNI / BUG HOST RIÊNG CHO NODE NÀY", AppColors.CYAN))
    nodeSpoofContainer.addView(Ui.text(ctx, "Ưu tiên cao hơn Spoof SNI chung của app. Để trống = dùng theo cài đặt chung.", 10.5f, AppColors.TEXT_SUB).apply {
        setPadding(0, Ui.dp(ctx, 3), 0, Ui.dp(ctx, 6))
    })
    val nodeSpoofEt = Ui.editText(ctx, existing?.config?.nodeSpoofSni ?: "", "Trống = theo App (vd: m.tiktok.com, zalo.me)", InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_URI)
    nodeSpoofContainer.addView(nodeSpoofEt)
    val spoofPresets = listOf(
        "Theo App" to "",
        "Speedtest" to "www.speedtest.com",
        "TikTok" to "m.tiktok.com",
        "YouTube" to "m.youtube.com",
        "Zalo" to "zalo.me",
        "Liên Quân" to "dl.kgvn.garenanow.com",
        "Facebook" to "m.facebook.com"
    )
    val spoofChipRow = LinearLayout(ctx).apply { orientation = LinearLayout.HORIZONTAL }
    fun renderNodeSpoofChips() {
        spoofChipRow.removeAllViews()
        val curClean = XrayBridge.cleanDomainInput(nodeSpoofEt.text.toString())
        for ((lbl, dom) in spoofPresets) {
            spoofChipRow.addView(Ui.chip(ctx, lbl, curClean == dom, AppColors.BLUE) {
                nodeSpoofEt.setText(dom)
                renderNodeSpoofChips()
            })
        }
    }
    renderNodeSpoofChips()
    nodeSpoofContainer.addView(android.widget.HorizontalScrollView(ctx).apply {
        isHorizontalScrollBarEnabled = false
        setPadding(0, Ui.dp(ctx, 6), 0, 0)
        addView(spoofChipRow)
    })
    xrayBox.addView(nodeSpoofContainer)
    box.addView(xrayBox)

    fun pushVisualToRaw() {
        if (!chosenProto.usesXrayCore) return
        vFields.protocolType = chosenProto
        val rebuilt = XrayNodeInspector.buildUri(vFields, nameEt.text.toString()) ?: return
        isSyncingRaw = true
        rawEt.setText(rebuilt)
        isSyncingRaw = false
    }

    fun renderVisualFields() {
        visualContainer.removeAllViews()
        if (!chosenProto.usesXrayCore) return
        visualContainer.addView(Ui.sectionTitle(ctx, "🛠 CHỈNH SỬA TRỰC TIẾP THÔNG SỐ NODE (${chosenProto.badge})", AppColors.EMERALD))

        val vHostEt = Ui.editText(ctx, vFields.host, "server.example.com", InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_URI) { v ->
            vFields.host = v
            pushVisualToRaw()
        }
        addField(visualContainer, "Máy chủ (IP / Domain):", vHostEt)

        val vPortEt = Ui.editText(ctx, vFields.port.toString(), "443", InputType.TYPE_CLASS_NUMBER) { v ->
            v.trim().toIntOrNull()?.let { if (it in 1..65535) { vFields.port = it; pushVisualToRaw() } }
        }
        addField(visualContainer, "Cổng (Port):", vPortEt)

        val credTitle = when (chosenProto) {
            ProxyProtocol.VLESS, ProxyProtocol.VMESS -> "UUID:"
            ProxyProtocol.WIREGUARD -> "Private Key:"
            else -> "Mật khẩu (Password):"
        }
        val vCredEt = Ui.editText(ctx, vFields.credential, "UUID / Mật khẩu / Khóa...", InputType.TYPE_CLASS_TEXT) { v ->
            vFields.credential = v
            pushVisualToRaw()
        }
        addField(visualContainer, credTitle, vCredEt)

        if (chosenProto == ProxyProtocol.VLESS || chosenProto == ProxyProtocol.VMESS ||
            chosenProto == ProxyProtocol.SHADOWSOCKS || chosenProto == ProxyProtocol.WIREGUARD) {
            val cfTitle = when (chosenProto) {
                ProxyProtocol.SHADOWSOCKS -> "Cipher (aes-256-gcm, chacha20-ietf-poly1305...):"
                ProxyProtocol.VMESS -> "Mã hóa (auto, aes-128-gcm, none):"
                ProxyProtocol.WIREGUARD -> "Server Public Key:"
                else -> "Flow (trống hoặc xtls-rprx-vision):"
            }
            val vCfEt = Ui.editText(ctx, vFields.cipherOrFlow, if (chosenProto == ProxyProtocol.VLESS) "Trống hoặc xtls-rprx-vision" else "Cipher / Key", InputType.TYPE_CLASS_TEXT) { v ->
                vFields.cipherOrFlow = v
                pushVisualToRaw()
            }
            addField(visualContainer, cfTitle, vCfEt)
        }

        if (chosenProto == ProxyProtocol.VLESS || chosenProto == ProxyProtocol.VMESS || chosenProto == ProxyProtocol.TROJAN) {
            visualContainer.addView(Ui.text(ctx, "Transport (Mạng truyền tải):", 11.5f, AppColors.TEXT_SUB, bold = true).apply {
                setPadding(0, Ui.dp(ctx, 8), 0, Ui.dp(ctx, 4))
            })
            val nets = if (chosenProto == ProxyProtocol.VMESS) listOf("tcp", "ws", "grpc", "httpupgrade", "xhttp", "h2")
            else listOf("tcp", "ws", "grpc", "httpupgrade", "xhttp", "http")
            val netChips = nets.map { n ->
                Ui.chip(ctx, n.uppercase(Locale.US), vFields.network.equals(n, ignoreCase = true), AppColors.BLUE) {
                    vFields.network = n
                    pushVisualToRaw()
                    renderVisualFields()
                }
            }
            visualContainer.addView(Ui.horizontalChips(ctx, netChips))

            visualContainer.addView(Ui.text(ctx, "Bảo mật (Security):", 11.5f, AppColors.TEXT_SUB, bold = true).apply {
                setPadding(0, Ui.dp(ctx, 8), 0, Ui.dp(ctx, 4))
            })
            val secs = if (chosenProto == ProxyProtocol.VMESS) listOf("none", "tls") else listOf("none", "tls", "reality")
            val secChips = secs.map { s ->
                Ui.chip(ctx, s.uppercase(Locale.US), vFields.security.equals(s, ignoreCase = true), AppColors.EMERALD) {
                    vFields.security = s
                    pushVisualToRaw()
                    renderVisualFields()
                }
            }
            visualContainer.addView(Ui.horizontalChips(ctx, secChips))

            if (!vFields.network.equals("tcp", ignoreCase = true)) {
                val vWsHostEt = Ui.editText(ctx, vFields.wsHost, "WS / HTTP Host header", InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_URI) { v ->
                    vFields.wsHost = v
                    pushVisualToRaw()
                }
                addField(visualContainer, "WS / HTTP Host:", vWsHostEt)

                val isGrpc = vFields.network.equals("grpc", ignoreCase = true)
                val vPathEt = Ui.editText(ctx, vFields.path, if (isGrpc) "serviceName" else "/path", InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_URI) { v ->
                    vFields.path = v
                    pushVisualToRaw()
                }
                addField(visualContainer, if (isGrpc) "gRPC Service Name:" else "Path:", vPathEt)
            }
        } else if (chosenProto == ProxyProtocol.WIREGUARD) {
            val vWgAddrEt = Ui.editText(ctx, vFields.path, "172.16.0.2/32", InputType.TYPE_CLASS_TEXT) { v ->
                vFields.path = v
                pushVisualToRaw()
            }
            addField(visualContainer, "Địa chỉ TUN nội bộ (Address):", vWgAddrEt)
        }

        val showTlsFields = chosenProto == ProxyProtocol.HYSTERIA2 ||
            ((chosenProto == ProxyProtocol.VLESS || chosenProto == ProxyProtocol.VMESS || chosenProto == ProxyProtocol.TROJAN) &&
                (vFields.security.equals("tls", ignoreCase = true) || vFields.security.equals("reality", ignoreCase = true)))
        if (showTlsFields) {
            val vSniEt = Ui.editText(ctx, vFields.sni, "sni.example.com", InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_URI) { v ->
                vFields.sni = v
                pushVisualToRaw()
            }
            addField(visualContainer, "TLS SNI gốc:", vSniEt)

            if (chosenProto != ProxyProtocol.HYSTERIA2) {
                val vFpEt = Ui.editText(ctx, vFields.fingerprint, "chrome", InputType.TYPE_CLASS_TEXT) { v ->
                    vFields.fingerprint = v
                    pushVisualToRaw()
                }
                addField(visualContainer, "Fingerprint (fp):", vFpEt)
            }
        }

        if ((chosenProto == ProxyProtocol.VLESS || chosenProto == ProxyProtocol.TROJAN) &&
            vFields.security.equals("reality", ignoreCase = true)) {
            val vPbkEt = Ui.editText(ctx, vFields.realityPubKey, "Reality Public Key (pbk)", InputType.TYPE_CLASS_TEXT) { v ->
                vFields.realityPubKey = v
                pushVisualToRaw()
            }
            addField(visualContainer, "Reality Public Key (pbk):", vPbkEt)

            val vSidEt = Ui.editText(ctx, vFields.realityShortId, "Reality Short ID (sid)", InputType.TYPE_CLASS_TEXT) { v ->
                vFields.realityShortId = v
                pushVisualToRaw()
            }
            addField(visualContainer, "Reality Short ID (sid):", vSidEt)
        }
    }

    fun syncVisibilityAndProto() {
        directBox.visibility = if (chosenProto.usesXrayCore) View.GONE else View.VISIBLE
        xrayBox.visibility = if (chosenProto.usesXrayCore) View.VISIBLE else View.GONE
        renderVisualFields()
    }

    fun renderProtoChips() {
        protoRow.removeAllViews()
        for (p in ProxyProtocol.values()) {
            protoRow.addView(Ui.chip(ctx, p.badge, chosenProto == p, UiX.badgeColor(p)) {
                val wasXray = chosenProto.usesXrayCore
                chosenProto = p
                if (!p.usesXrayCore) {
                    if (p == ProxyProtocol.SOCKS5 && portEt.text.toString().trim() == "8080") portEt.setText("1080")
                    if (p == ProxyProtocol.HTTP && portEt.text.toString().trim() == "1080") portEt.setText("8080")
                } else {
                    if (!wasXray || rawEt.text.toString().trim().isEmpty()) {
                        vFields = XrayNodeInspector.defaultFields(p)
                    } else {
                        vFields.protocolType = p
                        pushVisualToRaw()
                    }
                }
                renderProtoChips()
                syncVisibilityAndProto()
            })
        }
    }

    rawEt.addTextChangedListener(object : android.text.TextWatcher {
        override fun beforeTextChanged(s: CharSequence?, start: Int, count: Int, after: Int) {}
        override fun onTextChanged(s: CharSequence?, start: Int, before: Int, count: Int) {}
        override fun afterTextChanged(s: android.text.Editable?) {
            if (isSyncingRaw || !chosenProto.usesXrayCore) return
            val txt = s?.toString()?.trim() ?: ""
            if (txt.isEmpty()) return
            val parsed = XrayNodeInspector.parse(txt, chosenProto) ?: return
            vFields = parsed
            if (chosenProto != parsed.protocolType) {
                chosenProto = parsed.protocolType
                renderProtoChips()
            }
            if (nameEt.text.toString().trim().isEmpty() && parsed.remark.isNotEmpty()) {
                nameEt.setText(parsed.remark)
            }
            renderVisualFields()
        }
    })

    renderProtoChips()
    syncVisibilityAndProto()

    val holder = arrayOfNulls<AlertDialog>(1)
    val row = Ui.hRow(ctx).apply { setPadding(0, Ui.dp(ctx, 14), 0, Ui.dp(ctx, 4)) }
    Ui.addRowItem(row, Ui.actionButton(ctx, if (existing != null) "💾 Lưu thay đổi" else "💾 Thêm máy chủ", AppColors.EMERALD, heightDp = 38, textSizeSp = 12f) {
        val proto = chosenProto
        if (proto.usesXrayCore && rawEt.text.toString().trim().isEmpty()) {
            pushVisualToRaw()
        }
        val raw = rawEt.text.toString().trim()
        if (proto.usesXrayCore) {
            if (raw.isEmpty()) {
                toast("Hãy dán link hoặc nhập Host/Port/UUID cho ${proto.displayName}")
                return@actionButton
            }
            val err = XrayBridge.validateLink(raw)
            if (err != null) {
                toast(err)
                return@actionButton
            }
        }
        val parsed = if (proto.usesXrayCore) NetworkDiagnostics.parseAnyProxyUri(raw)?.second else null
        val host = parsed?.host ?: hostEt.text.toString().trim().trim('[', ']')
        val port = parsed?.port ?: (portEt.text.toString().trim().toIntOrNull() ?: 0)
        if (host.isEmpty() || port !in 1..65535) {
            toast("Địa chỉ Host hoặc Port không hợp lệ")
            return@actionButton
        }
        val cleanNodeSni = if (proto.usesXrayCore) XrayBridge.cleanDomainInput(nodeSpoofEt.text.toString()) else ""
        val base = (existing?.config ?: ProxyConfigModel()).copyConfig()
        val newCfg = base.copy(
            protocolType = parsed?.protocolType ?: proto,
            rawUri = if (proto.usesXrayCore) raw else "",
            host = host,
            port = port,
            username = if (proto.usesXrayCore) "" else userEt.text.toString().trim(),
            password = if (proto.usesXrayCore) "" else passEt.text.toString(),
            nodeSpoofSni = cleanNodeSni
        )
        val name = nameEt.text.toString().trim().ifEmpty { "${newCfg.protocolType.badge} $host:$port" }
        val wasActive = existing != null && isProfileSelected(existing)
        if (existing != null) {
            val idx = profiles.indexOfFirst { it.id == existing.id }
            if (idx >= 0) {
                profiles[idx] = profiles[idx].copy(name = name, config = newCfg)
            } else {
                profiles.add(0, SavedProxyProfile(name = name, config = newCfg))
            }
        } else {
            profiles.add(0, SavedProxyProfile(name = name, config = newCfg))
        }
        SharedStore.saveProfiles(profiles)
        if (wasActive || existing == null) {
            config = mergingUserRules(newCfg, config)
            SharedStore.saveConfig(config)
            if (wasActive && VpnManager.isActiveOrBusy()) doStartVpn(true)
        }
        holder[0]?.dismiss()
        VpnManager.infoBanner = if (existing != null) "✓ Đã cập nhật $name" else "✓ Đã thêm máy chủ $name"
        rebuildCurrentTab()
    }, 1f)
    Ui.addRowItem(row, Ui.actionButton(ctx, "Hủy", AppColors.PILL_DARK, heightDp = 38, textSizeSp = 12f) {
        holder[0]?.dismiss()
    }, 0.45f, 8)
    box.addView(row)

    scroll.addView(box)
    val dlg = AlertDialog.Builder(ctx)
        .setTitle(if (existing != null) "Sửa chi tiết máy chủ" else "Thêm máy chủ thủ công")
        .setView(scroll)
        .create()
    holder[0] = dlg
    dlg.show()
}

private class LiveSpeedGraphView(context: Context) : View(context) {
    private var downSamples: List<Long> = emptyList()
    private var upSamples: List<Long> = emptyList()

    private val gridPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = AppColors.BORDER_DARK
        strokeWidth = 1.5f
        style = Paint.Style.STROKE
    }
    private val downStrokePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = AppColors.EMERALD
        strokeWidth = 3.5f
        style = Paint.Style.STROKE
        strokeCap = Paint.Cap.ROUND
        strokeJoin = Paint.Join.ROUND
    }
    private val downFillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = (0x2E000000 or (AppColors.EMERALD and 0x00FFFFFF))
        style = Paint.Style.FILL
    }
    private val upStrokePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = AppColors.CYAN
        strokeWidth = 2.5f
        style = Paint.Style.STROKE
        strokeCap = Paint.Cap.ROUND
        strokeJoin = Paint.Join.ROUND
    }
    private val path = Path()
    private val fillPath = Path()

    fun updateSamples(down: List<Long>, up: List<Long>) {
        downSamples = down
        upSamples = up
        invalidate()
    }

    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        val w = width.toFloat().coerceAtLeast(1f)
        val h = height.toFloat().coerceAtLeast(1f)
        canvas.drawLine(0f, h * 0.5f, w, h * 0.5f, gridPaint)

        val maxD = downSamples.maxOrNull() ?: 0L
        val maxU = upSamples.maxOrNull() ?: 0L
        val peak = maxOf(1024L, maxOf(maxD, maxU)).toFloat()

        if (downSamples.size >= 2) {
            buildLinePath(downSamples, w, h, peak, path)
            fillPath.set(path)
            fillPath.lineTo(w, h)
            fillPath.lineTo(0f, h)
            fillPath.close()
            canvas.drawPath(fillPath, downFillPaint)
            canvas.drawPath(path, downStrokePaint)
        }
        if (upSamples.size >= 2) {
            buildLinePath(upSamples, w, h, peak, path)
            canvas.drawPath(path, upStrokePaint)
        }
    }

    private fun buildLinePath(samples: List<Long>, w: Float, h: Float, peak: Float, out: Path) {
        out.reset()
        val count = samples.size
        if (count < 2) return
        val stepX = w / (count - 1).toFloat()
        for (i in 0 until count) {
            val x = i * stepX
            val ratio = (samples[i].toFloat() / peak).coerceIn(0f, 1f)
            val y = h - 4f - ratio * (h - 8f)
            if (i == 0) out.moveTo(x, y) else out.lineTo(x, y)
        }
    }
}

package com.proxyan.client

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.app.AlertDialog
import android.app.StatusBarManager
import android.content.ClipData
import android.content.ClipboardManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.drawable.Icon
import android.net.Uri
import android.net.VpnService
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.Toast
import androidx.activity.result.contract.ActivityResultContracts
import androidx.appcompat.app.AppCompatActivity
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import com.journeyapps.barcodescanner.ScanContract
import com.journeyapps.barcodescanner.ScanOptions
import org.json.JSONObject
import java.io.File
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.util.Locale
import java.util.concurrent.Executors

data class AppUpdateInfo(
    val version: String,
    val tagName: String,
    val releaseNotes: String,
    val ipkDownloadUrl: String,
    val apkDownloadUrl: String?,
    val releasePageUrl: String
)

class MainActivity : AppCompatActivity() {
    var config: ProxyConfigModel = ProxyConfigModel()
    val profiles = mutableListOf<SavedProxyProfile>()
    val subGroups = mutableListOf<SubscriptionGroup>()
    val profilePings = mutableMapOf<String, Int>()
    var activePingMs: Int? = null

    var tabIndex = 0
    var searchQuery = ""
    var sortByPing = false
    var groupFilter = "all"

    var isImportingSub = false
    var refreshingSubId: String? = null
    var subError: String? = null

    var isSpeedtesting = false
    var speedtestMbps: Double? = null
    var speedtestProgress: Double = 0.0
    var speedtestInfo = ""
    private var speedTester: DownloadSpeedTester? = null

    var isCheckingServices = false
    var serviceResults: List<ServiceCheckItem> = emptyList()

    var publicIpInfo: PublicIpInfo? = null
    var publicIpLoading = false
    var publicIpError = ""

    var isPingingAll = false
    var isPingingOne = false

    var currentVersion = "5.5"
    var xrayVersion = "Xray-core"
    var updateInfo: AppUpdateInfo? = null
    var updateStatus = ""
    var updateActionMessage = ""
    var isCheckingUpdate = false
    var isDownloadingUpdate = false
    var updateDownloadProgress = 0.0
    var updateDownloadBytesText = ""
    private var updateDownloadConn: HttpURLConnection? = null
    @Volatile private var updateDownloadCancelled = false
    private var pendingInstallApkFile: File? = null

    var isScanningBugHosts = false
    var isScanningCleanIps = false
    var bugHostResults: List<ScanCandidateItem> = emptyList()
    var cleanIpResults: List<ScanCandidateItem> = emptyList()

    var isCheckingDnsUdp = false
    var dnsUdpResult: DnsUdpCheckSummary? = null

    var logsText = "Chưa có nhật ký kết nối."

    lateinit var contentContainer: FrameLayout
    lateinit var bottomBar: LinearLayout
    lateinit var tabButtons: List<TextView>
    val liveUpdaters = mutableListOf<() -> Unit>()

    private var lastVpnStatus: VpnStatus? = null
    private val ioExec = Executors.newCachedThreadPool()

    val vpnPermissionLauncher = registerForActivityResult(ActivityResultContracts.StartActivityForResult()) { res ->
        if (res.resultCode == Activity.RESULT_OK) {
            doStartVpn(false)
        } else {
            VpnManager.infoBanner = "Cần cấp quyền VPN để kết nối"
            rebuildCurrentTab()
        }
    }

    val qrScanLauncher = registerForActivityResult(ScanContract()) { result ->
        val contents = result.contents
        if (!contents.isNullOrBlank()) {
            handleScannedOrPastedText(contents, "QR Camera")
        }
    }

    val galleryQrLauncher = registerForActivityResult(ActivityResultContracts.GetContent()) { uri ->
        if (uri != null) {
            Thread {
                val decoded = QrHelper.decodeQrFromUri(this, uri)
                runOnUiThread {
                    if (!decoded.isNullOrBlank()) {
                        handleScannedOrPastedText(decoded, "QR từ ảnh")
                    } else {
                        toast("Không tìm thấy mã QR trong ảnh")
                    }
                }
            }.start()
        }
    }

    val backupCreateLauncher = registerForActivityResult(ActivityResultContracts.CreateDocument("application/json")) { uri ->
        if (uri != null) {
            try {
                val json = SharedStore.exportBackupJson(config, profiles, subGroups)
                contentResolver.openOutputStream(uri)?.use { it.write(json.toByteArray(Charsets.UTF_8)) }
                VpnManager.infoBanner = "✓ Đã xuất file sao lưu (${profiles.size} máy chủ, ${subGroups.size} Sub)"
            } catch (t: Throwable) {
                VpnManager.lastError = "Lỗi ghi file sao lưu: ${t.localizedMessage}"
            }
            rebuildCurrentTab()
        }
    }

    val backupOpenLauncher = registerForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri != null) {
            try {
                val raw = contentResolver.openInputStream(uri)?.bufferedReader()?.use { it.readText() } ?: ""
                restoreBackupJson(raw, "Tệp")
            } catch (t: Throwable) {
                VpnManager.lastError = "Lỗi đọc file sao lưu: ${t.localizedMessage}"
                rebuildCurrentTab()
            }
        }
    }

    private val vpnListener: () -> Unit = {
        val diskCfg = SharedStore.loadConfig()
        if (diskCfg != config) {
            config = diskCfg
        }
        val cur = VpnManager.status
        if (cur != lastVpnStatus) {
            val prev = lastVpnStatus
            lastVpnStatus = cur
            rebuildCurrentTab()
            if (cur == VpnStatus.CONNECTED && prev != VpnStatus.CONNECTED) {
                if (isAutoCheckIpEnabled()) refreshPublicIp()
            }
        } else {
            refreshLiveLabels()
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        SharedStore.init(this)
        currentVersion = SharedStore.appVersionName(this)
        config = SharedStore.loadConfig()
        profiles.clear()
        profiles.addAll(SharedStore.loadProfiles())
        subGroups.clear()
        subGroups.addAll(SharedStore.loadSubscriptionGroups())
        logsText = SharedStore.readLogs()
        xrayVersion = try { XrayBridge.xrayVersion() } catch (_: Throwable) { "Xray-core" }

        tabIndex = intent?.getIntExtra("open_tab", 0) ?: 0

        buildRootLayout()
        VpnManager.addListener(vpnListener)
        lastVpnStatus = VpnManager.status
        rebuildCurrentTab()

        if (Build.VERSION.SDK_INT >= 33 &&
            ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
            try { requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 101) } catch (_: Throwable) {}
        }

        refreshPublicIp()
        checkForUpdates(silent = true)
        if (config.autoRefreshSubsOnLaunch) refreshAllSubscriptions(onlyStale = true)
        handleIncomingIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleIncomingIntent(intent)
    }

    override fun onResume() {
        super.onResume()
        val diskCfg = SharedStore.loadConfig()
        if (diskCfg != config) {
            config = diskCfg
            rebuildCurrentTab()
        } else {
            refreshLiveLabels()
        }
        val pending = pendingInstallApkFile
        if (pending != null && pending.exists() &&
            (Build.VERSION.SDK_INT < Build.VERSION_CODES.O || packageManager.canRequestPackageInstalls())) {
            pendingInstallApkFile = null
            updateActionMessage = "Đang mở trình cài đặt bản mới..."
            refreshLiveLabels()
            launchApkInstaller(pending)
        }
    }

    override fun onDestroy() {
        VpnManager.removeListener(vpnListener)
        try { speedTester?.cancel() } catch (_: Throwable) {}
        cancelUpdateDownload()
        super.onDestroy()
    }

    private fun buildRootLayout() {
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(AppColors.BG_DARK)
            layoutParams = ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
        }
        contentContainer = FrameLayout(this).apply {
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f)
        }
        bottomBar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            setBackgroundColor(0xFF0F1A2E.toInt())
            setPadding(Ui.dp(this@MainActivity, 6), Ui.dp(this@MainActivity, 6), Ui.dp(this@MainActivity, 6), Ui.dp(this@MainActivity, 8))
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, Ui.dp(this@MainActivity, 56))
        }
        val labels = listOf("🏠 Trang chủ", "🧭 Quy tắc", "⚙️ Cài đặt")
        tabButtons = labels.mapIndexed { idx, label ->
            val tv = TextView(this).apply {
                text = label
                gravity = Gravity.CENTER
                setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 12f)
                layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.MATCH_PARENT, 1f)
                setOnClickListener {
                    if (tabIndex != idx) {
                        tabIndex = idx
                        rebuildCurrentTab()
                    }
                }
            }
            bottomBar.addView(tv)
            tv
        }
        root.addView(contentContainer)
        root.addView(bottomBar)
        setContentView(root)
    }

    fun rebuildCurrentTab() {
        liveUpdaters.clear()
        contentContainer.removeAllViews()
        logsText = SharedStore.readLogs()
        val view = when (tabIndex) {
            0 -> buildHomeTab()
            1 -> buildRoutingTab()
            else -> buildSettingsTab()
        }
        contentContainer.addView(view, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
        updateBottomTabs()
    }

    private fun updateBottomTabs() {
        tabButtons.forEachIndexed { idx, tv ->
            val active = idx == tabIndex
            tv.setTextColor(if (active) AppColors.CYAN else AppColors.TEXT_SUB)
            tv.typeface = if (active) android.graphics.Typeface.DEFAULT_BOLD else android.graphics.Typeface.DEFAULT
            tv.background = if (active) Ui.roundedBg(this, AppColors.PILL_DARK, 10) else null
        }
    }

    fun refreshLiveLabels() {
        liveUpdaters.forEach { try { it() } catch (_: Throwable) {} }
    }

    fun toast(msg: String) {
        Toast.makeText(this, msg, Toast.LENGTH_SHORT).show()
    }

    fun copyToClipboard(label: String, value: String, bannerMsg: String? = null) {
        try {
            val cm = getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
            cm.setPrimaryClip(ClipData.newPlainText(label, value))
            if (bannerMsg != null) {
                VpnManager.infoBanner = bannerMsg
                rebuildCurrentTab()
            } else {
                toast(bannerMsg ?: "✓ Đã copy")
            }
        } catch (t: Throwable) {
            toast("Không copy được: ${t.localizedMessage}")
        }
    }

    fun pasteFromClipboard() {
        try {
            val cm = getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
            val clip = cm.primaryClip
            val text = if (clip != null && clip.itemCount > 0) clip.getItemAt(0).coerceToText(this).toString() else ""
            if (text.isBlank()) {
                VpnManager.lastError = "Clipboard đang trống."
                rebuildCurrentTab()
            } else {
                handleScannedOrPastedText(text, "Clipboard")
            }
        } catch (t: Throwable) {
            VpnManager.lastError = "Không đọc được Clipboard: ${t.localizedMessage}"
            rebuildCurrentTab()
        }
    }

    fun launchQrScan() {
        try {
            val options = ScanOptions().apply {
                setDesiredBarcodeFormats(ScanOptions.QR_CODE)
                setPrompt("Quét mã QR cấu hình Proxyan / V2Ray")
                setBeepEnabled(false)
                setOrientationLocked(false)
            }
            qrScanLauncher.launch(options)
        } catch (t: Throwable) {
            toast("Không mở được Camera quét QR: ${t.localizedMessage}")
        }
    }

    fun launchGalleryQr() {
        try { galleryQrLauncher.launch("image/*") } catch (t: Throwable) {
            toast("Không mở được Thư viện ảnh: ${t.localizedMessage}")
        }
    }

    // MARK: - VPN control

    fun requestConnect() {
        if (VpnManager.status == VpnStatus.CONNECTING) return
        if (VpnManager.status == VpnStatus.CONNECTED) return
        SmartAutoVpnWatcher.markManualUserAction()
        val prepare = VpnService.prepare(this)
        if (prepare != null) {
            vpnPermissionLauncher.launch(prepare)
        } else {
            doStartVpn(false)
        }
    }

    fun doStartVpn(restart: Boolean) {
        try {
            ProxyVpnService.start(this, restart = restart)
            if (restart) {
                VpnManager.infoBanner = "↻ Đang áp dụng cấu hình mới..."
            } else {
                VpnManager.infoBanner = "⚡ Đang kết nối VPN..."
            }
            rebuildCurrentTab()
        } catch (t: Throwable) {
            VpnManager.lastError = "Không khởi động được VPN service: ${t.localizedMessage}"
            rebuildCurrentTab()
        }
    }

    fun requestDisconnect() {
        SmartAutoVpnWatcher.markManualUserAction()
        ProxyVpnService.stop(this)
    }

    fun toggleVpn() {
        if (VpnManager.status == VpnStatus.CONNECTED || VpnManager.status == VpnStatus.CONNECTING) {
            requestDisconnect()
        } else {
            requestConnect()
        }
    }

    fun restartVpnIfConnected() {
        if (VpnManager.status == VpnStatus.CONNECTED || VpnManager.status == VpnStatus.CONNECTING) {
            SharedStore.saveConfig(config)
            doStartVpn(true)
        } else {
            SharedStore.saveConfig(config)
            toast("Đã lưu cấu hình")
        }
    }

    fun resetConnections() {
        if (VpnManager.status != VpnStatus.CONNECTED) return
        ioExec.execute {
            XrayBridge.resetConnections()
            runOnUiThread {
                VpnManager.infoBanner = "♻️ Đã xóa cache kết nối / DNS"
                rebuildCurrentTab()
            }
        }
    }

    fun saveConfigAndRefresh() {
        SharedStore.saveConfig(config)
        ProxyQuickTileService.requestSync(this)
        refreshLiveLabels()
    }

    @SuppressLint("BatteryLife")
    fun requestIgnoreBatteryOptimizations() {
        try {
            if (Build.VERSION.SDK_INT >= 23 && !NetworkDiagnostics.isIgnoringBatteryOptimizations(this)) {
                val intent = Intent(
                    Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS,
                    Uri.parse("package:$packageName")
                )
                startActivity(intent)
            } else {
                toast("✓ Proxyan đã được miễn tối ưu hóa Pin")
            }
        } catch (_: Throwable) {
            try {
                startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
            } catch (t: Throwable) {
                toast("Không mở được cài đặt Pin: ${t.localizedMessage}")
            }
        }
    }

    fun requestAddQuickSettingsTile() {
        if (Build.VERSION.SDK_INT >= 33) {
            try {
                val sbm = getSystemService(StatusBarManager::class.java)
                val cn = ComponentName(this, ProxyQuickTileService::class.java)
                val icon = Icon.createWithResource(this, R.drawable.ic_notif)
                sbm?.requestAddTileService(cn, "Proxyan VPN", icon, ContextCompat.getMainExecutor(this)) { res ->
                    val msg = when (res) {
                        StatusBarManager.TILE_ADD_REQUEST_RESULT_TILE_ADDED -> "✓ Đã thêm ô Proxyan VPN vào Thanh trạng thái!"
                        StatusBarManager.TILE_ADD_REQUEST_RESULT_TILE_ALREADY_ADDED -> "✓ Ô Proxyan VPN đã có sẵn trên Thanh trạng thái"
                        else -> "Kéo thanh thông báo xuống → bấm Sửa (✏️) để kéo ô Proxyan VPN ra ngoài"
                    }
                    toast(msg)
                }
                return
            } catch (_: Throwable) {
            }
        }
        toast("Kéo thanh thông báo xuống → bấm Sửa (✏️) → kéo ô \"Proxyan VPN\" vào khay bật nhanh!")
    }

    fun showHotspotShareQrDialog(ip: String, isHttp: Boolean = false) {
        val port = if (isHttp) config.lanShareHttpPort else config.lanShareSocksPort
        val scheme = if (isHttp) "http" else "socks5"
        val label = if (isHttp) "Proxyan-HTTP" else "Proxyan-Hotspot"
        val link = "$scheme://$ip:$port#$label"
        val bmp = QrHelper.generateQrBitmap(link, 720)
        if (bmp == null) {
            toast("Không tạo được mã QR")
            return
        }
        val box = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(Ui.dp(this@MainActivity, 18), Ui.dp(this@MainActivity, 10), Ui.dp(this@MainActivity, 18), Ui.dp(this@MainActivity, 8))
        }
        val iv = ImageView(this).apply {
            setImageBitmap(bmp)
            layoutParams = LinearLayout.LayoutParams(Ui.dp(this@MainActivity, 230), Ui.dp(this@MainActivity, 230))
        }
        box.addView(iv)
        box.addView(Ui.text(this, "Mở Proxyan trên iPhone / máy khác → Quét mã QR này để xài chung VPN qua Hotspot/Wi-Fi:", 11f, AppColors.TEXT_SUB).apply {
            setPadding(0, Ui.dp(this@MainActivity, 8), 0, Ui.dp(this@MainActivity, 4))
        })
        box.addView(Ui.text(this, link, 11f, AppColors.EMERALD, bold = true, mono = true))
        val row = Ui.hRow(this).apply { setPadding(0, Ui.dp(this@MainActivity, 10), 0, 0) }
        Ui.addRowItem(row, Ui.actionButton(this, "📤 Chia sẻ QR", AppColors.EMERALD, heightDp = 36, textSizeSp = 12f) {
            QrHelper.shareQrBitmap(this, bmp, label)
        }, 1f)
        Ui.addRowItem(row, Ui.actionButton(this, "📋 Copy link", AppColors.BLUE, heightDp = 36, textSizeSp = 12f) {
            copyToClipboard("Proxyan Hotspot", link, "✓ Đã copy $link")
        }, 0.85f, 8)
        box.addView(row)
        AlertDialog.Builder(this)
            .setTitle("📡 Chia sẻ VPN (${scheme.uppercase(Locale.US)} :$port)")
            .setView(box)
            .setNegativeButton("Đóng", null)
            .show()
    }

    // MARK: - Profile merge / selection / ping

    fun mergingUserRules(into: ProxyConfigModel, from: ProxyConfigModel): ProxyConfigModel {
        val next = into.copyConfig()
        next.dnsServer = from.dnsServer
        next.enableUdp = from.enableUdp
        next.bypassLan = from.bypassLan
        next.onDemandKeepAlive = from.onDemandKeepAlive
        next.bypassDomains = from.bypassDomains
        next.mtu = from.mtu
        next.blockAds = from.blockAds
        next.routingMode = from.routingMode
        next.autoSpoofSni = from.autoSpoofSni
        next.enableSpoofSni = from.enableSpoofSni
        next.spoofSni = from.spoofSni
        next.spoofMode = from.spoofMode
        next.verifyPeerCertByName = from.verifyPeerCertByName
        next.enableTlsFragment = from.enableTlsFragment
        next.fragmentPackets = from.fragmentPackets
        next.fragmentLength = from.fragmentLength
        next.fragmentInterval = from.fragmentInterval
        next.fragmentMaxSplit = from.fragmentMaxSplit
        next.blockedDomains = from.blockedDomains
        next.autoRefreshSubsOnLaunch = from.autoRefreshSubsOnLaunch
        next.autoFailover = from.autoFailover
        next.enableLanShare = from.enableLanShare
        next.lanShareSocksPort = from.lanShareSocksPort
        next.lanShareHttpPort = from.lanShareHttpPort
        next.enableMux = from.enableMux
        next.muxConcurrency = from.muxConcurrency
        next.enableUdpNoise = from.enableUdpNoise
        next.udpNoiseLength = from.udpNoiseLength
        next.smartAutoVpnMode = from.smartAutoVpnMode
        next.trustedWifiSsids = from.trustedWifiSsids
        return next
    }

    fun selectProfile(item: SavedProxyProfile, autoConnect: Boolean = true) {
        config = mergingUserRules(item.config, config)
        SharedStore.saveConfig(config)
        activePingMs = profilePings[item.id]?.takeIf { it > 0 }
        if (VpnManager.status == VpnStatus.CONNECTED || VpnManager.status == VpnStatus.CONNECTING) {
            doStartVpn(true)
            VpnManager.infoBanner = "↻ Đang chuyển sang ${item.name}..."
        } else if (autoConnect) {
            VpnManager.infoBanner = "✓ Đã chọn ${item.name}"
            requestConnect()
        } else {
            VpnManager.infoBanner = "✓ Đã chọn ${item.name}"
        }
        rebuildCurrentTab()
    }

    fun isProfileSelected(item: SavedProxyProfile): Boolean {
        if (item.config.protocolType != config.protocolType) return false
        if (item.config.protocolType.usesXrayCore && item.config.rawUri.isNotEmpty() && config.rawUri.isNotEmpty()) {
            return item.config.rawUri == config.rawUri
        }
        return item.config.host == config.host && item.config.port == config.port
    }

    fun togglePinProfile(id: String) {
        val idx = profiles.indexOfFirst { it.id == id }
        if (idx < 0) return
        profiles[idx].isPinned = !profiles[idx].isPinned
        val pinned = profiles[idx].isPinned
        SharedStore.saveProfiles(profiles)
        VpnManager.infoBanner = if (pinned) "⭐ Đã ghim ${profiles[idx].name}" else "Đã bỏ ghim ${profiles[idx].name}"
        rebuildCurrentTab()
    }

    fun deleteProfile(id: String) {
        profiles.removeAll { it.id == id }
        profilePings.remove(id)
        SharedStore.saveProfiles(profiles)
        recountSubGroupNodes()
        rebuildCurrentTab()
    }

    fun deadUnpinnedIds(): List<String> {
        return profiles.filter {
            val p = profilePings[it.id]
            p != null && p < 0 && !it.isPinned && !it.name.lowercase(Locale.US).contains("proxyan")
        }.map { it.id }
    }

    fun performCleanDeadNodes() {
        val toRemove = deadUnpinnedIds()
        if (toRemove.isEmpty()) return
        profiles.removeAll { toRemove.contains(it.id) }
        if (profiles.isEmpty()) {
            val gw = NetworkDiagnostics.detectWifiSubnet(this)?.suggestedGatewayIp ?: "192.168.43.1"
            profiles.add(SavedProxyProfile(name = "Proxyan SOCKS5 (Android)", config = ProxyConfigModel(protocolType = ProxyProtocol.SOCKS5, host = gw, port = 1080)))
        }
        for (id in toRemove) profilePings.remove(id)
        SharedStore.saveProfiles(profiles)
        recountSubGroupNodes()
        VpnManager.infoBanner = "🧹 Đã dọn sạch ${toRemove.size} máy chủ không phản hồi"
        rebuildCurrentTab()
    }

    fun recountSubGroupNodes() {
        var changed = false
        for (i in subGroups.indices) {
            val cnt = profiles.count { it.subscriptionId == subGroups[i].id }
            if (subGroups[i].nodeCount != cnt) {
                subGroups[i].nodeCount = cnt
                changed = true
            }
        }
        if (changed) SharedStore.saveSubscriptionGroups(subGroups)
    }

    fun pingProfile(profile: SavedProxyProfile) {
        if (isPingingOne) return
        isPingingOne = true
        VpnManager.infoBanner = "Đang đo Real Ping HTTP 204 ${profile.name}..."
        val isXray = profile.config.protocolType.usesXrayCore && profile.config.rawUri.isNotEmpty()
        if (isXray) {
            ioExec.execute {
                val map = XrayBridge.pingBatch(listOf(profile.id to profile.config), config, timeoutSec = 4)
                val ms = map[profile.id]
                runOnUiThread {
                    isPingingOne = false
                    profilePings[profile.id] = ms ?: -1
                    activePingMs = ms
                    if (ms == null) {
                        VpnManager.lastError = "Không kết nối được ${profile.name} (HTTP 204 timeout hoặc sai cấu hình)"
                    } else {
                        VpnManager.lastError = null
                    }
                    rebuildCurrentTab()
                }
            }
        } else {
            NetworkChecker.measureRealProxyPing(profile.config, 3500) { ms ->
                isPingingOne = false
                profilePings[profile.id] = ms ?: -1
                activePingMs = ms
                if (ms == null) {
                    VpnManager.lastError = "Proxy ${profile.config.host}:${profile.config.port} không thông ra Internet (HTTP 204 lỗi/timeout)"
                } else {
                    VpnManager.lastError = null
                }
                rebuildCurrentTab()
            }
        }
    }

    fun pingAll(targetProfiles: List<SavedProxyProfile> = profiles, onDone: (() -> Unit)? = null) {
        if (isPingingAll || targetProfiles.isEmpty()) {
            onDone?.invoke()
            return
        }
        isPingingAll = true
        VpnManager.infoBanner = "⚡ Đang đo Real Ping HTTP 204 cho ${targetProfiles.size} máy chủ..."
        for (p in targetProfiles) profilePings.remove(p.id)
        rebuildCurrentTab()

        val xrayItems = targetProfiles.filter { it.config.protocolType.usesXrayCore && it.config.rawUri.isNotEmpty() }
        val directProxyItems = targetProfiles.filter { !(it.config.protocolType.usesXrayCore && it.config.rawUri.isNotEmpty()) }
        val globalCfg = config.copyConfig()

        ioExec.execute {
            val results = java.util.concurrent.ConcurrentHashMap<String, Int>()
            if (directProxyItems.isNotEmpty()) {
                val pool = Executors.newFixedThreadPool(6)
                val latch = java.util.concurrent.CountDownLatch(directProxyItems.size)
                for (item in directProxyItems) {
                    pool.execute {
                        try {
                            val ms = NetworkChecker.probeHttp204ViaProxySync(item.config, timeoutMs = 3000, protect = true)
                            if (ms != null && ms > 0) {
                                results[item.id] = ms
                            }
                        } finally {
                            latch.countDown()
                        }
                    }
                }
                try { latch.await(6, java.util.concurrent.TimeUnit.SECONDS) } catch (_: Throwable) {}
                pool.shutdownNow()
            }

            if (xrayItems.isNotEmpty()) {
                var offset = 0
                while (offset < xrayItems.size) {
                    val end = minOf(offset + XrayBridge.maxPingBatchConfigs, xrayItems.size)
                    val slice = xrayItems.subList(offset, end).map { it.id to it.config }
                    val batchRes = XrayBridge.pingBatch(slice, globalCfg, timeoutSec = 4)
                    for ((id, ms) in batchRes) {
                        if (ms != null && ms > 0) {
                            results[id] = ms
                        }
                    }
                    offset = end
                }
            }

            runOnUiThread {
                for (p in targetProfiles) {
                    profilePings[p.id] = results[p.id] ?: -1
                }
                val alive = targetProfiles.count { (profilePings[it.id] ?: -1) > 0 }
                isPingingAll = false
                VpnManager.infoBanner = "✓ Real Ping HTTP 204 xong: $alive/${targetProfiles.size} máy chủ thông mạng"
                rebuildCurrentTab()
                onDone?.invoke()
            }
        }
    }

    fun autoSelectFastest(candidateProfiles: List<SavedProxyProfile> = profiles, thenConnect: Boolean = true) {
        val pool = candidateProfiles.ifEmpty { profiles }
        if (pool.isEmpty()) {
            VpnManager.lastError = "Chưa có máy chủ nào để tự chọn"
            rebuildCurrentTab()
            return
        }
        val cachedBest = pool.filter { (profilePings[it.id] ?: -1) > 0 }
            .minByOrNull { profilePings[it.id] ?: Int.MAX_VALUE }
        if (!isPingingAll && cachedBest != null) {
            val ms = profilePings[cachedBest.id] ?: 0
            VpnManager.infoBanner = "🚀 Đã chọn máy chủ nhanh nhất: ${cachedBest.name} ($ms ms)"
            selectProfile(cachedBest, autoConnect = thenConnect)
            return
        }
        if (isPingingAll) return
        VpnManager.infoBanner = "⚡ Đang đo ping để tự chọn máy chủ nhanh nhất..."
        pingAll(pool) {
            val best = pool.filter { (profilePings[it.id] ?: -1) > 0 }
                .minByOrNull { profilePings[it.id] ?: Int.MAX_VALUE }
            if (best != null) {
                val ms = profilePings[best.id] ?: 0
                VpnManager.infoBanner = "🚀 Đã chọn máy chủ nhanh nhất: ${best.name} ($ms ms)"
                selectProfile(best, autoConnect = thenConnect)
            } else {
                VpnManager.lastError = "Không tìm thấy máy chủ nào phản hồi khi đo Ping."
                rebuildCurrentTab()
            }
        }
    }

    // MARK: - Import / QR / Backup

    fun handleScannedOrPastedText(raw: String, source: String) {
        val trimmed = raw.trim()
        if (trimmed.isEmpty()) {
            VpnManager.lastError = "$source đang trống."
            rebuildCurrentTab()
            return
        }
        if (trimmed.startsWith("{") && trimmed.contains("\"profiles\"")) {
            try {
                SharedStore.importBackupJson(trimmed)
            } catch (_: Throwable) {
            }
            restoreBackupJson(trimmed, source)
            return
        }
        if (NetworkDiagnostics.isLikelySubscriptionURL(trimmed)) {
            showSubscriptionDialog(prefillUrl = trimmed)
            return
        }
        Thread {
            val parsed = NetworkChecker.parseSubscriptionText(trimmed)
            runOnUiThread {
                if (parsed.isEmpty()) {
                    VpnManager.lastError = "Không nhận diện được cấu hình từ $source (hỗ trợ link VLESS/VMess/Trojan/SS/HY2/WG/SOCKS5/HTTP, Clash YAML & Sub URL)"
                    rebuildCurrentTab()
                    return@runOnUiThread
                }
                profiles.addAll(0, parsed)
                SharedStore.saveProfiles(profiles)
                parsed.firstOrNull()?.let { first ->
                    config = mergingUserRules(first.config, config)
                    SharedStore.saveConfig(config)
                }
                VpnManager.lastError = null
                VpnManager.infoBanner = "✓ Đã nhập ${parsed.size} máy chủ từ $source"
                tabIndex = 0
                rebuildCurrentTab()
            }
        }.start()
    }

    fun restoreBackupJson(raw: String, sourceLabel: String) {
        try {
            val payload = SharedStore.importBackupJson(raw)
            config = payload.config
            if (payload.profiles.isNotEmpty()) {
                profiles.clear()
                profiles.addAll(payload.profiles)
            }
            subGroups.clear()
            subGroups.addAll(payload.subscriptionGroups)
            profilePings.clear()
            VpnManager.lastError = null
            VpnManager.infoBanner = "✓ Đã khôi phục ${profiles.size} máy chủ & ${subGroups.size} gói Sub từ $sourceLabel"
            if (VpnManager.status == VpnStatus.CONNECTED) doStartVpn(true)
            rebuildCurrentTab()
        } catch (t: Throwable) {
            VpnManager.lastError = "File sao lưu không hợp lệ: ${t.localizedMessage}"
            rebuildCurrentTab()
        }
    }

    fun exportBackupFile() {
        val name = SharedStore.makeBackupFileName()
        try { backupCreateLauncher.launch(name) } catch (t: Throwable) {
            toast("Không mở được trình chọn tệp: ${t.localizedMessage}")
        }
    }

    fun importBackupFile() {
        try { backupOpenLauncher.launch(arrayOf("application/json", "text/plain", "*/*")) } catch (t: Throwable) {
            toast("Không mở được trình chọn tệp: ${t.localizedMessage}")
        }
    }

    fun copyBackupClipboard() {
        val json = SharedStore.exportBackupJson(config, profiles, subGroups)
        copyToClipboard("Proxyan Backup", json, "✓ Đã copy bản sao lưu (${profiles.size} máy chủ, ${subGroups.size} Sub)")
    }

    fun pasteBackupClipboard() {
        try {
            val cm = getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
            val clip = cm.primaryClip
            val raw = if (clip != null && clip.itemCount > 0) clip.getItemAt(0).coerceToText(this).toString().trim() else ""
            if (raw.isEmpty()) {
                VpnManager.lastError = "Clipboard đang trống."
                rebuildCurrentTab()
            } else {
                restoreBackupJson(raw, "Clipboard")
            }
        } catch (t: Throwable) {
            VpnManager.lastError = "Lỗi đọc Clipboard: ${t.localizedMessage}"
            rebuildCurrentTab()
        }
    }

    // MARK: - Subscriptions

    fun importNewSubscription(url: String, preferredName: String) {
        val cleanUrl = url.trim()
        if (cleanUrl.isEmpty()) {
            subError = "Vui lòng nhập URL Subscription"
            rebuildCurrentTab()
            return
        }
        val existing = subGroups.firstOrNull { it.url.equals(cleanUrl, ignoreCase = true) }
        val targetId = existing?.id ?: java.util.UUID.randomUUID().toString()
        val nameToUse = preferredName.trim().ifEmpty { existing?.name ?: "" }
        isImportingSub = true
        refreshingSubId = targetId
        subError = null
        rebuildCurrentTab()
        NetworkChecker.importSubscription(cleanUrl, targetId, nameToUse) { res ->
            isImportingSub = false
            refreshingSubId = null
            res.onSuccess { out ->
                applyImportedSubscription(targetId, out.suggestedName, cleanUrl, out.quota, out.profiles)
                VpnManager.infoBanner = "✓ Đã nhập gói \"${out.suggestedName}\" (${out.profiles.size} máy chủ)"
            }.onFailure { err ->
                subError = err.localizedMessage ?: "Lỗi nhập Subscription"
            }
            rebuildCurrentTab()
        }
    }

    fun refreshSubscriptionGroup(group: SubscriptionGroup) {
        if (isImportingSub) return
        isImportingSub = true
        refreshingSubId = group.id
        subError = null
        rebuildCurrentTab()
        NetworkChecker.importSubscription(group.url, group.id, group.name) { res ->
            isImportingSub = false
            refreshingSubId = null
            res.onSuccess { out ->
                applyImportedSubscription(group.id, group.name.ifEmpty { out.suggestedName }, group.url, out.quota ?: group.quota, out.profiles)
            }.onFailure { err ->
                subError = "Lỗi làm mới ${group.name}: ${err.localizedMessage}"
                VpnManager.lastError = subError
            }
            rebuildCurrentTab()
        }
    }

    fun refreshAllSubscriptions(onlyStale: Boolean) {
        if (isImportingSub || subGroups.isEmpty()) return
        val now = System.currentTimeMillis() / 1000.0
        val snapshot = if (onlyStale) subGroups.filter { (now - it.updatedAtEpoch) > 12 * 3600 } else subGroups.toList()
        if (snapshot.isEmpty()) return
        isImportingSub = true
        if (!onlyStale) subError = null
        rebuildCurrentTab()

        var remaining = snapshot.size
        var totalImported = 0
        var successCount = 0
        var lastErr: String? = null
        for (grp in snapshot) {
            NetworkChecker.importSubscription(grp.url, grp.id, grp.name) { res ->
                remaining--
                res.onSuccess { out ->
                    successCount++
                    totalImported += out.profiles.size
                    mergeSubscriptionProfiles(grp.id, grp.name.ifEmpty { out.suggestedName }, grp.url, out.quota ?: grp.quota, out.profiles)
                }.onFailure { err ->
                    lastErr = "${grp.name}: ${err.localizedMessage}"
                }
                if (remaining <= 0) {
                    isImportingSub = false
                    refreshingSubId = null
                    if (successCount > 0) {
                        VpnManager.infoBanner = "✓ Đã cập nhật $totalImported máy chủ từ $successCount/${snapshot.size} gói Sub"
                        if (!onlyStale) pingAll()
                    } else if (!onlyStale && lastErr != null) {
                        subError = lastErr
                        VpnManager.lastError = lastErr
                    }
                    rebuildCurrentTab()
                }
            }
        }
    }

    fun applyImportedSubscription(
        groupId: String,
        name: String,
        url: String,
        quota: SubscriptionQuota?,
        importedProfiles: List<SavedProxyProfile>
    ) {
        mergeSubscriptionProfiles(groupId, name, url, quota, importedProfiles)
        if (VpnManager.status == VpnStatus.DISCONNECTED) {
            importedProfiles.firstOrNull()?.let { first ->
                config = mergingUserRules(first.config, config)
                SharedStore.saveConfig(config)
            }
        }
        activePingMs = null
        rebuildCurrentTab()
        pingAll(importedProfiles)
    }

    fun mergeSubscriptionProfiles(
        groupId: String,
        name: String,
        url: String,
        quota: SubscriptionQuota?,
        importedProfiles: List<SavedProxyProfile>
    ) {
        val previousPinnedKeys = profiles
            .filter { it.subscriptionId == groupId && it.isPinned }
            .map { "${it.config.protocolType.raw}|${it.config.host}:${it.config.port}|${it.name}" }
            .toSet()
        val mergedImports = importedProfiles.map { item ->
            val k = "${item.config.protocolType.raw}|${item.config.host}:${item.config.port}|${item.name}"
            if (previousPinnedKeys.contains(k)) item.copy(isPinned = true) else item
        }
        val updatedGroup = SubscriptionGroup(
            id = groupId,
            name = name,
            url = url,
            updatedAtEpoch = System.currentTimeMillis() / 1000.0,
            quota = quota,
            nodeCount = mergedImports.size
        )
        val gIdx = subGroups.indexOfFirst { it.id == groupId }
        if (gIdx >= 0) subGroups[gIdx] = updatedGroup else subGroups.add(updatedGroup)
        SharedStore.saveSubscriptionGroups(subGroups)

        val preserved = profiles.filter { it.subscriptionId != groupId }
        profiles.clear()
        profiles.addAll(mergedImports + preserved)
        SharedStore.saveProfiles(profiles)
    }

    fun deleteSubscriptionGroup(group: SubscriptionGroup) {
        subGroups.removeAll { it.id == group.id }
        SharedStore.saveSubscriptionGroups(subGroups)
        profiles.removeAll { it.subscriptionId == group.id }
        if (profiles.isEmpty()) {
            val gw = NetworkDiagnostics.detectWifiSubnet(this)?.suggestedGatewayIp ?: "192.168.43.1"
            profiles.add(SavedProxyProfile(name = "Proxyan SOCKS5 (Android)", config = ProxyConfigModel(protocolType = ProxyProtocol.SOCKS5, host = gw, port = 1080)))
            SharedStore.saveProfiles(profiles)
        }
        VpnManager.infoBanner = "✓ Đã xóa gói Sub \"${group.name}\""
        rebuildCurrentTab()
    }

    // MARK: - Public IP / Speedtest / Services

    fun refreshPublicIp() {
        if (publicIpLoading) return
        publicIpLoading = true
        publicIpError = ""
        refreshLiveLabels()
        NetworkChecker.fetchPublicIp { res ->
            publicIpLoading = false
            res.onSuccess { info ->
                publicIpInfo = info
                publicIpError = ""
            }.onFailure {
                publicIpError = "Không tra được IP: lỗi mạng hoặc proxy chưa thông"
            }
            refreshLiveLabels()
        }
    }

    fun toggleSpeedtest() {
        if (isSpeedtesting) {
            speedTester?.cancel()
            isSpeedtesting = false
            speedtestInfo = "Đã dừng đo tốc độ"
            refreshLiveLabels()
            return
        }
        isSpeedtesting = true
        speedtestProgress = 0.0
        speedtestMbps = null
        speedtestInfo = "Đang tải dữ liệu đo tốc độ..."
        refreshLiveLabels()
        val tester = DownloadSpeedTester()
        speedTester = tester
        tester.start(
            onProgress = { mbps, _, prog ->
                speedtestMbps = mbps
                speedtestProgress = prog
                speedtestInfo = String.format(Locale.US, "%.1f Mbps", mbps)
                refreshLiveLabels()
            },
            onCompletion = { res ->
                isSpeedtesting = false
                res.onSuccess { (mbps, bps, totalBytes) ->
                    speedtestMbps = mbps
                    speedtestProgress = 1.0
                    speedtestInfo = String.format(Locale.US, "%.1f Mbps • %s/s • %.1f MB", mbps, SharedStore.formatBytes(bps), totalBytes / 1048576.0)
                }.onFailure { err ->
                    speedtestInfo = err.localizedMessage ?: "Lỗi đo tốc độ"
                }
                refreshLiveLabels()
            }
        )
    }

    fun runServiceUnlockCheck() {
        if (isCheckingServices) return
        isCheckingServices = true
        refreshLiveLabels()
        NetworkChecker.checkPopularServices { list ->
            serviceResults = list
            isCheckingServices = false
            refreshLiveLabels()
        }
    }

    fun runDnsAndUdpCheck() {
        if (isCheckingDnsUdp) return
        isCheckingDnsUdp = true
        refreshLiveLabels()
        NetworkChecker.checkDnsLeakAndUdp(
            isVpnConnected = VpnManager.status == VpnStatus.CONNECTED,
            routingMode = config.routingMode
        ) { summary ->
            dnsUdpResult = summary
            isCheckingDnsUdp = false
            refreshLiveLabels()
        }
    }

    fun runBugHostScan() {
        if (isScanningBugHosts) return
        isScanningBugHosts = true
        refreshLiveLabels()
        NetworkChecker.scanBugHosts { list ->
            bugHostResults = list
            isScanningBugHosts = false
            if (list.isEmpty()) toast("Không tìm thấy Bug Host :443 nào thông (thử lại trên 4G)")
            refreshLiveLabels()
        }
    }

    fun runCleanIpScan() {
        if (isScanningCleanIps) return
        isScanningCleanIps = true
        refreshLiveLabels()
        NetworkChecker.scanCloudflareCleanIps { list ->
            cleanIpResults = list
            isScanningCleanIps = false
            if (list.isEmpty()) toast("Không tìm thấy IP sạch Cloudflare :443 nào thông")
            refreshLiveLabels()
        }
    }

    fun applyBugHostAsSpoofSni(domain: String) {
        val cleanSni = XrayBridge.cleanDomainInput(domain)
        if (cleanSni.isEmpty()) return
        config.enableSpoofSni = true
        config.spoofSni = cleanSni
        SharedStore.saveConfig(config)
        if (VpnManager.isActiveOrBusy()) doStartVpn(true)
        VpnManager.infoBanner = "🛡 Đã đặt Spoof SNI chung: $cleanSni"
        refreshLiveLabels()
    }

    fun applyBugHostToActiveNode(domain: String) {
        val cleanSni = XrayBridge.cleanDomainInput(domain)
        if (cleanSni.isEmpty()) return
        val idx = profiles.indexOfFirst { isProfileSelected(it) }
        if (idx >= 0) {
            profiles[idx].config.nodeSpoofSni = cleanSni
            SharedStore.saveProfiles(profiles)
            config.nodeSpoofSni = cleanSni
            SharedStore.saveConfig(config)
            if (VpnManager.isActiveOrBusy()) doStartVpn(true)
            VpnManager.infoBanner = "🛡 Đã gắn Spoof SNI riêng \"$cleanSni\" cho ${profiles[idx].name}"
        } else {
            config.enableSpoofSni = true
            config.spoofSni = cleanSni
            SharedStore.saveConfig(config)
            if (VpnManager.isActiveOrBusy()) doStartVpn(true)
            VpnManager.infoBanner = "🛡 Đã áp Spoof SNI \"$cleanSni\""
        }
        refreshLiveLabels()
    }

    fun applyCleanIpToActiveNode(cleanIp: String) {
        val targetIp = cleanIp.trim()
        if (targetIp.isEmpty()) return
        val idx = profiles.indexOfFirst { isProfileSelected(it) }
        if (idx < 0) {
            VpnManager.lastError = "Hãy chọn 1 máy chủ Xray (WS/TLS/HTTPUpgrade/XHTTP) ở Trang chủ trước khi áp IP sạch."
            rebuildCurrentTab()
            return
        }
        val targetProf = profiles[idx]
        if (!targetProf.config.protocolType.usesXrayCore) {
            VpnManager.lastError = "Máy chủ đang chọn là ${targetProf.config.protocolType.badge} — chỉ áp dụng đổi IP sạch Cloudflare cho các node Xray."
            rebuildCurrentTab()
            return
        }
        val fields = XrayNodeInspector.parse(targetProf.config.rawUri, targetProf.config.protocolType)
        if (fields == null) {
            VpnManager.lastError = "Không đọc được link Xray của ${targetProf.name} để đổi IP."
            rebuildCurrentTab()
            return
        }
        val oldHost = fields.host
        if (!NetworkDiagnostics.isRawIPAddress(oldHost) && oldHost.isNotEmpty()) {
            if (fields.sni.isEmpty() && (fields.security == "tls" || fields.security == "reality")) {
                fields.sni = oldHost
            }
            if (fields.wsHost.isEmpty() && fields.network != "tcp") {
                fields.wsHost = oldHost
            }
        }
        fields.host = targetIp
        val rebuilt = XrayNodeInspector.buildUri(fields, targetProf.name)
        if (rebuilt == null) {
            VpnManager.lastError = "Không thể cập nhật link Xray cho ${targetProf.name}."
            rebuildCurrentTab()
            return
        }
        profiles[idx].config.rawUri = rebuilt
        profiles[idx].config.host = targetIp
        SharedStore.saveProfiles(profiles)
        config = mergingUserRules(profiles[idx].config, config)
        SharedStore.saveConfig(config)
        profilePings.remove(targetProf.id)
        if (VpnManager.isActiveOrBusy()) doStartVpn(true)
        VpnManager.lastError = null
        VpnManager.infoBanner = "🌐 Đã đổi IP node ${targetProf.name} → $targetIp"
        rebuildCurrentTab()
    }

    // MARK: - Update checker

    fun checkForUpdates(silent: Boolean = false) {
        if (isCheckingUpdate) return
        isCheckingUpdate = true
        if (!silent) updateStatus = "Đang kiểm tra bản mới..."
        refreshLiveLabels()
        ioExec.execute {
            var conn: HttpURLConnection? = null
            try {
                conn = (URL("https://api.github.com/repos/tomngoac-alt/proxyan-ios/releases/latest").openConnection() as HttpURLConnection).apply {
                    requestMethod = "GET"
                    connectTimeout = 8000
                    readTimeout = 8000
                    setRequestProperty("User-Agent", "Proxyan-Android/$currentVersion")
                }
                val code = conn.responseCode
                if (code == 403 || code == 429) {
                    runOnUiThread {
                        isCheckingUpdate = false
                        if (!silent) updateStatus = "GitHub giới hạn tần suất, thử lại sau ít phút"
                        refreshLiveLabels()
                    }
                    return@execute
                }
                val body = conn.inputStream.bufferedReader().use { it.readText() }
                val json = JSONObject(body)
                val tag = json.optString("tag_name", "")
                val htmlUrl = json.optString("html_url", "https://github.com/tomngoac-alt/proxyan-ios/releases")
                val notes = json.optString("body", "")
                val remoteVer = tag.lowercase(Locale.US).replace("v", "").substringBefore("-")
                var ipaUrl = htmlUrl
                var universalApkUrl: String? = null
                var arm64ApkUrl: String? = null
                val assets = json.optJSONArray("assets")
                if (assets != null) {
                    for (i in 0 until assets.length()) {
                        val a = assets.optJSONObject(i) ?: continue
                        val name = a.optString("name", "").lowercase(Locale.US)
                        val dl = a.optString("browser_download_url", "")
                        if (name.endsWith(".ipa")) ipaUrl = dl
                        if (name.endsWith(".apk")) {
                            if (name.contains("arm64") || name.contains("v8a")) arm64ApkUrl = dl else universalApkUrl = dl
                        }
                    }
                }
                val prefersArm64 = Build.SUPPORTED_ABIS.any { it.equals("arm64-v8a", ignoreCase = true) }
                val apkUrl = if (prefersArm64 && !arm64ApkUrl.isNullOrEmpty()) arm64ApkUrl else (universalApkUrl ?: arm64ApkUrl)
                runOnUiThread {
                    isCheckingUpdate = false
                    if (isVersionNewer(remoteVer, currentVersion)) {
                        updateInfo = AppUpdateInfo(remoteVer, tag, notes, ipaUrl, apkUrl, htmlUrl)
                        updateStatus = "Có phiên bản mới v$remoteVer!"
                    } else {
                        updateInfo = null
                        if (!silent) updateStatus = "✓ Bạn đang dùng bản mới nhất (v$currentVersion)"
                    }
                    refreshLiveLabels()
                    if (tabIndex == 2) rebuildCurrentTab()
                }
            } catch (t: Throwable) {
                runOnUiThread {
                    isCheckingUpdate = false
                    if (!silent) updateStatus = "Không thể kiểm tra: ${t.localizedMessage}"
                    refreshLiveLabels()
                }
            } finally {
                try { conn?.disconnect() } catch (_: Throwable) {}
            }
        }
    }

    private fun isVersionNewer(remote: String, current: String): Boolean {
        val r = remote.split(".").mapNotNull { it.toIntOrNull() }
        val c = current.split(".").mapNotNull { it.toIntOrNull() }
        if (r.isEmpty()) return false
        val n = maxOf(r.size, c.size)
        for (i in 0 until n) {
            val rv = r.getOrElse(i) { 0 }
            val cv = c.getOrElse(i) { 0 }
            if (rv != cv) return rv > cv
        }
        return false
    }

    fun cancelUpdateDownload() {
        if (!isDownloadingUpdate) return
        updateDownloadCancelled = true
        try { updateDownloadConn?.disconnect() } catch (_: Throwable) {}
    }

    fun openUpdateDownload() {
        val info = updateInfo ?: return
        if (isDownloadingUpdate) {
            cancelUpdateDownload()
            return
        }
        val urlStr = info.apkDownloadUrl
        if (urlStr.isNullOrBlank()) {
            try { startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(info.releasePageUrl))) } catch (t: Throwable) {
                toast("Không mở được trình duyệt: ${t.localizedMessage}")
            }
            return
        }
        isDownloadingUpdate = true
        updateDownloadProgress = 0.0
        updateDownloadBytesText = "0%"
        updateActionMessage = "Đang tải bản v${info.version}..."
        updateDownloadCancelled = false
        refreshLiveLabels()
        val appContext = applicationContext
        Thread {
            var conn: HttpURLConnection? = null
            val dir = File(appContext.cacheDir, "update").apply { mkdirs() }
            val apkFile = File(dir, "ProxyanClient-update.apk")
            try {
                conn = (URL(urlStr).openConnection() as HttpURLConnection).apply {
                    requestMethod = "GET"
                    instanceFollowRedirects = true
                    connectTimeout = 15000
                    readTimeout = 30000
                    setRequestProperty("User-Agent", "Proxyan-Android/$currentVersion")
                }
                updateDownloadConn = conn
                val code = conn.responseCode
                if (code !in 200..299) throw IllegalStateException("HTTP $code")
                val total = conn.contentLengthLong.takeIf { it > 0 } ?: 0L
                var downloaded = 0L
                var lastReportMs = 0L
                conn.inputStream.use { inp ->
                    FileOutputStream(apkFile).use { out ->
                        val buf = ByteArray(32 * 1024)
                        while (true) {
                            if (updateDownloadCancelled) throw InterruptedException("Đã hủy tải")
                            val n = inp.read(buf)
                            if (n <= 0) break
                            out.write(buf, 0, n)
                            downloaded += n
                            val now = System.currentTimeMillis()
                            if (now - lastReportMs >= 220 || (total > 0 && downloaded >= total)) {
                                lastReportMs = now
                                val prog = if (total > 0) (downloaded.toDouble() / total.toDouble()).coerceIn(0.0, 1.0) else 0.0
                                updateDownloadProgress = prog
                                updateDownloadBytesText = if (total > 0) {
                                    "${(prog * 100).toInt()}% (${SharedStore.formatBytes(downloaded)} / ${SharedStore.formatBytes(total)})"
                                } else {
                                    SharedStore.formatBytes(downloaded)
                                }
                                runOnUiThread { refreshLiveLabels() }
                            }
                        }
                    }
                }
                if (apkFile.length() < 1_000_000L) throw IllegalStateException("File APK tải về không hợp lệ")
                runOnUiThread {
                    isDownloadingUpdate = false
                    updateDownloadProgress = 1.0
                    updateDownloadBytesText = "100%"
                    updateActionMessage = "✓ Đã tải xong APK v${info.version} — đang mở trình cài đặt..."
                    refreshLiveLabels()
                    launchApkInstaller(apkFile)
                }
            } catch (t: Throwable) {
                runOnUiThread {
                    isDownloadingUpdate = false
                    updateActionMessage = if (updateDownloadCancelled) "Đã hủy tải APK." else "Lỗi tải APK: ${t.localizedMessage}"
                    refreshLiveLabels()
                }
            } finally {
                updateDownloadConn = null
                try { conn?.disconnect() } catch (_: Throwable) {}
            }
        }.start()
    }

    private fun launchApkInstaller(apkFile: File) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !packageManager.canRequestPackageInstalls()) {
            pendingInstallApkFile = apkFile
            updateActionMessage = "Hãy bật \"Cài đặt ứng dụng không rõ nguồn gốc\" cho Proxyan rồi quay lại app để cài đặt."
            refreshLiveLabels()
            try {
                startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName")))
            } catch (t: Throwable) {
                toast("Không mở được cài đặt quyền cài APK: ${t.localizedMessage}")
            }
            return
        }
        try {
            val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", apkFile)
            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
        } catch (t: Throwable) {
            updateActionMessage = "Không mở được trình cài đặt: ${t.localizedMessage}"
            refreshLiveLabels()
        }
    }

    fun openReleasePage() {
        val info = updateInfo ?: return
        try { startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(info.releasePageUrl))) } catch (_: Throwable) {}
    }

    // MARK: - UI prefs / intents

    fun isAutoCheckIpEnabled(): Boolean = getSharedPreferences("proxyan_ui", MODE_PRIVATE).getBoolean("auto_check_ip", true)
    fun setAutoCheckIpEnabled(v: Boolean) { getSharedPreferences("proxyan_ui", MODE_PRIVATE).edit().putBoolean("auto_check_ip", v).apply() }

    private fun handleIncomingIntent(intent: Intent?) {
        if (intent == null) return
        if (intent.getBooleanExtra("tile_auto_connect", false)) {
            intent.removeExtra("tile_auto_connect")
            requestConnect()
            return
        }
        when (intent.action) {
            Intent.ACTION_SEND -> {
                if (intent.type?.startsWith("text/") == true) {
                    val text = intent.getStringExtra(Intent.EXTRA_TEXT)
                    if (!text.isNullOrBlank()) handleScannedOrPastedText(text, "Chia sẻ")
                }
            }
            Intent.ACTION_VIEW -> {
                val uri = intent.data ?: return
                if (uri.scheme?.lowercase(Locale.US) == "proxyan") {
                    handleProxyanUri(uri)
                } else {
                    handleScannedOrPastedText(uri.toString(), "Liên kết")
                }
            }
        }
    }

    private fun handleProxyanUri(uri: Uri) {
        val action = (uri.host ?: uri.path?.trim('/') ?: "").lowercase(Locale.US)
        val q = uri.getQueryParameter("best")
        tabIndex = 0
        when (action) {
            "connect", "start" -> {
                if (q == "1" || q == "true") autoSelectFastest() else requestConnect()
            }
            "fast", "best" -> autoSelectFastest()
            "disconnect", "stop" -> {
                requestDisconnect()
                VpnManager.infoBanner = "⚡ Phím tắt: Đã ngắt kết nối VPN"
                rebuildCurrentTab()
            }
            "toggle" -> toggleVpn()
            "mode" -> {
                val t = uri.getQueryParameter("type")?.lowercase(Locale.US) ?: ""
                config.routingMode = if (t == "vn" || t == "bypass" || t == "bypass_vn") RoutingMode.BYPASS_VN else RoutingMode.GLOBAL
                SharedStore.saveConfig(config)
                if (VpnManager.isActiveOrBusy()) doStartVpn(true)
                VpnManager.infoBanner = "⚡ Đã chuyển chế độ: ${config.routingMode.shortLabel}"
                rebuildCurrentTab()
            }
            "import", "add" -> {
                val target = uri.getQueryParameter("url")
                if (!target.isNullOrBlank()) handleScannedOrPastedText(target, "URL Scheme")
            }
            "hotspot" -> {
                val on = uri.getQueryParameter("on")
                config.enableLanShare = (on == null || on == "1" || on == "true")
                SharedStore.saveConfig(config)
                if (VpnManager.isActiveOrBusy()) doStartVpn(true)
                VpnManager.infoBanner = if (config.enableLanShare) "📡 Đã bật phát Proxy qua Hotspot/LAN" else "Đã tắt phát Proxy qua Hotspot/LAN"
                rebuildCurrentTab()
            }
        }
    }
}

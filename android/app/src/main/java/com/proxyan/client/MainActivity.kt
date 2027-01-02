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
import android.text.InputType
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
    var countryFilter = ""
    var backupPasswordDraft = ""
    private lateinit var miniPlayerBar: LinearLayout
    private lateinit var miniTitleTv: TextView
    private lateinit var miniPlayBtn: TextView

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

    var currentVersion = "7.1"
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

    // v7.0 IP Cleanliness & Deep Unlock state
    var isCheckingIpQuality = false
    var ipQualityReport: IpQualityReport? = null

    // v5.6 state
    var isRunningDiagnostics = false
    var fullDiagnostics: FullDiagnosticsSummary? = null
    var isProbingMtu = false
    var mtuProbeResult: MtuProbeResult? = null
    var detectedCarrier: CarrierProfileInfo? = null
    var detectedCarrierRaw = ""
    var isDownloadingBlocklist = false
    var blocklistImportStatus = ""
    var blocklistUrlDraft = ""
    var appLockPinDraft = ""
    var appLockMessage = ""
    @Volatile var appLocked = false
    private var skipNextAutoLock = false
    private var lockOverlayView: FrameLayout? = null
    var appLockError = ""
    // v5.7 state
    var isGeneratingWarp = false
    var isOptimizingSub = false
    var trafficRecords: List<TrafficRecord> = emptyList()
    var persistentMusicWebView: android.webkit.WebView? = null
    var showMusicApiKeyBox = false
    var optimizeWithCleanIp = false
    private lateinit var hiddenMusicHost: FrameLayout
    private val musicListener: () -> Unit = { refreshLiveLabels() }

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
        AppColors.applyTheme(SharedStore.appThemeMode)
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
        if (SharedStore.appLockEnabled && SharedStore.appLockPinHash.isNotEmpty()) {
            appLocked = true
        }
        updateLockOverlay()
        VpnManager.addListener(vpnListener)
        MusicController.addListener(musicListener)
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
        skipNextAutoLock = false
        updateLockOverlay()
        SmartAutoVpnWatcher.scheduleEvaluate(this, 500L)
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

    override fun onStop() {
        super.onStop()
        if (!isChangingConfigurations && !skipNextAutoLock && SharedStore.appLockEnabled && SharedStore.appLockPinHash.isNotEmpty()) {
            appLocked = true
            updateLockOverlay()
        }
    }

    override fun onDestroy() {
        VpnManager.removeListener(vpnListener)
        MusicController.removeListener(musicListener)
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
        val labels = listOf("🏠 Trang chủ", "🧭 Quy tắc", "⚙️ Cài đặt", "🎵 Nhạc")
        tabButtons = labels.mapIndexed { idx, label ->
            val tv = TextView(this).apply {
                text = label
                gravity = Gravity.CENTER
                setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 11f)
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
        // v6.1 Floating Mini-Player Bar above bottomBar
        miniPlayerBar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setBackgroundColor(0xFF14223B.toInt())
            setPadding(Ui.dp(this@MainActivity, 10), Ui.dp(this@MainActivity, 6), Ui.dp(this@MainActivity, 10), Ui.dp(this@MainActivity, 6))
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT)
            visibility = View.GONE
            setOnClickListener {
                tabIndex = 3
                rebuildCurrentTab()
            }
        }
        miniTitleTv = Ui.text(this, "", 12f, AppColors.TEXT_MAIN, bold = true).apply { maxLines = 1 }
        Ui.addRowItem(miniPlayerBar, miniTitleTv, 1f)
        miniPlayBtn = Ui.smallButton(this, "⏸", AppColors.EMERALD, AppColors.TEXT_MAIN, 30) {
            MusicController.togglePlayPause(this)
            updateMiniPlayerUi()
        }
        miniPlayerBar.addView(miniPlayBtn)
        miniPlayerBar.addView(Ui.smallButton(this, "⏭", AppColors.PILL_DARK, AppColors.TEXT_MAIN, 30) {
            MusicController.playNext(this)
            updateMiniPlayerUi()
        }.apply { Ui.setMargins(this, 6, 0, 0, 0) })
        root.addView(miniPlayerBar)
        root.addView(bottomBar)
        val wrapper = FrameLayout(this).apply {
            layoutParams = ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
        }
        hiddenMusicHost = FrameLayout(this).apply {
            layoutParams = FrameLayout.LayoutParams(1, 1)
        }
        wrapper.addView(hiddenMusicHost)
        wrapper.addView(root, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
        lockOverlayView = buildAppLockOverlay()
        wrapper.addView(lockOverlayView, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
        setContentView(wrapper)
    }

    private fun buildAppLockOverlay(): FrameLayout {
        val overlay = FrameLayout(this).apply {
            setBackgroundColor(AppColors.BG_DARK)
            isClickable = true
            isFocusable = true
            visibility = View.GONE
        }
        val col = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(Ui.dp(this@MainActivity, 24), Ui.dp(this@MainActivity, 24), Ui.dp(this@MainActivity, 24), Ui.dp(this@MainActivity, 24))
            layoutParams = FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
        }
        col.addView(Ui.text(this, "🔒", 44f, AppColors.CYAN).apply { gravity = Gravity.CENTER })
        col.addView(Ui.text(this, "Proxyan đã khóa", 20f, AppColors.TEXT_MAIN, bold = true).apply {
            gravity = Gravity.CENTER
            setPadding(0, Ui.dp(this@MainActivity, 8), 0, 0)
        })
        col.addView(Ui.text(this, "Nhập mã PIN 4 số để mở khóa", 12f, AppColors.TEXT_SUB).apply {
            gravity = Gravity.CENTER
            setPadding(0, Ui.dp(this@MainActivity, 4), 0, Ui.dp(this@MainActivity, 12))
        })
        val pinEt = Ui.editText(this, "", "PIN 4 chữ số", InputType.TYPE_CLASS_NUMBER or InputType.TYPE_NUMBER_VARIATION_PASSWORD).apply {
            gravity = Gravity.CENTER
            filters = arrayOf(android.text.InputFilter.LengthFilter(4))
        }
        col.addView(pinEt)
        val errTv = Ui.text(this, "", 12f, AppColors.RED, bold = true).apply {
            gravity = Gravity.CENTER
            setPadding(0, Ui.dp(this@MainActivity, 8), 0, 0)
        }
        col.addView(errTv)
        val unlockBtn = Ui.actionButton(this, "Mở khóa", AppColors.EMERALD, heightDp = 42, textSizeSp = 13f) {
            val pin = pinEt.text.toString().trim()
            if (verifyAppLockPin(pin)) {
                appLocked = false
                appLockError = ""
                pinEt.setText("")
                errTv.text = ""
                updateLockOverlay()
            } else {
                appLockError = "Mã PIN không đúng. Vui lòng thử lại."
                errTv.text = appLockError
                pinEt.setText("")
            }
        }
        (unlockBtn.layoutParams as? LinearLayout.LayoutParams)?.topMargin = Ui.dp(this@MainActivity, 10)
        col.addView(unlockBtn)
        if (Build.VERSION.SDK_INT >= 28) {
            val bioBtn = Ui.actionButton(this, "👆 Mở khóa bằng Vân tay / Khuôn mặt", AppColors.BLUE, heightDp = 40, textSizeSp = 12.5f) {
                triggerAndroidBiometricUnlock()
            }
            (bioBtn.layoutParams as? LinearLayout.LayoutParams)?.topMargin = Ui.dp(this@MainActivity, 10)
            col.addView(bioBtn)
        }
        overlay.addView(col)
        return overlay
    }

    fun triggerAndroidBiometricUnlock() {
        if (Build.VERSION.SDK_INT < 28) return
        try {
            val prompt = android.hardware.biometrics.BiometricPrompt.Builder(this)
                .setTitle("Mở khóa Proxyan")
                .setSubtitle("Xác thực sinh trắc học để mở ứng dụng")
                .setNegativeButton("Nhập PIN", mainExecutor) { _, _ -> }
                .build()
            prompt.authenticate(
                android.os.CancellationSignal(),
                mainExecutor,
                object : android.hardware.biometrics.BiometricPrompt.AuthenticationCallback() {
                    override fun onAuthenticationSucceeded(result: android.hardware.biometrics.BiometricPrompt.AuthenticationResult?) {
                        runOnUiThread {
                            appLocked = false
                            appLockError = ""
                            updateLockOverlay()
                        }
                    }
                }
            )
        } catch (_: Throwable) {
            toast("Thiết bị chưa cấu hình sinh trắc học — hãy nhập PIN.")
        }
    }

    fun updateMiniPlayerUi() {
        if (!::miniPlayerBar.isInitialized) return
        val cur = MusicController.currentTrack
        if (tabIndex != 3 && cur != null) {
            miniPlayerBar.visibility = View.VISIBLE
            miniTitleTv.text = "🎵 ${cur.title}"
            miniPlayBtn.text = if (MusicController.isPlaying) "⏸" else "▶"
        } else {
            miniPlayerBar.visibility = View.GONE
        }
    }

    fun copyEncryptedBackupClipboard(password: String) {
        try {
            val plain = SharedStore.exportBackupJson(config, profiles, subGroups)
            val enc = SharedStore.encryptBackupJson(plain, password)
            copyToClipboard("Proxyan Encrypted Backup", enc, "🔐 Đã copy Backup mã hóa AES-256 vào Clipboard")
        } catch (t: Throwable) {
            VpnManager.lastError = t.localizedMessage ?: "Lỗi mã hóa Backup"
            rebuildCurrentTab()
        }
    }

    fun restoreEncryptedBackupClipboard(password: String) {
        try {
            val cm = getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
            val raw = cm.primaryClip?.getItemAt(0)?.coerceToText(this)?.toString()?.trim() ?: ""
            if (raw.isEmpty()) {
                toast("Clipboard trống")
                return
            }
            val plain = SharedStore.decryptBackupJson(raw, password)
            restoreBackupJson(plain, "Clipboard (AES-256)")
        } catch (_: Throwable) {
            VpnManager.lastError = "Sai mật khẩu hoặc dữ liệu mã hóa không hợp lệ."
            rebuildCurrentTab()
        }
    }

    private fun updateLockOverlay() {
        lockOverlayView?.visibility = if (appLocked) View.VISIBLE else View.GONE
    }

    fun hashCodePin(pin: String): String {
        return try {
            val md = java.security.MessageDigest.getInstance("SHA-256")
            val bytes = md.digest("proxyan_v56_app_lock|$pin".toByteArray(Charsets.UTF_8))
            bytes.joinToString("") { "%02x".format(it) }
        } catch (_: Throwable) {
            ""
        }
    }

    fun setAppLockPin(pin: String): Boolean {
        val trimmed = pin.trim()
        if (trimmed.length != 4 || !trimmed.all { it.isDigit() }) {
            appLockError = "Mã PIN phải gồm đúng 4 chữ số."
            return false
        }
        SharedStore.appLockPinHash = hashCodePin(trimmed)
        SharedStore.appLockEnabled = true
        SharedStore.appLockBiometricEnabled = false
        appLocked = false
        appLockError = ""
        appLockMessage = "✓ Đã bật khóa ứng dụng bằng PIN 4 số."
        updateLockOverlay()
        return true
    }

    fun disableAppLock() {
        SharedStore.appLockEnabled = false
        SharedStore.appLockBiometricEnabled = false
        SharedStore.appLockPinHash = ""
        appLocked = false
        appLockError = ""
        appLockMessage = "Đã tắt khóa ứng dụng."
        updateLockOverlay()
    }

    fun verifyAppLockPin(pin: String): Boolean {
        val stored = SharedStore.appLockPinHash
        if (stored.isEmpty()) {
            appLocked = false
            return true
        }
        return hashCodePin(pin) == stored
    }

    fun lockAppNow() {
        if (SharedStore.appLockEnabled && SharedStore.appLockPinHash.isNotEmpty()) {
            appLocked = true
            appLockError = ""
            updateLockOverlay()
        }
    }

    fun rebuildCurrentTab() {
        liveUpdaters.clear()
        // Preserve persistent WebView across tab switches so background YouTube music keeps playing seamlessly
        persistentMusicWebView?.let { wv ->
            (wv.parent as? ViewGroup)?.removeView(wv)
            if (tabIndex != 3 && ::hiddenMusicHost.isInitialized) {
                hiddenMusicHost.removeAllViews()
                hiddenMusicHost.addView(wv, FrameLayout.LayoutParams(1, 1))
            }
        }
        contentContainer.removeAllViews()
        logsText = SharedStore.readLogs()
        val view = when (tabIndex) {
            0 -> buildHomeTab()
            1 -> buildRoutingTab()
            2 -> buildSettingsTab()
            else -> buildMusicTab()
        }
        contentContainer.addView(view, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
        updateBottomTabs()
        updateMiniPlayerUi()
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
        updateMiniPlayerUi()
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
            skipNextAutoLock = true
            qrScanLauncher.launch(options)
        } catch (t: Throwable) {
            toast("Không mở được Camera quét QR: ${t.localizedMessage}")
        }
    }

    fun launchGalleryQr() {
        skipNextAutoLock = true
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
            skipNextAutoLock = true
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
        next.wifiAutoOnSsids = from.wifiAutoOnSsids
        next.carrierAutoProfile = from.carrierAutoProfile
        next.autoDpiBypass = from.autoDpiBypass
        next.scheduleEnabled = from.scheduleEnabled
        next.scheduleStartMinute = from.scheduleStartMinute
        next.scheduleEndMinute = from.scheduleEndMinute
        next.dnsPrivacyMode = from.dnsPrivacyMode
        next.enableFakeDns = from.enableFakeDns
        next.adBlockLevel = from.adBlockLevel
        next.allowDomains = from.allowDomains
        next.hideLogSecrets = from.hideLogSecrets
        next.gamingMode = from.gamingMode
        next.smartSleep = from.smartSleep
        next.perAppMode = from.perAppMode
        next.perAppPackages = from.perAppPackages
        next.chainEnabled = from.chainEnabled
        next.chainEntryProfileId = from.chainEntryProfileId
        next.serviceRoutingEnabled = from.serviceRoutingEnabled
        next.serviceAiProfileId = from.serviceAiProfileId
        next.serviceMediaProfileId = from.serviceMediaProfileId
        next.serviceSocialProfileId = from.serviceSocialProfileId
        next.enableTrafficInspector = from.enableTrafficInspector
        next.compactServerList = from.compactServerList
        next.smartLatencySwitch = from.smartLatencySwitch
        next.dailyDataLimitMB = from.dailyDataLimitMB
        next.autoStopOnDataLimit = from.autoStopOnDataLimit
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
        skipNextAutoLock = true
        try { backupCreateLauncher.launch(name) } catch (t: Throwable) {
            toast("Không mở được trình chọn tệp: ${t.localizedMessage}")
        }
    }

    fun importBackupFile() {
        skipNextAutoLock = true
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

    fun runIpQualityCheck() {
        if (isCheckingIpQuality) return
        isCheckingIpQuality = true
        ipQualityReport = null
        refreshLiveLabels()
        NetworkChecker.checkIpQualityAndUnlock { report ->
            isCheckingIpQuality = false
            ipQualityReport = report
            VpnManager.infoBanner = "🌐 Điểm sạch IP: ${report.score}/100 • ${report.ipTypeLabel}"
            refreshLiveLabels()
        }
    }

    fun runFullDiagnostics() {
        if (isRunningDiagnostics) return
        isRunningDiagnostics = true
        refreshLiveLabels()
        NetworkChecker.runFullDiagnostics(
            context = this,
            isVpnConnected = VpnManager.status == VpnStatus.CONNECTED,
            routingMode = config.routingMode
        ) { summary ->
            isRunningDiagnostics = false
            fullDiagnostics = summary
            detectedCarrierRaw = summary.carrierText
            detectedCarrier = summary.carrierProfile
            VpnManager.infoBanner = "🩺 Đã chẩn đoán xong • ${summary.carrierProfile?.carrierName ?: summary.carrierText}"
            refreshLiveLabels()
        }
    }

    fun probeMtu() {
        if (isProbingMtu) return
        isProbingMtu = true
        refreshLiveLabels()
        ioExec.execute {
            val res = NetworkDiagnostics.probePathMtu()
            runOnUiThread {
                isProbingMtu = false
                if (res != null) {
                    mtuProbeResult = res
                    VpnManager.infoBanner = "📡 MTU đường truyền ~${res.detectedMtu} → khuyến nghị TUN ${res.recommendedTunMtu}"
                } else {
                    VpnManager.lastError = "Không dò được MTU trên mạng hiện tại."
                }
                refreshLiveLabels()
            }
        }
    }

    fun detectCurrentCarrier() {
        NetworkChecker.fetchPublicIp { result ->
            result.onSuccess { info ->
                val op = NetworkChecker.detectCarrierOperator(this, info.isp)
                val prof = CarrierProfileDetector.detect(op)
                detectedCarrierRaw = op.ifEmpty { info.isp }
                detectedCarrier = prof
                if (prof != null) {
                    VpnManager.infoBanner = "📡 Nhận diện: ${prof.carrierName} • Gợi ý SNI: ${prof.recommendedSni}"
                } else if (info.isp.isNotEmpty()) {
                    VpnManager.infoBanner = "📡 Nhà mạng: ${info.isp}"
                }
                refreshLiveLabels()
            }.onFailure {
                VpnManager.lastError = "Không nhận diện được nhà mạng (thử lại khi đã có mạng)."
                refreshLiveLabels()
            }
        }
    }

    fun applyCarrierSuggestion() {
        val prof = detectedCarrier
        if (prof == null) {
            detectCurrentCarrier()
            return
        }
        config.enableSpoofSni = true
        config.spoofSni = prof.recommendedSni
        config.spoofMode = SpoofSniMode.TLS_RECORD_SPLIT
        config.enableTlsFragment = true
        config.fragmentPackets = "tlshello"
        config.fragmentLength = "50-100"
        config.fragmentInterval = "10-20"
        SharedStore.saveConfig(config)
        if (VpnManager.isActiveOrBusy()) doStartVpn(true)
        VpnManager.infoBanner = "📡 Đã áp gợi ý ${prof.carrierName}: SNI ${prof.recommendedSni} + Anti-DPI"
        rebuildCurrentTab()
    }

    fun downloadBlocklist(url: String) {
        if (isDownloadingBlocklist) return
        isDownloadingBlocklist = true
        blocklistImportStatus = "Đang tải danh sách chặn..."
        refreshLiveLabels()
        NetworkChecker.fetchBlocklistFromURL(url) { result ->
            isDownloadingBlocklist = false
            result.onSuccess { (rules, raw) ->
                SharedStore.saveCustomBlocklist(raw)
                blocklistImportStatus = "✓ Đã nạp ${rules.size} tên miền chặn"
                VpnManager.infoBanner = blocklistImportStatus
                if (VpnManager.isActiveOrBusy()) doStartVpn(true)
            }.onFailure { err ->
                blocklistImportStatus = "✕ Lỗi tải: ${err.localizedMessage ?: "Không rõ"}"
                VpnManager.lastError = blocklistImportStatus
            }
            refreshLiveLabels()
        }
    }

    // MARK: - v5.7 Cloudflare WARP 1-Tap, Batch Sub Optimizer, Traffic Inspector & Per-App Picker

    fun generateWarpProfile() {
        if (isGeneratingWarp) return
        isGeneratingWarp = true
        VpnManager.lastError = null
        VpnManager.infoBanner = "☁️ Đang tạo khóa Curve25519 & đăng ký Cloudflare WARP..."
        refreshLiveLabels()
        NetworkChecker.generateCloudflareWarpProfile { result ->
            isGeneratingWarp = false
            result.onSuccess { prof ->
                profiles.removeAll { it.name == prof.name && it.config.protocolType == ProxyProtocol.WIREGUARD }
                profiles.add(0, prof)
                SharedStore.saveProfiles(profiles)
                VpnManager.infoBanner = "☁️ Đã tạo & lưu profile Cloudflare WARP (WireGuard) miễn phí!"
                rebuildCurrentTab()
            }.onFailure { err ->
                VpnManager.lastError = "Lỗi tạo WARP: ${err.localizedMessage ?: "Không rõ"}"
                refreshLiveLabels()
            }
        }
    }

    fun optimizeAllSubs(applyCleanIpToSlowWs: Boolean) {
        if (isOptimizingSub || profiles.isEmpty()) return
        isOptimizingSub = true
        VpnManager.infoBanner = "⚡ Đang tối ưu ${profiles.size} node (ping song song + lọc chết)..."
        refreshLiveLabels()
        val snapshot = profiles.map { it.copy(config = it.config.copyConfig()) }
        val cfgSnap = config.copyConfig()
        ioExec.execute {
            val delays = mutableMapOf<String, Int>()
            val xrayItems = snapshot.filter { it.config.protocolType.usesXrayCore && it.config.rawUri.isNotEmpty() }
            if (xrayItems.isNotEmpty()) {
                val res = XrayBridge.pingBatch(xrayItems.map { it.id to it.config }, cfgSnap, timeoutSec = 4)
                for (item in xrayItems) {
                    delays[item.id] = res[item.id] ?: -1
                }
            }
            for (item in snapshot) {
                if (item.config.protocolType.usesXrayCore && item.config.rawUri.isNotEmpty()) continue
                val ms = NetworkChecker.probeHttp204ViaProxySync(item.config, timeoutMs = 3000, protect = true)
                delays[item.id] = ms ?: -1
            }

            var bestCleanIp: String? = null
            if (applyCleanIpToSlowWs) {
                val latch = java.util.concurrent.CountDownLatch(1)
                NetworkChecker.scanCloudflareCleanIps { list ->
                    bestCleanIp = list.firstOrNull()?.target
                    latch.countDown()
                }
                try { latch.await(8, java.util.concurrent.TimeUnit.SECONDS) } catch (_: Throwable) {}
            }

            val kept = mutableListOf<SavedProxyProfile>()
            var removedDead = 0
            var cleanIpUpdated = 0
            for (p in snapshot) {
                val ms = delays[p.id] ?: -1
                if (ms <= 0 && !p.isPinned && p.subscriptionId != null) {
                    removedDead++
                    continue
                }
                if (applyCleanIpToSlowWs && bestCleanIp != null && ms > 300 && p.config.protocolType.usesXrayCore) {
                    val fields = XrayNodeInspector.parse(p.config.rawUri, p.config.protocolType)
                    if (fields != null && (fields.network == "ws" || fields.network == "httpupgrade" || fields.network == "xhttp") && fields.security == "tls") {
                        val oldHost = fields.host
                        if (!NetworkDiagnostics.isRawIPAddress(oldHost) && oldHost.isNotEmpty()) {
                            if (fields.sni.isEmpty()) fields.sni = oldHost
                            if (fields.wsHost.isEmpty()) fields.wsHost = oldHost
                        }
                        fields.host = bestCleanIp!!
                        val rebuilt = XrayNodeInspector.buildUri(fields, p.name)
                        if (rebuilt != null) {
                            p.config.rawUri = rebuilt
                            p.config.host = bestCleanIp!!
                            cleanIpUpdated++
                        }
                    }
                }
                kept.add(p)
            }
            val finalList = if (kept.isEmpty()) snapshot else kept
            val summary = "⚡ Tối ưu xong: xóa $removedDead node chết" +
                if (cleanIpUpdated > 0) ", gắn Clean IP ${bestCleanIp.orEmpty()} cho $cleanIpUpdated node WS chậm" else ""

            runOnUiThread {
                isOptimizingSub = false
                profiles.clear()
                profiles.addAll(finalList)
                profilePings.clear()
                profilePings.putAll(delays)
                SharedStore.saveProfiles(profiles)
                recountSubGroupNodes()
                VpnManager.infoBanner = summary
                rebuildCurrentTab()
            }
        }
    }

    fun refreshTrafficRecords() {
        trafficRecords = SharedStore.readTrafficRecords(80)
        refreshLiveLabels()
    }

    fun clearTrafficRecords() {
        SharedStore.clearTrafficRecords()
        trafficRecords = emptyList()
        refreshLiveLabels()
    }

    fun addInspectorDomainRule(host: String, target: String) {
        val clean = host.trim()
        if (clean.isEmpty()) return
        fun appendUnique(existing: String): String {
            val parts = existing.split(",", ";", "\n").map { it.trim() }.filter { it.isNotEmpty() }.toMutableList()
            if (parts.none { it.equals(clean, ignoreCase = true) }) parts.add(clean)
            return parts.joinToString(", ")
        }
        when (target) {
            "allow" -> {
                config.allowDomains = appendUnique(config.allowDomains)
                VpnManager.infoBanner = "✓ Đã thêm $clean vào Allowlist (luôn đi thẳng)"
            }
            "direct" -> {
                config.bypassDomains = appendUnique(config.bypassDomains)
                VpnManager.infoBanner = "✓ Đã thêm $clean vào Đi thẳng (Bypass)"
            }
            "block" -> {
                config.blockedDomains = appendUnique(config.blockedDomains)
                VpnManager.infoBanner = "✓ Đã thêm $clean vào Blocklist (Chặn)"
            }
        }
        SharedStore.saveConfig(config)
        saveConfigAndRefresh()
        rebuildCurrentTab()
    }

    fun showPerAppPickerDialog() {
        val pm = packageManager
        val intent = Intent(Intent.ACTION_MAIN, null).addCategory(Intent.CATEGORY_LAUNCHER)
        val resolved = try {
            if (Build.VERSION.SDK_INT >= 33) {
                pm.queryIntentActivities(intent, PackageManager.ResolveInfoFlags.of(0))
            } else {
                @Suppress("DEPRECATION")
                pm.queryIntentActivities(intent, 0)
            }
        } catch (_: Throwable) {
            emptyList()
        }
        val appItems = resolved
            .mapNotNull { ri ->
                val pkg = ri.activityInfo?.packageName ?: return@mapNotNull null
                if (pkg == packageName) return@mapNotNull null
                val label = try { ri.loadLabel(pm).toString() } catch (_: Throwable) { pkg }
                label to pkg
            }
            .distinctBy { it.second }
            .sortedBy { it.first.lowercase(Locale.US) }

        val selected = config.perAppPackages
            .split(",", ";", "\n")
            .map { it.trim() }
            .filter { it.isNotEmpty() && it != packageName }
            .toMutableSet()

        val rootBox = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(Ui.dp(this@MainActivity, 14), Ui.dp(this@MainActivity, 10), Ui.dp(this@MainActivity, 14), Ui.dp(this@MainActivity, 6))
        }
        val listBox = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        var filterQuery = ""

        fun renderApps() {
            listBox.removeAllViews()
            val q = filterQuery.trim().lowercase(Locale.US)
            val filtered = appItems.filter { (lbl, pkg) ->
                q.isEmpty() || lbl.lowercase(Locale.US).contains(q) || pkg.lowercase(Locale.US).contains(q)
            }.sortedByDescending { selected.contains(it.second) }
            for ((lbl, pkg) in filtered) {
                val cb = android.widget.CheckBox(this).apply {
                    text = "$lbl\n$pkg"
                    setTextColor(AppColors.TEXT_MAIN)
                    textSize = 12f
                    isChecked = selected.contains(pkg)
                    setOnCheckedChangeListener { _, checked ->
                        if (checked) selected.add(pkg) else selected.remove(pkg)
                    }
                }
                listBox.addView(cb)
            }
        }

        val searchEt = Ui.editText(this, "", "Tìm tên app hoặc package...", InputType.TYPE_CLASS_TEXT) { v ->
            filterQuery = v
            renderApps()
        }
        rootBox.addView(searchEt)
        val scroll = android.widget.ScrollView(this).apply {
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, Ui.dp(this@MainActivity, 360)).apply {
                topMargin = Ui.dp(this@MainActivity, 8)
            }
            addView(listBox)
        }
        rootBox.addView(scroll)
        renderApps()

        AlertDialog.Builder(this)
            .setTitle("Chọn ứng dụng (${appItems.size} app)")
            .setView(rootBox)
            .setPositiveButton("Lưu (${selected.size})") { _, _ ->
                config.perAppPackages = selected.sorted().joinToString(", ")
                SharedStore.saveConfig(config)
                saveConfigAndRefresh()
                rebuildCurrentTab()
            }
            .setNeutralButton("Chọn app VN/Ngân hàng") { _, _ ->
                val installedPkgs = appItems.map { it.second }.toSet()
                for (p in SharedStore.defaultVnBankAndCommonPackages) {
                    if (installedPkgs.contains(p)) selected.add(p)
                }
                config.perAppPackages = selected.sorted().joinToString(", ")
                if (config.perAppMode == PerAppSplitMode.ALL) {
                    config.perAppMode = PerAppSplitMode.BYPASS_SELECTED
                }
                SharedStore.saveConfig(config)
                saveConfigAndRefresh()
                VpnManager.infoBanner = "✓ Đã chọn ${selected.size} app VN/Ngân hàng đi thẳng"
                rebuildCurrentTab()
            }
            .setNegativeButton("Hủy", null)
            .show()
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

import NetworkExtension
import SwiftUI
import UIKit
import UniformTypeIdentifiers
#if canImport(WidgetKit)
import WidgetKit
#endif

private func reloadProxyanWidgets() {
    #if canImport(WidgetKit)
    if #available(iOS 14.0, *) {
        WidgetCenter.shared.reloadAllTimelines()
    }
    #endif
}

// MARK: - Theme & Helpers

enum AppTheme {
    static var bgDark: Color {
        SharedStore.appThemeMode == .amoled ? Color.black : Color(red: 0.04, green: 0.05, blue: 0.08)
    }
    static var cardDark: Color {
        SharedStore.appThemeMode == .amoled ? Color(red: 0.05, green: 0.06, blue: 0.08) : Color(red: 0.08, green: 0.10, blue: 0.14)
    }
    static let pillDark = Color(red: 0.13, green: 0.16, blue: 0.22)
    static let borderDark = Color(red: 0.16, green: 0.20, blue: 0.27)
    static let primaryBlue = Color(red: 0.18, green: 0.50, blue: 0.95)
    static let emerald = Color(red: 0.06, green: 0.74, blue: 0.51)
    static let cyanAccent = Color(red: 0.22, green: 0.75, blue: 0.98)
    static let purpleAccent = Color(red: 0.58, green: 0.35, blue: 0.96)
    static let amber = Color(red: 0.96, green: 0.62, blue: 0.04)
    static let textSub = Color(red: 0.60, green: 0.64, blue: 0.70)
    static let tealAccent = Color(red: 0.08, green: 0.65, blue: 0.65)
    static let indigoAccent = Color(red: 0.35, green: 0.42, blue: 0.96)

    static func badgeColor(for proto: ProxyProtocol) -> Color {
        switch proto {
        case .vless: return purpleAccent
        case .vmess: return primaryBlue
        case .trojan: return amber
        case .shadowsocks: return tealAccent
        case .hysteria2: return Color(red: 0.82, green: 0.25, blue: 0.85)
        case .wireguard: return Color(red: 0.88, green: 0.27, blue: 0.42)
        case .socks5: return emerald
        case .http: return cyanAccent
        }
    }
}

private func isActiveConfig(_ item: ProxyConfigModel, _ current: ProxyConfigModel) -> Bool {
    if item.protocolType != current.protocolType { return false }
    if item.protocolType.usesXrayCore && !item.rawUri.isEmpty && !current.rawUri.isEmpty {
        return item.rawUri == current.rawUri
    }
    return item.host == current.host && item.port == current.port
}

private func mergingUserRules(into target: ProxyConfigModel, from current: ProxyConfigModel) -> ProxyConfigModel {
    var next = target
    next.enableUdp = current.enableUdp
    next.bypassLan = current.bypassLan
    next.dnsServer = current.dnsServer
    next.mtu = current.mtu
    next.bypassDomains = current.bypassDomains
    next.onDemandKeepAlive = current.onDemandKeepAlive
    next.blockAds = current.blockAds
    next.routingMode = current.routingMode
    next.autoSpoofSni = current.autoSpoofSni
    next.enableSpoofSni = current.enableSpoofSni
    next.spoofSni = current.spoofSni
    next.spoofMode = current.spoofMode
    next.verifyPeerCertByName = current.verifyPeerCertByName
    next.enableTlsFragment = current.enableTlsFragment
    next.fragmentPackets = current.fragmentPackets
    next.fragmentLength = current.fragmentLength
    next.fragmentInterval = current.fragmentInterval
    next.fragmentMaxSplit = current.fragmentMaxSplit
    next.blockedDomains = current.blockedDomains
    next.autoRefreshSubsOnLaunch = current.autoRefreshSubsOnLaunch
    next.autoFailover = current.autoFailover
    next.enableLanShare = current.enableLanShare
    next.lanShareSocksPort = current.lanShareSocksPort
    next.lanShareHttpPort = current.lanShareHttpPort
    next.enableMux = current.enableMux
    next.muxConcurrency = current.muxConcurrency
    next.enableUdpNoise = current.enableUdpNoise
    next.udpNoiseLength = current.udpNoiseLength
    next.smartAutoVpnMode = current.smartAutoVpnMode
    next.trustedWifiSsids = current.trustedWifiSsids
    next.wifiAutoOnSsids = current.wifiAutoOnSsids
    next.carrierAutoProfile = current.carrierAutoProfile
    next.autoDpiBypass = current.autoDpiBypass
    next.scheduleEnabled = current.scheduleEnabled
    next.scheduleStartMinute = current.scheduleStartMinute
    next.scheduleEndMinute = current.scheduleEndMinute
    next.dnsPrivacyMode = current.dnsPrivacyMode
    next.enableFakeDns = current.enableFakeDns
    next.adBlockLevel = current.adBlockLevel
    next.allowDomains = current.allowDomains
    next.hideLogSecrets = current.hideLogSecrets
    next.gamingMode = current.gamingMode
    next.smartSleep = current.smartSleep
    next.perAppMode = current.perAppMode
    next.perAppPackages = current.perAppPackages
    next.chainEnabled = current.chainEnabled
    next.chainEntryProfileId = current.chainEntryProfileId
    next.serviceRoutingEnabled = current.serviceRoutingEnabled
    next.serviceAiProfileId = current.serviceAiProfileId
    next.serviceMediaProfileId = current.serviceMediaProfileId
    next.serviceSocialProfileId = current.serviceSocialProfileId
    next.enableTrafficInspector = current.enableTrafficInspector
    next.compactServerList = current.compactServerList
    next.smartLatencySwitch = current.smartLatencySwitch
    next.dailyDataLimitMB = current.dailyDataLimitMB
    next.autoStopOnDataLimit = current.autoStopOnDataLimit
    return next
}

private enum ContentAlert: Identifiable {
    case resetTraffic
    case deleteProfile(SavedProxyProfile)
    case cleanDeadNodes(Int)

    var id: String {
        switch self {
        case .resetTraffic:
            return "reset_traffic"
        case .deleteProfile(let p):
            return "del_profile_\(p.id.uuidString)"
        case .cleanDeadNodes(let n):
            return "clean_dead_\(n)"
        }
    }
}

private enum ServerGroupFilter: Equatable {
    case all
    case manual
    case sub(UUID)
}

// MARK: - JSON Backup File Picker (iOS 14+ / 15+)

private struct BackupDocumentPicker: UIViewControllerRepresentable {
    var onPickData: (Data) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onPickData: onPickData)
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.json, .plainText, .data], asCopy: true)
        picker.allowsMultipleSelection = false
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPickData: (Data) -> Void
        init(onPickData: @escaping (Data) -> Void) { self.onPickData = onPickData }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            guard let url = urls.first, let data = try? Data(contentsOf: url) else { return }
            onPickData(data)
        }
    }
}

// MARK: - Root ContentView (only low-frequency VPNManager state observed here)

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var vpn = VPNManager()
    @StateObject private var updater = UpdateChecker()
    @StateObject private var appLock = AppLockManager()
    @StateObject private var music = ProxyanMusicController()
    @State private var config: ProxyConfigModel = SharedStore.loadConfig()
    @State private var profiles: [SavedProxyProfile] = SharedStore.loadProfiles()
    @State private var subGroups: [SubscriptionGroup] = SharedStore.loadSubscriptionGroups()
    @State private var selectedTab: Int = 0

    // Editor / Modal states
    @State private var showEditorSheet = false
    @State private var editingProfileId: UUID? = nil
    @State private var editName: String = ""
    @State private var editProto: ProxyProtocol = .socks5
    @State private var editRawUri: String = ""
    @State private var editHost: String = "192.168.43.1"
    @State private var editPortText: String = "1080"
    @State private var editUser: String = ""
    @State private var editPass: String = ""
    @State private var editNodeSpoofSni: String = ""
    @State private var editorError: String? = nil

    @State private var showQRScanner = false
    @State private var qrShareProfile: SavedProxyProfile? = nil
    @State private var showBackupPicker = false

    @State private var showSubSheet = false
    @State private var subNameInput: String = ""
    @State private var subUrlInput: String = ""
    @State private var subError: String? = nil
    @State private var isImportingSub = false
    @State private var refreshingSubId: UUID? = nil
    @State private var didCheckStaleSubsOnLaunch = false

    @State private var activeAlert: ContentAlert? = nil
    @State private var xrayVersionText: String = "Xray-core v26"

    private var deadUnpinnedIds: Set<UUID> {
        var ids = Set<UUID>()
        for item in profiles {
            if !item.isPinned,
               item.config.protocolType.usesXrayCore,
               vpn.profilePings[item.id] == -1 {
                ids.insert(item.id)
            }
        }
        return ids
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            HomeTabView(
                vpn: vpn,
                updater: updater,
                config: $config,
                profiles: $profiles,
                subGroups: subGroups,
                isRefreshingSub: isImportingSub,
                deadNodeCount: deadUnpinnedIds.count,
                onAdd: { openEditor(for: nil) },
                onSelect: { item in selectProfile(item) },
                onTogglePin: { item in togglePinProfile(item.id) },
                onEdit: { item in openEditor(for: item) },
                onDelete: { item in activeAlert = .deleteProfile(item) },
                onCleanDeadNodes: {
                    let count = deadUnpinnedIds.count
                    if count > 0 {
                        activeAlert = .cleanDeadNodes(count)
                    }
                },
                onCopyLink: { item in
                    UIPasteboard.general.string = item.config.toShareLink(name: item.name)
                    vpn.infoBanner = "✓ Đã copy link cấu hình \(item.name)"
                },
                onShowProfileQR: { item in qrShareProfile = item },
                onPingProfile: { item in vpn.pingProfile(item) },
                onPingAll: { subset in vpn.pingAll(profiles: subset) },
                onAutoSelectBest: { subset in autoSelectFastest(from: subset) },
                onToggleRoutingMode: toggleRoutingModeQuick,
                onAutoDetectAndroid: autoDetectAndroidHotspot,
                onPaste: pasteFromClipboard,
                onShowQR: { showQRScanner = true },
                onShowSub: {
                    subError = nil
                    showSubSheet = true
                },
                onQuickRefreshSub: { groupId in
                    if let grp = subGroups.first(where: { $0.id == groupId }) {
                        refreshSubscriptionGroup(grp)
                    } else {
                        refreshAllSubscriptions(onlyStale: false)
                    }
                }
            )
            .tabItem {
                Image(systemName: "bolt.shield.fill")
                Text("Trang chủ")
            }
            .tag(0)

            RoutingTabView(
                config: $config,
                vpn: vpn,
                profiles: profiles,
                onApplyNow: {
                    vpn.switchAndReconnect(config: config)
                    vpn.infoBanner = "↻ Đang kết nối lại để áp dụng cấu hình mới..."
                },
                onApplyNodeBugHost: { bugHost in
                    applyBugHostToActiveNode(bugHost)
                },
                onApplyCleanIp: { cleanIp in
                    applyCleanIpToActiveNode(cleanIp)
                },
                onAddProfile: { prof in
                    profiles.removeAll { $0.name == prof.name && $0.config.protocolType == .wireguard }
                    profiles.insert(prof, at: 0)
                    SharedStore.saveProfiles(profiles)
                },
                onReplaceProfiles: { updatedList in
                    profiles = updatedList
                    SharedStore.saveProfiles(profiles)
                }
            )
            .tabItem {
                Image(systemName: "arrow.triangle.branch")
                Text("Quy tắc")
            }
            .tag(1)

            SettingsTabView(
                vpn: vpn,
                updater: updater,
                appLock: appLock,
                config: $config,
                subGroups: subGroups,
                xrayVersionText: xrayVersionText,
                onExportBackupFile: exportBackupToFile,
                onImportBackupFile: { showBackupPicker = true },
                onCopyBackupClipboard: copyBackupToClipboard,
                onPasteBackupClipboard: restoreBackupFromClipboard,
                onResetLifetime: { activeAlert = .resetTraffic },
                onResetConnections: { vpn.resetConnections() }
            )
            .tabItem {
                Image(systemName: "gearshape.fill")
                Text("Cài đặt")
            }
            .tag(2)

            MusicTabView(music: music)
            .tabItem {
                Image(systemName: "music.note")
                Text("Nhạc")
            }
            .tag(3)
        }
        .accentColor(AppTheme.cyanAccent)
        .overlay(alignment: .bottom) {
            if selectedTab != 3 && music.currentTrack != nil {
                FloatingMiniPlayerBar(music: music, onTapOpenMusic: { selectedTab = 3 })
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .overlay {
            if appLock.isLocked {
                AppLockOverlayView(lock: appLock)
                    .transition(.opacity)
            }
        }
        .onChange(of: scenePhase) { phase in
            vpn.setForeground(phase == .active)
            if phase != .active {
                appLock.lockIfNeeded()
            } else {
                vpn.startScheduleTimerIfNeeded()
            }
        }
        .onOpenURL { url in
            handleIncomingURL(url)
        }
        .onAppear {
            vpn.onExternalConfigUpdated = { updatedCfg in
                config = updatedCfg
            }
            SharedStore.syncWidgetState(config: config)
            reloadProxyanWidgets()
            vpn.startScheduleTimerIfNeeded()
            updater.checkForUpdates(silent: true)
            DispatchQueue.global(qos: .utility).async {
                let ver = XrayBridge.xrayVersion()
                DispatchQueue.main.async {
                    xrayVersionText = ver
                }
            }
            if !didCheckStaleSubsOnLaunch {
                didCheckStaleSubsOnLaunch = true
                if config.autoRefreshSubsOnLaunch && !subGroups.isEmpty {
                    let now = Date().timeIntervalSince1970
                    let hasStale = subGroups.contains { (now - $0.updatedAtEpoch) > 12 * 3600 }
                    if hasStale {
                        refreshAllSubscriptions(onlyStale: true)
                    }
                }
            }
        }
        .sheet(isPresented: $showEditorSheet) {
            ServerEditorModal(
                editingProfileId: editingProfileId,
                editName: $editName,
                editProto: $editProto,
                editRawUri: $editRawUri,
                editHost: $editHost,
                editPortText: $editPortText,
                editUser: $editUser,
                editPass: $editPass,
                editNodeSpoofSni: $editNodeSpoofSni,
                editorError: $editorError,
                onCancel: { showEditorSheet = false },
                onSave: commitEditorSave
            )
        }
        .sheet(isPresented: $showQRScanner) {
            ZStack(alignment: .topTrailing) {
                QRScannerView { code in
                    handleScannedOrPastedText(code, source: "QR")
                }
                Button(action: { showQRScanner = false }) {
                    Text("Đóng")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Color.black.opacity(0.75))
                        .cornerRadius(10)
                        .padding()
                }
            }
        }
        .sheet(item: $qrShareProfile) { item in
            QRShareSheetView(profile: item) {
                qrShareProfile = nil
            }
        }
        .sheet(isPresented: $showBackupPicker) {
            BackupDocumentPicker { data in
                restoreBackup(from: data, sourceLabel: "Tệp")
            }
        }
        .sheet(isPresented: $showSubSheet) {
            SubscriptionModal(
                subGroups: subGroups,
                subNameInput: $subNameInput,
                subUrlInput: $subUrlInput,
                subError: $subError,
                isImportingSub: isImportingSub,
                refreshingSubId: refreshingSubId,
                onClose: { showSubSheet = false },
                onAddNew: addNewSubscription,
                onRefreshOne: { grp in refreshSubscriptionGroup(grp) },
                onRefreshAll: { refreshAllSubscriptions(onlyStale: false) },
                onDeleteGroup: { grp in deleteSubscriptionGroup(grp) }
            )
        }
        .alert(item: $activeAlert) { alertItem in
            switch alertItem {
            case .resetTraffic:
                return Alert(
                    title: Text("Đặt lại tổng dung lượng?"),
                    message: Text("Bộ đếm tổng MB/GB tích lũy sẽ trở về 0."),
                    primaryButton: .destructive(Text("Đặt lại")) {
                        vpn.resetLifetime()
                    },
                    secondaryButton: .cancel(Text("Hủy"))
                )
            case .deleteProfile(let item):
                return Alert(
                    title: Text("Xóa máy chủ?"),
                    message: Text("Bạn có chắc muốn xóa \"\(item.name)\" khỏi danh sách?"),
                    primaryButton: .destructive(Text("Xóa")) {
                        deleteProfile(item.id)
                    },
                    secondaryButton: .cancel(Text("Hủy"))
                )
            case .cleanDeadNodes(let count):
                return Alert(
                    title: Text("Dọn sạch \(count) máy chủ lỗi?"),
                    message: Text("Các máy chủ vừa đo Ping báo Lỗi sẽ bị xóa. Máy chủ đã ghim ⭐ và Proxyan Android được giữ nguyên an toàn."),
                    primaryButton: .destructive(Text("Xóa \(count) node lỗi")) {
                        performCleanDeadNodes()
                    },
                    secondaryButton: .cancel(Text("Hủy"))
                )
            }
        }
    }

    // MARK: - iOS Shortcuts & URL Scheme (`proxyan://...`)

    private func handleIncomingURL(_ url: URL) {
        if url.isFileURL {
            if let data = try? Data(contentsOf: url) {
                restoreBackup(from: data, sourceLabel: "Tệp mở trực tiếp")
            }
            return
        }
        guard url.scheme?.lowercased() == "proxyan" else { return }
        let action = (url.host ?? url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))).lowercased()
        let comp = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let queryMap: [String: String] = Dictionary(
            uniqueKeysWithValues: (comp?.queryItems ?? []).compactMap { item in
                guard let v = item.value else { return nil }
                return (item.name.lowercased(), v)
            }
        )

        selectedTab = 0
        switch action {
        case "connect", "start":
            if queryMap["best"] == "1" || queryMap["best"] == "true" {
                autoSelectFastest(from: profiles)
            } else {
                vpn.connect(config: config)
                vpn.infoBanner = "⚡ Phím tắt: Đang kết nối VPN..."
            }
        case "fast", "best":
            autoSelectFastest(from: profiles)
        case "disconnect", "stop":
            vpn.disconnect()
            vpn.infoBanner = "⚡ Phím tắt: Đã ngắt kết nối VPN"
        case "toggle":
            vpn.toggle(config: config)
        case "mode":
            if let t = queryMap["type"]?.lowercased() {
                config.routingMode = (t == "vn" || t == "bypass" || t == "bypass_vn") ? .bypassVN : .global
                SharedStore.saveConfig(config)
                if vpn.status == .connected || vpn.status == .connecting {
                    vpn.switchAndReconnect(config: config)
                }
                vpn.infoBanner = "⚡ Đã chuyển chế độ: \(config.routingMode.shortLabel)"
            }
        case "import", "add":
            if let target = queryMap["url"], !target.isEmpty {
                handleScannedOrPastedText(target, source: "URL Scheme")
            }
        default:
            break
        }
    }

    // MARK: - Backup & Restore Actions

    private func exportBackupToFile() {
        guard let data = SharedStore.exportBackupData(
            config: config,
            profiles: profiles,
            subscriptionGroups: subGroups
        ) else {
            vpn.errorMessage = "Không thể tạo dữ liệu sao lưu."
            return
        }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmm"
        let fileName = "Proxyan-Backup-\(formatter.string(from: Date())).json"
        let tmpUrl = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        do {
            try data.write(to: tmpUrl, options: .atomic)
            QRCodeHelper.shareItems([tmpUrl])
        } catch {
            vpn.errorMessage = "Lỗi ghi tệp sao lưu: \(error.localizedDescription)"
        }
    }

    private func copyBackupToClipboard() {
        guard let data = SharedStore.exportBackupData(
            config: config,
            profiles: profiles,
            subscriptionGroups: subGroups
        ), let jsonStr = String(data: data, encoding: .utf8) else {
            vpn.errorMessage = "Không thể tạo JSON sao lưu."
            return
        }
        UIPasteboard.general.string = jsonStr
        vpn.infoBanner = "✓ Đã copy bản sao lưu (\(profiles.count) máy chủ, \(subGroups.count) Sub) vào Clipboard"
    }

    private func restoreBackupFromClipboard() {
        guard let raw = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines),
              let data = raw.data(using: .utf8), !data.isEmpty else {
            vpn.errorMessage = "Clipboard trống hoặc không có JSON sao lưu."
            return
        }
        restoreBackup(from: data, sourceLabel: "Clipboard")
    }

    private func restoreBackup(from data: Data, sourceLabel: String) {
        do {
            let payload = try SharedStore.importBackupData(data)
            config = payload.config
            if !payload.profiles.isEmpty {
                profiles = payload.profiles
            }
            subGroups = payload.subscriptionGroups
            vpn.profilePings = [:]
            vpn.errorMessage = nil
            vpn.infoBanner = "✓ Đã khôi phục \(profiles.count) máy chủ & \(subGroups.count) gói Sub từ \(sourceLabel)"
            if vpn.status == .connected {
                vpn.switchAndReconnect(config: config)
            }
        } catch {
            vpn.errorMessage = "File sao lưu không hợp lệ: \(error.localizedDescription)"
        }
    }

    // MARK: - Server & Routing Actions

    private func togglePinProfile(_ id: UUID) {
        guard let idx = profiles.firstIndex(where: { $0.id == id }) else { return }
        profiles[idx].isPinned.toggle()
        let pinnedNow = profiles[idx].isPinned
        let name = profiles[idx].name
        SharedStore.saveProfiles(profiles)
        vpn.infoBanner = pinnedNow ? "⭐ Đã ghim \(name) lên đầu danh sách" : "Đã bỏ ghim \(name)"
    }

    private func applyBugHostToActiveNode(_ bugHost: String) {
        let cleanSni = XrayBridge.cleanDomainInput(bugHost)
        guard !cleanSni.isEmpty else { return }
        if let idx = profiles.firstIndex(where: { isActiveConfig($0.config, config) }) {
            profiles[idx].config.nodeSpoofSni = cleanSni
            SharedStore.saveProfiles(profiles)
            config.nodeSpoofSni = cleanSni
            SharedStore.saveConfig(config)
            SharedStore.syncWidgetState(config: config)
            reloadProxyanWidgets()
            if vpn.status == .connected || vpn.status == .connecting {
                vpn.switchAndReconnect(config: config)
            }
            vpn.infoBanner = "🛡 Đã gắn Spoof SNI riêng \"\(cleanSni)\" cho \(profiles[idx].name)"
        } else {
            config.enableSpoofSni = true
            config.spoofSni = cleanSni
            SharedStore.saveConfig(config)
            if vpn.status == .connected || vpn.status == .connecting {
                vpn.switchAndReconnect(config: config)
            }
            vpn.infoBanner = "🛡 Đã áp Spoof SNI \"\(cleanSni)\""
        }
    }

    private func applyCleanIpToActiveNode(_ cleanIp: String) {
        guard let idx = profiles.firstIndex(where: { isActiveConfig($0.config, config) }) else {
            vpn.errorMessage = "Hãy chọn 1 máy chủ Xray (WS/TLS/HTTPUpgrade/XHTTP) ở Trang chủ trước khi áp IP sạch."
            return
        }
        let targetProf = profiles[idx]
        guard targetProf.config.protocolType.usesXrayCore,
              var fields = XrayNodeInspector.parse(uri: targetProf.config.rawUri, fallbackProto: targetProf.config.protocolType) else {
            vpn.errorMessage = "Máy chủ đang chọn là \(targetProf.config.protocolType.badge) — chỉ áp dụng đổi IP sạch Cloudflare cho các node Xray."
            return
        }
        let oldHost = fields.host
        if !NetworkDiagnostics.isRawIPAddress(oldHost) && !oldHost.isEmpty {
            if fields.sni.isEmpty && (fields.security == "tls" || fields.security == "reality") {
                fields.sni = oldHost
            }
            if fields.wsHost.isEmpty && fields.network != "tcp" {
                fields.wsHost = oldHost
            }
        }
        fields.host = cleanIp
        guard let rebuilt = XrayNodeInspector.buildUri(from: fields, customRemark: targetProf.name) else {
            vpn.errorMessage = "Không thể cập nhật link Xray cho máy chủ \(targetProf.name)."
            return
        }
        profiles[idx].config.rawUri = rebuilt
        profiles[idx].config.host = cleanIp
        SharedStore.saveProfiles(profiles)
        config = mergingUserRules(into: profiles[idx].config, from: config)
        SharedStore.saveConfig(config)
        SharedStore.syncWidgetState(config: config)
        reloadProxyanWidgets()
        vpn.profilePings.removeValue(forKey: targetProf.id)
        if vpn.status == .connected || vpn.status == .connecting {
            vpn.switchAndReconnect(config: config)
        }
        vpn.infoBanner = "⚡ Đã đổi IP máy chủ \(targetProf.name) → \(cleanIp) (giữ nguyên SNI/Host gốc)"
    }

    private func performCleanDeadNodes() {
        let toRemove = deadUnpinnedIds
        guard !toRemove.isEmpty else { return }
        var remaining = profiles.filter { !toRemove.contains($0.id) }
        if remaining.isEmpty, let first = profiles.first {
            remaining = [first]
        }
        let removedCount = profiles.count - remaining.count
        profiles = remaining
        for id in toRemove {
            vpn.profilePings.removeValue(forKey: id)
        }
        SharedStore.saveProfiles(profiles)
        recountSubGroupNodes()
        vpn.infoBanner = "🧹 Đã dọn sạch \(removedCount) máy chủ không phản hồi"
    }

    private func toggleRoutingModeQuick() {
        config.routingMode = (config.routingMode == .global) ? .bypassVN : .global
        SharedStore.saveConfig(config)
        SharedStore.syncWidgetState(config: config)
        reloadProxyanWidgets()
        if vpn.status == .connected || vpn.status == .connecting {
            vpn.switchAndReconnect(config: config)
            vpn.infoBanner = "↻ Đang chuyển sang \(config.routingMode.shortLabel)..."
        } else {
            vpn.infoBanner = "✓ Chế độ định tuyến: \(config.routingMode.shortLabel)"
        }
    }

    private func autoSelectFastest(from candidateProfiles: [SavedProxyProfile]) {
        let pool = candidateProfiles.isEmpty ? profiles : candidateProfiles
        vpn.autoSelectBestNode(from: pool) { best, ms in
            let next = mergingUserRules(into: best.config, from: config)
            config = next
            SharedStore.saveConfig(config)
            vpn.telemetry.activePingMs = ms
            if vpn.status == .connected || vpn.status == .connecting {
                vpn.switchAndReconnect(config: config)
                vpn.infoBanner = "🚀 Đã chuyển sang máy chủ nhanh nhất: \(best.name) (\(ms) ms)"
            } else {
                vpn.connect(config: config)
                vpn.infoBanner = "🚀 Tự chọn & kết nối: \(best.name) (\(ms) ms)"
            }
        }
    }

    private func selectProfile(_ item: SavedProxyProfile) {
        let next = mergingUserRules(into: item.config, from: config)
        config = next
        SharedStore.saveConfig(config)
        SharedStore.syncWidgetState(config: config)
        reloadProxyanWidgets()
        if let cached = vpn.profilePings[item.id] {
            vpn.telemetry.activePingMs = cached > 0 ? cached : nil
        } else {
            vpn.telemetry.activePingMs = nil
            vpn.pingProfile(item)
        }
        if vpn.status == .connected || vpn.status == .connecting {
            vpn.switchAndReconnect(config: config)
            vpn.infoBanner = "↻ Đang chuyển sang \(item.name)..."
        } else {
            vpn.infoBanner = "✓ Đã chọn \(item.name)"
        }
    }

    private func openEditor(for profile: SavedProxyProfile?) {
        editorError = nil
        if let p = profile {
            editingProfileId = p.id
            editName = p.name
            editProto = p.config.protocolType
            editRawUri = p.config.rawUri
            editHost = p.config.host
            editPortText = String(p.config.port)
            editUser = p.config.username
            editPass = p.config.password
            editNodeSpoofSni = p.config.nodeSpoofSni
        } else {
            editingProfileId = nil
            editName = ""
            editProto = .socks5
            editRawUri = ""
            editHost = NetworkDiagnostics.detectWifiSubnet()?.suggestedGatewayIp ?? "192.168.43.1"
            editPortText = "1080"
            editUser = ""
            editPass = ""
            editNodeSpoofSni = ""
        }
        showEditorSheet = true
    }

    private func commitEditorSave() {
        editorError = nil
        var newCfg = config
        var finalName = editName.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanPerNodeSni = XrayBridge.cleanDomainInput(editNodeSpoofSni)

        if editProto.usesXrayCore {
            let rawTrimmed = editRawUri.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !rawTrimmed.isEmpty else {
                editorError = "Vui lòng dán link hoặc điền thông số máy chủ \(editProto.badge)"
                return
            }
            guard let parsed = NetworkDiagnostics.parseAnyProxyUri(rawTrimmed) else {
                editorError = "Link \(editProto.badge) không hợp lệ. Kiểm tra Host, Port và UUID/Password."
                return
            }
            if let xrayErr = XrayBridge.validateShareLink(rawTrimmed) {
                editorError = xrayErr
                return
            }
            newCfg.protocolType = parsed.config.protocolType
            newCfg.rawUri = parsed.config.rawUri
            newCfg.host = parsed.config.host
            newCfg.port = parsed.config.port
            newCfg.nodeSpoofSni = cleanPerNodeSni
            if finalName.isEmpty {
                finalName = parsed.name ?? "\(parsed.config.protocolType.badge) \(parsed.config.host):\(String(parsed.config.port))"
            }
        } else {
            let host = editHost.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !host.isEmpty, let port = Int(editPortText.trimmingCharacters(in: .whitespaces)), (1...65535).contains(port) else {
                editorError = "Địa chỉ IP/Host hoặc Port không hợp lệ (1–65535)"
                return
            }
            newCfg.protocolType = editProto
            newCfg.rawUri = ""
            newCfg.host = host
            newCfg.port = port
            newCfg.username = editUser
            newCfg.password = editPass
            newCfg.nodeSpoofSni = ""
            if finalName.isEmpty {
                finalName = "\(editProto.badge) \(host):\(String(port))"
            }
        }

        let savedProfile: SavedProxyProfile
        if let id = editingProfileId, let idx = profiles.firstIndex(where: { $0.id == id }) {
            let old = profiles[idx]
            savedProfile = SavedProxyProfile(
                id: id,
                name: finalName,
                config: newCfg,
                subscriptionId: old.subscriptionId,
                groupName: old.groupName,
                isPinned: old.isPinned
            )
            profiles[idx] = savedProfile
        } else {
            savedProfile = SavedProxyProfile(name: finalName, config: newCfg)
            profiles.insert(savedProfile, at: 0)
        }
        SharedStore.saveProfiles(profiles)
        config = newCfg
        SharedStore.saveConfig(config)
        SharedStore.syncWidgetState(config: config)
        reloadProxyanWidgets()
        if vpn.status == .connected || vpn.status == .connecting {
            vpn.switchAndReconnect(config: config)
        }
        vpn.telemetry.activePingMs = nil
        vpn.profilePings.removeValue(forKey: savedProfile.id)
        showEditorSheet = false
        vpn.infoBanner = "✓ Đã lưu máy chủ \(finalName)"
    }

    private func deleteProfile(_ id: UUID) {
        profiles.removeAll { $0.id == id }
        SharedStore.saveProfiles(profiles)
        vpn.profilePings.removeValue(forKey: id)
        recountSubGroupNodes()
    }

    private func autoDetectAndroidHotspot() {
        guard let sub = NetworkDiagnostics.detectWifiSubnet() else {
            vpn.errorMessage = "Chưa kết nối Wi-Fi — hãy nối iPhone vào Wi-Fi Hotspot của Android trước."
            return
        }
        let gw = sub.suggestedGatewayIp
        config.protocolType = .socks5
        config.rawUri = ""
        config.host = gw
        config.port = 1080
        SharedStore.saveConfig(config)

        var updatedAny = false
        for i in profiles.indices {
            if !profiles[i].config.protocolType.usesXrayCore && profiles[i].name.contains("Proxyan") {
                profiles[i].config.host = gw
                updatedAny = true
            }
        }
        if !updatedAny {
            profiles.insert(
                SavedProxyProfile(name: "Proxyan SOCKS5 (Android)", config: ProxyConfigModel(protocolType: .socks5, host: gw, port: 1080)),
                at: 0
            )
        }
        SharedStore.saveProfiles(profiles)
        vpn.errorMessage = nil
        vpn.infoBanner = "✓ Tìm thấy Hotspot Android: \(gw) (iPhone: \(sub.deviceIp))"
        vpn.runPing(host: gw, port: 1080)
    }

    private func pasteFromClipboard() {
        guard let raw = UIPasteboard.general.string else {
            vpn.errorMessage = "Clipboard đang trống."
            return
        }
        handleScannedOrPastedText(raw, source: "Clipboard")
    }

    private func handleScannedOrPastedText(_ raw: String, source: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            vpn.errorMessage = "\(source) đang trống."
            return
        }

        // Check if user pasted a Proxyan JSON Backup directly
        if trimmed.hasPrefix("{"),
           trimmed.contains("\"profiles\""),
           let data = trimmed.data(using: .utf8),
           (try? JSONDecoder().decode(ProxyanBackupPayload.self, from: data)) != nil {
            restoreBackup(from: data, sourceLabel: source)
            return
        }

        if NetworkDiagnostics.isLikelySubscriptionURL(trimmed) {
            subUrlInput = trimmed
            subNameInput = ""
            subError = nil
            showSubSheet = true
            return
        }

        let parsedList = NetworkChecker.parseSubscriptionText(trimmed)
        guard !parsedList.isEmpty else {
            vpn.errorMessage = "Không nhận diện được cấu hình từ \(source) (hỗ trợ link VLESS/VMess/Trojan/SS/HY2/WG/SOCKS5/HTTP, Clash YAML & Sub URL)"
            return
        }

        profiles.insert(contentsOf: parsedList, at: 0)
        SharedStore.saveProfiles(profiles)
        if let first = parsedList.first {
            config = mergingUserRules(into: first.config, from: config)
            SharedStore.saveConfig(config)
        }
        vpn.errorMessage = nil
        vpn.infoBanner = "✓ Đã nhập \(parsedList.count) máy chủ từ \(source)"
    }

    // MARK: - Multi-Subscription Management

    private func addNewSubscription() {
        let cleanUrl = subUrlInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanUrl.isEmpty else { return }
        subError = nil

        let existing = subGroups.first(where: { $0.url.caseInsensitiveCompare(cleanUrl) == .orderedSame })
        let targetId = existing?.id ?? UUID()
        let preferred = subNameInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? (existing?.name ?? "")
            : subNameInput.trimmingCharacters(in: .whitespacesAndNewlines)

        isImportingSub = true
        refreshingSubId = targetId

        NetworkChecker.importSubscription(
            urlString: cleanUrl,
            subscriptionId: targetId,
            preferredName: preferred
        ) { result in
            isImportingSub = false
            refreshingSubId = nil
            switch result {
            case .success(let out):
                applyImportedSubscription(
                    groupId: targetId,
                    name: out.suggestedName,
                    url: cleanUrl,
                    quota: out.quota,
                    importedProfiles: out.profiles,
                    closeModalOnFinish: true
                )
                subNameInput = ""
                subUrlInput = ""
            case .failure(let err):
                subError = err.localizedDescription
            }
        }
    }

    private func refreshSubscriptionGroup(_ group: SubscriptionGroup) {
        guard !isImportingSub else { return }
        subError = nil
        isImportingSub = true
        refreshingSubId = group.id

        NetworkChecker.importSubscription(
            urlString: group.url,
            subscriptionId: group.id,
            preferredName: group.name
        ) { result in
            isImportingSub = false
            refreshingSubId = nil
            switch result {
            case .success(let out):
                applyImportedSubscription(
                    groupId: group.id,
                    name: group.name.isEmpty ? out.suggestedName : group.name,
                    url: group.url,
                    quota: out.quota ?? group.quota,
                    importedProfiles: out.profiles,
                    closeModalOnFinish: false
                )
            case .failure(let err):
                subError = "Lỗi làm mới \(group.name): \(err.localizedDescription)"
                vpn.errorMessage = subError
            }
        }
    }

    private func refreshAllSubscriptions(onlyStale: Bool) {
        guard !isImportingSub, !subGroups.isEmpty else { return }
        let now = Date().timeIntervalSince1970
        let snapshot = onlyStale
            ? subGroups.filter { (now - $0.updatedAtEpoch) > 12 * 3600 }
            : subGroups
        guard !snapshot.isEmpty else { return }

        if !onlyStale { subError = nil }
        isImportingSub = true

        let dg = DispatchGroup()
        let lock = NSLock()
        var resultsByGroup: [UUID: SubscriptionFetchOutput] = [:]
        var lastErr: String? = nil

        for grp in snapshot {
            dg.enter()
            NetworkChecker.importSubscription(
                urlString: grp.url,
                subscriptionId: grp.id,
                preferredName: grp.name
            ) { res in
                lock.lock()
                switch res {
                case .success(let out):
                    resultsByGroup[grp.id] = out
                case .failure(let e):
                    lastErr = "\(grp.name): \(e.localizedDescription)"
                }
                lock.unlock()
                dg.leave()
            }
        }

        dg.notify(queue: .main) {
            isImportingSub = false
            refreshingSubId = nil
            var totalImported = 0
            for grp in snapshot {
                if let out = resultsByGroup[grp.id] {
                    totalImported += out.profiles.count
                    mergeSubscriptionProfiles(
                        groupId: grp.id,
                        name: grp.name.isEmpty ? out.suggestedName : grp.name,
                        url: grp.url,
                        quota: out.quota ?? grp.quota,
                        importedProfiles: out.profiles
                    )
                }
            }
            if resultsByGroup.isEmpty {
                if !onlyStale, let err = lastErr {
                    subError = err
                    vpn.errorMessage = err
                }
            } else {
                vpn.infoBanner = "✓ Đã cập nhật \(totalImported) máy chủ từ \(resultsByGroup.count)/\(snapshot.count) gói Sub"
                if !onlyStale {
                    vpn.pingAll(profiles: profiles)
                }
            }
        }
    }

    private func applyImportedSubscription(
        groupId: UUID,
        name: String,
        url: String,
        quota: SubscriptionQuota?,
        importedProfiles: [SavedProxyProfile],
        closeModalOnFinish: Bool
    ) {
        mergeSubscriptionProfiles(
            groupId: groupId,
            name: name,
            url: url,
            quota: quota,
            importedProfiles: importedProfiles
        )
        if vpn.status == .disconnected, let first = importedProfiles.first {
            config = mergingUserRules(into: first.config, from: config)
            SharedStore.saveConfig(config)
        }
        if closeModalOnFinish {
            showSubSheet = false
        }
        vpn.telemetry.activePingMs = nil
        vpn.infoBanner = "✓ Đã cập nhật gói \"\(name)\" (\(importedProfiles.count) máy chủ)"
        vpn.pingAll(profiles: importedProfiles)
    }

    private func mergeSubscriptionProfiles(
        groupId: UUID,
        name: String,
        url: String,
        quota: SubscriptionQuota?,
        importedProfiles: [SavedProxyProfile]
    ) {
        // Carry over `isPinned` flag if a refreshed node matches an already-pinned node in the same group
        let previousPinnedKeys = Set(
            profiles
                .filter { $0.subscriptionId == groupId && $0.isPinned }
                .map { "\($0.config.protocolType.rawValue)|\($0.config.host):\($0.config.port)|\($0.name)" }
        )
        let mergedImports: [SavedProxyProfile] = importedProfiles.map { item in
            let k = "\(item.config.protocolType.rawValue)|\(item.config.host):\(item.config.port)|\(item.name)"
            if previousPinnedKeys.contains(k) {
                var copy = item
                copy.isPinned = true
                return copy
            }
            return item
        }

        let updatedGroup = SubscriptionGroup(
            id: groupId,
            name: name,
            url: url,
            updatedAtEpoch: Date().timeIntervalSince1970,
            quota: quota,
            nodeCount: mergedImports.count
        )
        if let idx = subGroups.firstIndex(where: { $0.id == groupId }) {
            subGroups[idx] = updatedGroup
        } else {
            subGroups.append(updatedGroup)
        }
        SharedStore.saveSubscriptionGroups(subGroups)

        let preserved = profiles.filter { $0.subscriptionId != groupId }
        profiles = mergedImports + preserved
        SharedStore.saveProfiles(profiles)
    }

    private func deleteSubscriptionGroup(_ group: SubscriptionGroup) {
        subGroups.removeAll { $0.id == group.id }
        SharedStore.saveSubscriptionGroups(subGroups)
        profiles.removeAll { $0.subscriptionId == group.id }
        if profiles.isEmpty {
            let gw = NetworkDiagnostics.detectWifiSubnet()?.suggestedGatewayIp ?? "192.168.43.1"
            profiles = [
                SavedProxyProfile(
                    name: "Proxyan SOCKS5 (Android)",
                    config: ProxyConfigModel(protocolType: .socks5, host: gw, port: 1080)
                )
            ]
        }
        SharedStore.saveProfiles(profiles)
        vpn.infoBanner = "✓ Đã xóa gói Sub \"\(group.name)\""
    }

    private func recountSubGroupNodes() {
        var changed = false
        for i in subGroups.indices {
            let cnt = profiles.filter { $0.subscriptionId == subGroups[i].id }.count
            if subGroups[i].nodeCount != cnt {
                subGroups[i].nodeCount = cnt
                changed = true
            }
        }
        if changed {
            SharedStore.saveSubscriptionGroups(subGroups)
        }
    }
}

// MARK: - TAB 1: HOME

private struct HomeTabView: View {
    @ObservedObject var vpn: VPNManager
    @ObservedObject var updater: UpdateChecker
    @Binding var config: ProxyConfigModel
    @Binding var profiles: [SavedProxyProfile]
    let subGroups: [SubscriptionGroup]
    let isRefreshingSub: Bool
    let deadNodeCount: Int

    let onAdd: () -> Void
    let onSelect: (SavedProxyProfile) -> Void
    let onTogglePin: (SavedProxyProfile) -> Void
    let onEdit: (SavedProxyProfile) -> Void
    let onDelete: (SavedProxyProfile) -> Void
    let onCleanDeadNodes: () -> Void
    let onCopyLink: (SavedProxyProfile) -> Void
    let onShowProfileQR: (SavedProxyProfile) -> Void
    let onPingProfile: (SavedProxyProfile) -> Void
    let onPingAll: ([SavedProxyProfile]) -> Void
    let onAutoSelectBest: ([SavedProxyProfile]) -> Void
    let onToggleRoutingMode: () -> Void
    let onAutoDetectAndroid: () -> Void
    let onPaste: () -> Void
    let onShowQR: () -> Void
    let onShowSub: () -> Void
    let onQuickRefreshSub: (UUID?) -> Void

    @State private var searchText: String = ""
    @State private var sortByPing: Bool = false
    @State private var groupFilter: ServerGroupFilter = .all
    @State private var countryFlagFilter: String = ""

    private var availableCountryFlags: [String] {
        var flags: [String] = []
        for item in profiles {
            if let first = item.displayFlagAndName.split(separator: " ").first.map(String.init),
               first.unicodeScalars.contains(where: { $0.value >= 0x1F1E6 && $0.value <= 0x1F1FF }),
               !flags.contains(first) {
                flags.append(first)
            }
        }
        return flags
    }

    private var isConnected: Bool { vpn.status == .connected }
    private var isBusy: Bool { vpn.status == .connecting || vpn.status == .disconnecting || vpn.status == .reasserting }

    private var groupFilteredProfiles: [SavedProxyProfile] {
        switch groupFilter {
        case .all:
            return profiles
        case .manual:
            return profiles.filter { $0.subscriptionId == nil }
        case .sub(let id):
            return profiles.filter { $0.subscriptionId == id }
        }
    }

    private var displayedProfiles: [SavedProxyProfile] {
        var list = groupFilteredProfiles
        if !countryFlagFilter.isEmpty {
            list = list.filter { $0.displayFlagAndName.hasPrefix(countryFlagFilter) }
        }
        if !searchText.trimmingCharacters(in: .whitespaces).isEmpty {
            let q = searchText.lowercased()
            list = list.filter {
                $0.name.lowercased().contains(q) ||
                $0.config.host.lowercased().contains(q) ||
                $0.config.protocolType.badge.lowercased().contains(q) ||
                ($0.groupName?.lowercased().contains(q) ?? false)
            }
        }
        // Always keep ⭐ Pinned servers at the top; sort by ping within pinned/unpinned if enabled
        let pinned = list.filter { $0.isPinned }
        let unpinned = list.filter { !$0.isPinned }

        func sortChunk(_ items: [SavedProxyProfile]) -> [SavedProxyProfile] {
            guard sortByPing else { return items }
            return items.sorted { a, b in
                let pa = vpn.profilePings[a.id]
                let pb = vpn.profilePings[b.id]
                switch (pa, pb) {
                case let (x?, y?):
                    if x > 0 && y > 0 { return x < y }
                    if x > 0 { return true }
                    if y > 0 { return false }
                    return false
                case (_?, nil): return true
                case (nil, _?): return false
                default: return false
                }
            }
        }
        return sortChunk(pinned) + sortChunk(unpinned)
    }

    private var activeProfile: SavedProxyProfile? {
        profiles.first(where: { isActiveConfig($0.config, config) })
    }

    var body: some View {
        ZStack {
            AppTheme.bgDark.ignoresSafeArea()
            ScrollView {
                LazyVStack(spacing: 14) {
                    homeHeader
                    if let upd = updater.availableUpdate {
                        UpdateBannerCard(updater: updater, info: upd)
                    }
                    powerAndStatsCard
                    PublicIpBar(vpn: vpn)
                    SpeedAndServiceTestCard(vpn: vpn, routingMode: config.routingMode)
                    serverListCard
                }
                .padding(14)
            }
        }
    }

    private var homeHeader: some View {
        HStack(spacing: 8) {
            Text("Proxyan")
                .font(.system(size: 24, weight: .bold))
                .foregroundColor(.white)
            Text("v\(updater.currentVersion)")
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(AppTheme.cyanAccent)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(AppTheme.pillDark)
                .cornerRadius(6)
            Spacer()
            Button(action: onToggleRoutingMode) {
                Text(config.routingMode.shortLabel)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(config.routingMode == .bypassVN ? AppTheme.emerald : .white)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(AppTheme.pillDark)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(config.routingMode == .bypassVN ? AppTheme.emerald.opacity(0.7) : AppTheme.borderDark, lineWidth: 1)
                    )
                    .cornerRadius(8)
            }
            Button(action: onAdd) {
                Image(systemName: "plus")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 32, height: 32)
                    .background(AppTheme.primaryBlue)
                    .cornerRadius(9)
            }
        }
    }

    private var powerAndStatsCard: some View {
        VStack(spacing: 12) {
            PowerCircleSection(
                vpn: vpn,
                telemetry: vpn.telemetry,
                config: config,
                isConnected: isConnected,
                isBusy: isBusy,
                activeProfile: activeProfile,
                onToggle: { vpn.toggle(config: config) },
                onQuickPing: {
                    if let prof = activeProfile {
                        onPingProfile(prof)
                    } else {
                        vpn.runPing(host: config.host, port: config.port)
                    }
                }
            )
            TelemetryStatsStrip(telemetry: vpn.telemetry, isConnected: isConnected)
            HeroMessagesSection(vpn: vpn)
        }
        .padding(14)
        .background(AppTheme.cardDark)
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(AppTheme.borderDark, lineWidth: 1))
        .cornerRadius(16)
    }

    private var serverListCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 5) {
                Text("MÁY CHỦ (\(displayedProfiles.count))")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(AppTheme.textSub)
                Spacer()
                if deadNodeCount > 0 {
                    Button(action: onCleanDeadNodes) {
                        Text("🧹 Dọn (\(deadNodeCount))")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(.red)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 5)
                            .background(AppTheme.pillDark)
                            .cornerRadius(7)
                    }
                }
                if displayedProfiles.count > 1 {
                    Button(action: { onAutoSelectBest(displayedProfiles) }) {
                        Text("🚀 Tự chọn")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(AppTheme.primaryBlue)
                            .cornerRadius(7)
                    }
                    .disabled(vpn.isPingingAll)

                    Button(action: { sortByPing.toggle() }) {
                        Text(sortByPing ? "↕ Ping" : "↕ Mặc định")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(sortByPing ? AppTheme.emerald : AppTheme.textSub)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 5)
                            .background(AppTheme.pillDark)
                            .cornerRadius(7)
                    }
                }
                Button(action: {
                    config.compactServerList.toggle()
                    SharedStore.saveConfig(config)
                }) {
                    Text(config.compactServerList ? "☰ Gọn" : "▤ Đủ")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(config.compactServerList ? AppTheme.emerald : AppTheme.textSub)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 5)
                        .background(AppTheme.pillDark)
                        .cornerRadius(7)
                }
                Button(action: { onPingAll(displayedProfiles) }) {
                    Text(vpn.isPingingAll ? "Đang đo..." : "⚡ Ping")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(AppTheme.cyanAccent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(AppTheme.pillDark)
                        .cornerRadius(7)
                }
                .disabled(vpn.isPingingAll)
            }

            // v6.1: 1-Tap Country Filter chips
            if !availableCountryFlags.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        Button(action: { countryFlagFilter = "" }) {
                            Text("🌍 Mọi nước")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(countryFlagFilter.isEmpty ? AppTheme.emerald : AppTheme.pillDark)
                                .cornerRadius(7)
                        }
                        ForEach(availableCountryFlags, id: \.self) { fl in
                            Button(action: { countryFlagFilter = (countryFlagFilter == fl) ? "" : fl }) {
                                Text(fl)
                                    .font(.system(size: 13))
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 4)
                                    .background(countryFlagFilter == fl ? AppTheme.emerald : AppTheme.pillDark)
                                    .cornerRadius(7)
                            }
                        }
                    }
                }
            }

            HStack(spacing: 6) {
                Button(action: onAutoDetectAndroid) {
                    Text("🔍 Android")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 34)
                        .background(AppTheme.pillDark)
                        .cornerRadius(8)
                }
                Button(action: onPaste) {
                    Text("📋 Dán")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 62, height: 34)
                        .background(AppTheme.pillDark)
                        .cornerRadius(8)
                }
                Button(action: onShowQR) {
                    Text("📷 QR")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 58, height: 34)
                        .background(AppTheme.pillDark)
                        .cornerRadius(8)
                }
                Button(action: onShowSub) {
                    Text(subGroups.isEmpty ? "☁️ Sub" : "☁️ Sub (\(subGroups.count))")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 9)
                        .frame(height: 34)
                        .background(AppTheme.pillDark)
                        .cornerRadius(8)
                }
            }

            if !subGroups.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        groupChip(title: "Tất cả (\(profiles.count))", match: .all)
                        let manualCount = profiles.filter { $0.subscriptionId == nil }.count
                        groupChip(title: "Thủ công (\(manualCount))", match: .manual)
                        ForEach(subGroups) { grp in
                            let cnt = profiles.filter { $0.subscriptionId == grp.id }.count
                            groupChip(title: "\(grp.name) (\(cnt))", match: .sub(grp.id))
                        }
                        Button(action: {
                            if case .sub(let gid) = groupFilter {
                                onQuickRefreshSub(gid)
                            } else {
                                onQuickRefreshSub(nil)
                            }
                        }) {
                            Text(isRefreshingSub ? "⏳..." : "🔄 Làm mới Sub")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(AppTheme.cyanAccent)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(AppTheme.bgDark)
                                .cornerRadius(7)
                        }
                        .disabled(isRefreshingSub)
                    }
                }
            }

            if profiles.count >= 5 {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12))
                        .foregroundColor(AppTheme.textSub)
                    TextField("Tìm máy chủ theo tên / IP / giao thức / nhóm...", text: $searchText)
                        .font(.system(size: 12))
                        .foregroundColor(.white)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                    if !searchText.isEmpty {
                        Button(action: { searchText = "" }) {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 13))
                                .foregroundColor(AppTheme.textSub)
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(AppTheme.bgDark)
                .cornerRadius(8)
            }

            LazyVStack(spacing: 8) {
                ForEach(displayedProfiles) { item in
                    ServerRowView(
                        item: item,
                        active: isActiveConfig(item.config, config),
                        pingVal: vpn.profilePings[item.id],
                        canDelete: profiles.count > 1,
                        compact: config.compactServerList,
                        onSelect: { onSelect(item) },
                        onTogglePin: { onTogglePin(item) },
                        onShowQR: { onShowProfileQR(item) },
                        onEdit: { onEdit(item) },
                        onCopy: { onCopyLink(item) },
                        onDelete: { onDelete(item) }
                    )
                }
            }
        }
        .padding(14)
        .background(AppTheme.cardDark)
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppTheme.borderDark, lineWidth: 1))
        .cornerRadius(14)
    }

    private func groupChip(title: String, match: ServerGroupFilter) -> some View {
        let selected = (groupFilter == match)
        return Button(action: { groupFilter = match }) {
            Text(title)
                .font(.system(size: 10, weight: .bold))
                .foregroundColor(selected ? .white : AppTheme.textSub)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(selected ? AppTheme.primaryBlue : AppTheme.bgDark)
                .cornerRadius(7)
        }
    }
}

// MARK: - Mini Speedtest & Service Unlock Card

private struct SpeedAndServiceTestCard: View {
    @ObservedObject var vpn: VPNManager
    let routingMode: RoutingMode

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Button(action: { vpn.toggleSpeedtest() }) {
                    HStack(spacing: 4) {
                        Image(systemName: vpn.isRunningSpeedtest ? "stop.circle.fill" : "speedometer")
                            .font(.system(size: 12, weight: .bold))
                        Text(vpn.isRunningSpeedtest ? "Dừng" : "Tốc độ")
                            .font(.system(size: 11, weight: .bold))
                    }
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 36)
                    .background(vpn.isRunningSpeedtest ? AppTheme.amber : AppTheme.pillDark)
                    .cornerRadius(9)
                }

                Button(action: { vpn.runServiceUnlockCheck() }) {
                    HStack(spacing: 4) {
                        Image(systemName: "globe")
                            .font(.system(size: 12, weight: .bold))
                        Text(vpn.isCheckingServices ? "Test..." : "ChatGPT/TikTok")
                            .font(.system(size: 11, weight: .bold))
                    }
                    .foregroundColor(AppTheme.cyanAccent)
                    .frame(maxWidth: .infinity)
                    .frame(height: 36)
                    .background(AppTheme.pillDark)
                    .cornerRadius(9)
                }
                .disabled(vpn.isCheckingServices)

                Button(action: { vpn.runDnsAndUdpCheck(routingMode: routingMode) }) {
                    HStack(spacing: 4) {
                        Image(systemName: "shield.lefthalf.filled")
                            .font(.system(size: 12, weight: .bold))
                        Text(vpn.isCheckingDnsUdp ? "Đang đo..." : "DNS & UDP")
                            .font(.system(size: 11, weight: .bold))
                    }
                    .foregroundColor(AppTheme.emerald)
                    .frame(maxWidth: .infinity)
                    .frame(height: 36)
                    .background(AppTheme.pillDark)
                    .cornerRadius(9)
                }
                .disabled(vpn.isCheckingDnsUdp)
            }

            if vpn.isRunningSpeedtest || vpn.speedtestMbps != nil || vpn.speedtestError != nil {
                VStack(alignment: .leading, spacing: 5) {
                    if let err = vpn.speedtestError {
                        Text("⚠ \(err)")
                            .font(.system(size: 11))
                            .foregroundColor(AppTheme.amber)
                    } else if let mbps = vpn.speedtestMbps {
                        HStack {
                            Text(String(format: "⚡ %.1f Mbps", mbps))
                                .font(.system(size: 14, weight: .bold, design: .monospaced))
                                .foregroundColor(AppTheme.emerald)
                            Text("(\(SharedStore.formatBytes(vpn.speedtestBytesPerSec))/s)")
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundColor(AppTheme.textSub)
                            Spacer()
                            if vpn.isRunningSpeedtest {
                                Text("\(Int(vpn.speedtestProgress * 100))%")
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(AppTheme.cyanAccent)
                            }
                        }
                        if vpn.isRunningSpeedtest {
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    RoundedRectangle(cornerRadius: 3)
                                        .fill(AppTheme.pillDark)
                                        .frame(height: 5)
                                    RoundedRectangle(cornerRadius: 3)
                                        .fill(AppTheme.emerald)
                                        .frame(width: max(6, geo.size.width * CGFloat(min(1.0, vpn.speedtestProgress))), height: 5)
                                }
                            }
                            .frame(height: 5)
                        }
                    }
                }
                .padding(.top, 2)
            }

            if !vpn.serviceResults.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(vpn.serviceResults) { item in
                            HStack(spacing: 4) {
                                Text(item.name)
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundColor(.white)
                                Text(statusLabel(for: item.status))
                                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                                    .foregroundColor(statusColor(for: item.status))
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(AppTheme.bgDark)
                            .overlay(
                                RoundedRectangle(cornerRadius: 7)
                                    .stroke(statusColor(for: item.status).opacity(0.45), lineWidth: 1)
                            )
                            .cornerRadius(7)
                        }
                    }
                }
            }

            if let du = vpn.dnsUdpSummary {
                VStack(alignment: .leading, spacing: 4) {
                    Text(du.dnsResolverText)
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundColor(du.isDnsSafe ? AppTheme.emerald : AppTheme.amber)
                    Text(du.udpStatusText)
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundColor(du.isUdpOk ? AppTheme.cyanAccent : .red)
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(AppTheme.bgDark)
                .cornerRadius(8)
            }
        }
        .padding(12)
        .background(AppTheme.cardDark)
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppTheme.borderDark, lineWidth: 1))
        .cornerRadius(14)
    }

    private func statusLabel(for status: ServiceStatusKind) -> String {
        switch status {
        case .ok(let ms): return "\(ms)ms"
        case .restricted: return "Chặn(403)"
        case .unreachable: return "Lỗi"
        }
    }

    private func statusColor(for status: ServiceStatusKind) -> Color {
        switch status {
        case .ok(let ms): return ms < 350 ? AppTheme.emerald : AppTheme.amber
        case .restricted: return AppTheme.amber
        case .unreachable: return .red
        }
    }
}

// MARK: - Isolated High-Frequency Leaf Views

private struct PowerCircleSection: View {
    @ObservedObject var vpn: VPNManager
    @ObservedObject var telemetry: TelemetryModel
    let config: ProxyConfigModel
    let isConnected: Bool
    let isBusy: Bool
    let activeProfile: SavedProxyProfile?
    let onToggle: () -> Void
    let onQuickPing: () -> Void

    private var circleColors: [Color] {
        if isConnected {
            return [AppTheme.emerald, Color(red: 0.03, green: 0.52, blue: 0.38)]
        } else if isBusy {
            return [AppTheme.amber, Color(red: 0.78, green: 0.45, blue: 0.02)]
        } else {
            return [AppTheme.primaryBlue, Color(red: 0.10, green: 0.32, blue: 0.74)]
        }
    }

    private var activeDpiBadges: String {
        var tags: [String] = []
        if !config.nodeSpoofSni.trimmingCharacters(in: .whitespaces).isEmpty {
            tags.append("NodeSNI:\(XrayBridge.cleanDomainInput(config.nodeSpoofSni))")
        } else if config.enableSpoofSni && !config.spoofSni.trimmingCharacters(in: .whitespaces).isEmpty {
            tags.append("SNI:\(XrayBridge.cleanDomainInput(config.spoofSni))")
        } else if config.autoSpoofSni {
            tags.append("AutoSpoof")
        }
        if config.enableTlsFragment {
            tags.append("Frag:\(config.fragmentPackets)")
        }
        if config.enableMux {
            tags.append("Mux:\(config.muxConcurrency)")
        }
        if config.enableUdpNoise {
            tags.append("UDPNoise")
        }
        if config.autoFailover {
            tags.append("Failover")
        }
        return tags.joined(separator: " • ")
    }

    var body: some View {
        VStack(spacing: 11) {
            Button(action: onToggle) {
                ZStack {
                    Circle()
                        .fill((isConnected ? AppTheme.emerald : (isBusy ? AppTheme.amber : AppTheme.primaryBlue)).opacity(0.16))
                        .frame(width: 148, height: 148)

                    Circle()
                        .stroke(isConnected ? AppTheme.emerald : (isBusy ? AppTheme.amber : AppTheme.primaryBlue), lineWidth: 3)
                        .frame(width: 128, height: 128)

                    Circle()
                        .fill(
                            LinearGradient(
                                gradient: Gradient(colors: circleColors),
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 116, height: 116)

                    VStack(spacing: 5) {
                        Image(systemName: "power")
                            .font(.system(size: 32, weight: .bold))
                            .foregroundColor(.white)
                        Text(isConnected ? SharedStore.formatDuration(telemetry.connectedSeconds) : (isBusy ? "Đang nối..." : "Kết nối"))
                            .font(.system(size: 13, weight: .bold, design: .monospaced))
                            .foregroundColor(.white)
                    }
                }
            }
            .disabled(isBusy)
            .padding(.top, 2)

            if let prof = activeProfile {
                Text(prof.displayFlagAndName)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(AppTheme.cyanAccent)
                    .lineLimit(1)
            }

            HStack(spacing: 6) {
                Text(config.protocolType.badge)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(AppTheme.badgeColor(for: config.protocolType))
                    .cornerRadius(5)

                Text("\(config.host):\(String(config.port))")
                    .font(.system(size: 13, weight: .bold, design: .monospaced))
                    .foregroundColor(.white)
                    .lineLimit(1)

                Button(action: onQuickPing) {
                    if vpn.isPinging {
                        Text("Đang đo...")
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundColor(AppTheme.textSub)
                    } else if let ms = telemetry.activePingMs {
                        Text("• \(ms) ms")
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .foregroundColor(ms < 150 ? AppTheme.emerald : AppTheme.amber)
                    } else {
                        Text("• Ping")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundColor(AppTheme.cyanAccent)
                    }
                }
                .disabled(vpn.isPinging)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(AppTheme.bgDark)
                .cornerRadius(6)
            }

            if !activeDpiBadges.isEmpty && config.protocolType.usesXrayCore {
                Text("🛡 \(activeDpiBadges)")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundColor(AppTheme.emerald)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(AppTheme.bgDark)
                    .cornerRadius(6)
            }
        }
    }
}

private struct TelemetryStatsStrip: View {
    @ObservedObject var telemetry: TelemetryModel
    let isConnected: Bool

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                VStack(spacing: 2) {
                    Text("TỐC ĐỘ ↑")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundColor(AppTheme.textSub)
                    Text(telemetry.statsSupported ? "\(SharedStore.formatBytes(telemetry.speedUp))/s" : "--")
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundColor(AppTheme.cyanAccent)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(AppTheme.pillDark)
                .cornerRadius(9)

                VStack(spacing: 2) {
                    Text("TỐC ĐỘ ↓")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundColor(AppTheme.textSub)
                    Text(telemetry.statsSupported ? "\(SharedStore.formatBytes(telemetry.speedDown))/s" : "--")
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundColor(AppTheme.emerald)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(AppTheme.pillDark)
                .cornerRadius(9)

                VStack(spacing: 2) {
                    Text("TỔNG DÙNG")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundColor(AppTheme.textSub)
                    Text(SharedStore.formatBytes(telemetry.lifetimeUp + telemetry.lifetimeDown))
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundColor(.white)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(AppTheme.pillDark)
                .cornerRadius(9)
            }

            if isConnected && telemetry.statsSupported {
                LiveSpeedSparkline(
                    downSamples: telemetry.speedHistoryDown,
                    upSamples: telemetry.speedHistoryUp
                )
            }
        }
    }
}

private struct LiveSpeedSparkline: View {
    let downSamples: [Double]
    let upSamples: [Double]

    private var peakValue: Double {
        let maxD = downSamples.max() ?? 0
        let maxU = upSamples.max() ?? 0
        return max(1024.0, max(maxD, maxU))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("📈 BIỂU ĐỒ TỐC ĐỘ THỜI GIAN THỰC")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundColor(AppTheme.textSub)
                Spacer()
                Text("Đỉnh: \(SharedStore.formatBytes(UInt64(peakValue)))/s")
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundColor(AppTheme.textSub)
            }
            GeometryReader { geo in
                let w = max(1, geo.size.width)
                let h = max(1, geo.size.height)
                let peak = peakValue
                ZStack {
                    // Subtle horizontal grid
                    Path { p in
                        p.move(to: CGPoint(x: 0, y: h * 0.5))
                        p.addLine(to: CGPoint(x: w, y: h * 0.5))
                    }
                    .stroke(AppTheme.borderDark.opacity(0.6), style: StrokeStyle(lineWidth: 0.7, dash: [3, 3]))

                    if downSamples.count >= 2 {
                        sparklineFill(samples: downSamples, w: w, h: h, peak: peak)
                            .fill(AppTheme.emerald.opacity(0.18))
                        sparklinePath(samples: downSamples, w: w, h: h, peak: peak)
                            .stroke(AppTheme.emerald, lineWidth: 1.8)
                    }
                    if upSamples.count >= 2 {
                        sparklinePath(samples: upSamples, w: w, h: h, peak: peak)
                            .stroke(AppTheme.cyanAccent, lineWidth: 1.3)
                    }
                }
            }
            .frame(height: 44)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(AppTheme.pillDark)
        .cornerRadius(9)
    }

    private func sparklinePath(samples: [Double], w: CGFloat, h: CGFloat, peak: Double) -> Path {
        Path { p in
            let count = samples.count
            guard count >= 2 else { return }
            let stepX = w / CGFloat(count - 1)
            for (i, val) in samples.enumerated() {
                let x = CGFloat(i) * stepX
                let ratio = CGFloat(min(1.0, max(0.0, val / peak)))
                let y = h - 3 - ratio * (h - 6)
                if i == 0 { p.move(to: CGPoint(x: x, y: y)) }
                else { p.addLine(to: CGPoint(x: x, y: y)) }
            }
        }
    }

    private func sparklineFill(samples: [Double], w: CGFloat, h: CGFloat, peak: Double) -> Path {
        var p = sparklinePath(samples: samples, w: w, h: h, peak: peak)
        p.addLine(to: CGPoint(x: w, y: h))
        p.addLine(to: CGPoint(x: 0, y: h))
        p.closeSubpath()
        return p
    }
}

private struct HeroMessagesSection: View {
    @ObservedObject var vpn: VPNManager
    @ObservedObject var telemetry: TelemetryModel

    init(vpn: VPNManager) {
        self.vpn = vpn
        self.telemetry = vpn.telemetry
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let banner = vpn.infoBanner, !banner.isEmpty {
                Text(banner)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(AppTheme.emerald)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let err = vpn.errorMessage, !err.isEmpty {
                HStack(alignment: .top, spacing: 6) {
                    Text("Lỗi: \(err)")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button(action: { vpn.errorMessage = nil }) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 14))
                            .foregroundColor(.red.opacity(0.8))
                    }
                }
            }
            Text(String(format: "App %.1f MB • Tunnel %.1f MB", telemetry.appRamMB, telemetry.tunnelRamMB))
                .font(.system(size: 10, design: .monospaced))
                .foregroundColor(AppTheme.textSub.opacity(0.85))
        }
    }
}

private struct UpdateBannerCard: View {
    @ObservedObject var updater: UpdateChecker
    let info: AppUpdateInfo

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("✨ Có bản cập nhật mới v\(info.version)")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(.white)
                Spacer()
                Button("Đóng") { updater.availableUpdate = nil }
                    .font(.system(size: 11))
                    .foregroundColor(AppTheme.textSub)
            }
            HStack(spacing: 8) {
                Button(action: { updater.installWithTrollStore(info) }) {
                    Text("🚀 Cài bằng TrollStore")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 34)
                        .background(AppTheme.emerald)
                        .cornerRadius(8)
                }
                Button(action: { updater.downloadInSafari(info) }) {
                    Text("⬇ Tải .ipa")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 96, height: 34)
                        .background(AppTheme.primaryBlue)
                        .cornerRadius(8)
                }
            }
            if !updater.actionMessage.isEmpty {
                Text(updater.actionMessage)
                    .font(.system(size: 11))
                    .foregroundColor(AppTheme.cyanAccent)
            }
        }
        .padding(12)
        .background(AppTheme.cardDark)
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppTheme.emerald, lineWidth: 1.2))
        .cornerRadius(14)
    }
}

private struct PublicIpBar: View {
    @ObservedObject var vpn: VPNManager

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("IP HIỆN TẠI")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(AppTheme.textSub)
                if vpn.isCheckingIp {
                    Text("Đang kiểm tra IP...")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(AppTheme.cyanAccent)
                } else if let err = vpn.ipCheckError {
                    Text(err)
                        .font(.system(size: 12))
                        .foregroundColor(AppTheme.amber)
                } else if let info = vpn.publicIp {
                    Text("\(info.ip) • \(info.country)")
                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                        .foregroundColor(AppTheme.emerald)
                    if !info.isp.isEmpty {
                        Text(info.isp)
                            .font(.system(size: 11))
                            .foregroundColor(AppTheme.textSub)
                    }
                } else {
                    Text("Bấm làm mới để kiểm tra IP đầu ra")
                        .font(.system(size: 12))
                        .foregroundColor(AppTheme.textSub)
                }
            }
            Spacer()
            Button(action: { vpn.checkPublicIp() }) {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 36, height: 36)
                    .background(AppTheme.pillDark)
                    .cornerRadius(9)
            }
            .disabled(vpn.isCheckingIp)
        }
        .padding(12)
        .background(AppTheme.cardDark)
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppTheme.borderDark, lineWidth: 1))
        .cornerRadius(14)
    }
}

private struct ServerRowView: View {
    let item: SavedProxyProfile
    let active: Bool
    let pingVal: Int?
    let canDelete: Bool
    let compact: Bool
    let onSelect: () -> Void
    let onTogglePin: () -> Void
    let onShowQR: () -> Void
    let onEdit: () -> Void
    let onCopy: () -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            Button(action: onSelect) {
                HStack(spacing: compact ? 6 : 8) {
                    Text(item.config.protocolType.badge)
                        .font(.system(size: compact ? 8 : 9, weight: .bold, design: .monospaced))
                        .foregroundColor(.white)
                        .frame(width: compact ? 36 : 42, height: compact ? 20 : 26)
                        .background(AppTheme.badgeColor(for: item.config.protocolType))
                        .cornerRadius(6)

                    if compact {
                        Text(item.displayFlagAndName)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(.white)
                            .lineLimit(1)
                    } else {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.displayFlagAndName)
                                .font(.system(size: 13, weight: .bold))
                                .foregroundColor(.white)
                                .lineLimit(1)
                            HStack(spacing: 4) {
                                if let grp = item.groupName, !grp.isEmpty {
                                    Text(grp)
                                        .font(.system(size: 9, weight: .semibold))
                                        .foregroundColor(AppTheme.cyanAccent)
                                        .lineLimit(1)
                                    Text("•")
                                        .font(.system(size: 9))
                                        .foregroundColor(AppTheme.textSub)
                                }
                                Text("\(item.config.host):\(String(item.config.port))")
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(AppTheme.textSub)
                                    .lineLimit(1)
                                if !item.config.nodeSpoofSni.trimmingCharacters(in: .whitespaces).isEmpty {
                                    Text("• SNI:\(item.config.nodeSpoofSni)")
                                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                                        .foregroundColor(AppTheme.emerald)
                                        .lineLimit(1)
                                }
                            }
                        }
                    }
                    Spacer(minLength: 2)

                    if let p = pingVal {
                        Text(p > 0 ? "\(p) ms" : "Lỗi")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundColor(p <= 0 ? .red : (p < 150 ? AppTheme.emerald : AppTheme.amber))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 3)
                            .background(AppTheme.bgDark)
                            .cornerRadius(5)
                    } else if active {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 13))
                            .foregroundColor(AppTheme.emerald)
                    }
                }
            }

            Button(action: onTogglePin) {
                Image(systemName: item.isPinned ? "star.fill" : "star")
                    .font(.system(size: 12))
                    .foregroundColor(item.isPinned ? AppTheme.amber : AppTheme.textSub.opacity(0.65))
                    .padding(compact ? 3 : 4)
            }

            if !compact {
                Button(action: onShowQR) {
                    Image(systemName: "qrcode")
                        .font(.system(size: 12))
                        .foregroundColor(AppTheme.cyanAccent)
                        .padding(4)
                }

                Button(action: onEdit) {
                    Image(systemName: "pencil")
                        .font(.system(size: 12))
                        .foregroundColor(AppTheme.textSub)
                        .padding(4)
                }

                Button(action: onCopy) {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 11))
                        .foregroundColor(AppTheme.textSub)
                        .padding(4)
                }

                if canDelete {
                    Button(action: onDelete) {
                        Image(systemName: "trash")
                            .font(.system(size: 12))
                            .foregroundColor(.red.opacity(0.8))
                            .padding(4)
                    }
                }
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, compact ? 6 : 10)
        .background(AppTheme.pillDark)
        .overlay(
            RoundedRectangle(cornerRadius: compact ? 8 : 11)
                .stroke(active ? AppTheme.emerald : (item.isPinned ? AppTheme.amber.opacity(0.55) : AppTheme.borderDark), lineWidth: active ? 1.5 : 1)
        )
        .cornerRadius(compact ? 8 : 11)
    }
}

// MARK: - TAB 2: ROUTING & MAGIC V2RAY ANTI-DPI / SPOOF SNI

private struct RoutingTabView: View {
    @Binding var config: ProxyConfigModel
    @ObservedObject var vpn: VPNManager
    let profiles: [SavedProxyProfile]
    let onApplyNow: () -> Void
    let onApplyNodeBugHost: (String) -> Void
    let onApplyCleanIp: (String) -> Void
    let onAddProfile: (SavedProxyProfile) -> Void
    let onReplaceProfiles: ([SavedProxyProfile]) -> Void
    @State private var blocklistURL: String = ""
    @State private var optimizeWithCleanIp: Bool = false

    private func profileName(for idStr: String) -> String {
        let clean = idStr.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty,
              let hit = profiles.first(where: { $0.id.uuidString.caseInsensitiveCompare(clean) == .orderedSame }) else {
            return "Mặc định (Node chính)"
        }
        return hit.displayFlagAndName
    }

    private func addInspectorRule(_ host: String, to target: String) {
        let clean = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        func appendUnique(_ existing: String) -> String {
            var parts = existing.components(separatedBy: CharacterSet(charactersIn: ",;\n"))
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            if !parts.contains(where: { $0.caseInsensitiveCompare(clean) == .orderedSame }) {
                parts.append(clean)
            }
            return parts.joined(separator: ", ")
        }
        switch target {
        case "allow":
            config.allowDomains = appendUnique(config.allowDomains)
            vpn.infoBanner = "✓ Đã thêm \(clean) vào Allowlist"
        case "direct":
            config.bypassDomains = appendUnique(config.bypassDomains)
            vpn.infoBanner = "✓ Đã thêm \(clean) vào Đi thẳng"
        default:
            config.blockedDomains = appendUnique(config.blockedDomains)
            vpn.infoBanner = "✓ Đã thêm \(clean) vào Blocklist"
        }
        SharedStore.saveConfig(config)
    }

    @ViewBuilder
    private func nodePickerMenu(title: String, selectedId: Binding<String>) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(AppTheme.textSub)
            Spacer()
            Menu {
                Button("Mặc định (Không chọn)") {
                    selectedId.wrappedValue = ""
                    SharedStore.saveConfig(config)
                }
                ForEach(profiles) { item in
                    Button(item.displayFlagAndName) {
                        selectedId.wrappedValue = item.id.uuidString
                        SharedStore.saveConfig(config)
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(profileName(for: selectedId.wrappedValue))
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundColor(AppTheme.cyanAccent)
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(AppTheme.cyanAccent)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(AppTheme.pillDark)
                .cornerRadius(8)
            }
        }
    }

    private var hasUnappliedChanges: Bool {
        guard vpn.status == .connected, let running = vpn.activeTunnelConfig else {
            return false
        }
        return config.hasRoutingDiff(from: running)
    }

    private let spoofPresets: [(label: String, domain: String)] = [
        ("Speedtest", "www.speedtest.com"),
        ("TikTok", "m.tiktok.com"),
        ("YouTube", "m.youtube.com"),
        ("Zalo", "zalo.me"),
        ("Liên Quân", "dl.kgvn.garenanow.com"),
        ("Facebook", "m.facebook.com")
    ]

    var body: some View {
        ZStack {
            AppTheme.bgDark.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Quy tắc & Chống DPI")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundColor(.white)

                    if hasUnappliedChanges {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Cấu hình đã thay đổi")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundColor(.white)
                                Text("Bấm Áp dụng ngay để kết nối lại với thiết lập mới.")
                                    .font(.system(size: 11))
                                    .foregroundColor(AppTheme.textSub)
                            }
                            Spacer()
                            Button(action: onApplyNow) {
                                Text("↻ Áp dụng ngay")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 9)
                                    .background(AppTheme.emerald)
                                    .cornerRadius(9)
                            }
                        }
                        .padding(12)
                        .background(AppTheme.cardDark)
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppTheme.emerald, lineWidth: 1.4))
                        .cornerRadius(14)
                    }

                    // 0. 1-Tap Rule Presets Card (v5.7)
                    VStack(alignment: .leading, spacing: 10) {
                        Text("⚡ PRESET QUY TẮC 1 CHẠM (v5.7)")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(AppTheme.cyanAccent)

                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                            ForEach(RulePreset.allCases) { preset in
                                Button(action: {
                                    preset.apply(to: &config)
                                    SharedStore.saveConfig(config)
                                    vpn.infoBanner = "✓ Đã áp Preset: \(preset.title)"
                                }) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(preset.title)
                                            .font(.system(size: 12, weight: .bold))
                                            .foregroundColor(.white)
                                        Text(preset.subtitle)
                                            .font(.system(size: 9.5))
                                            .foregroundColor(AppTheme.textSub)
                                            .lineLimit(2)
                                            .multilineTextAlignment(.leading)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(9)
                                    .background(AppTheme.pillDark)
                                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(AppTheme.borderDark, lineWidth: 1))
                                    .cornerRadius(10)
                                }
                            }
                        }
                    }
                    .padding(14)
                    .background(AppTheme.cardDark)
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppTheme.borderDark, lineWidth: 1))
                    .cornerRadius(14)

                    // 0B. Cloudflare WARP 1-Tap & Batch Sub Optimizer (v5.7)
                    VStack(alignment: .leading, spacing: 10) {
                        Text("☁️ CLOUDFLARE WARP 1 CHẠM & TỐI ƯU TOÀN BỘ SUB (v5.7)")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(AppTheme.emerald)

                        Button(action: {
                            vpn.generateWarpProfile { prof in
                                onAddProfile(prof)
                            }
                        }) {
                            Text(vpn.isGeneratingWarp ? "⏳ Đang tạo WARP WireGuard..." : "☁️ Tạo profile Cloudflare WARP miễn phí (1 chạm)")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 38)
                                .background(AppTheme.primaryBlue)
                                .cornerRadius(9)
                        }
                        .disabled(vpn.isGeneratingWarp)

                        Divider().background(AppTheme.borderDark)

                        Toggle("Tự gắn IP sạch Cloudflare cho node WS/TLS chậm (>300ms)", isOn: $optimizeWithCleanIp)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundColor(.white)

                        Button(action: {
                            vpn.optimizeSubscriptionProfiles(profiles, applyCleanIpToSlowWs: optimizeWithCleanIp) { updated, _ in
                                onReplaceProfiles(updated)
                            }
                        }) {
                            Text(vpn.isOptimizingSub ? "⏳ Đang ping & tối ưu Sub..." : "⚡ Tối ưu toàn bộ Sub (Ping + Xóa chết)")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 38)
                                .background(AppTheme.emerald)
                                .cornerRadius(9)
                        }
                        .disabled(vpn.isOptimizingSub || profiles.isEmpty)
                    }
                    .padding(14)
                    .background(AppTheme.cardDark)
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppTheme.borderDark, lineWidth: 1))
                    .cornerRadius(14)

                    // 0C. Proxy Chain (2-Hop) & Multi-Node Service Routing (v5.7)
                    VStack(alignment: .leading, spacing: 10) {
                        Text("🔗 BẮC CẦU 2 TẦNG (PROXY CHAIN) & ĐỊNH TUYẾN ĐA NODE (v5.7)")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(AppTheme.cyanAccent)

                        Toggle("Bật Bắc cầu 2 tầng (Entry → Exit Node)", isOn: $config.chainEnabled)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundColor(.white)
                            .onChange(of: config.chainEnabled) { _ in SharedStore.saveConfig(config) }

                        if config.chainEnabled {
                            nodePickerMenu(title: "Node trung gian (Entry):", selectedId: $config.chainEntryProfileId)
                            Text("Lưu lượng đi qua Node trung gian (Entry) trước khi tới Node chính (Exit) bằng Xray proxySettings.")
                                .font(.system(size: 10.5))
                                .foregroundColor(AppTheme.textSub)
                        }

                        Divider().background(AppTheme.borderDark)

                        Toggle("Định tuyến đa node theo dịch vụ (AI / Media / Mạng XH)", isOn: $config.serviceRoutingEnabled)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundColor(.white)
                            .onChange(of: config.serviceRoutingEnabled) { _ in SharedStore.saveConfig(config) }

                        if config.serviceRoutingEnabled {
                            nodePickerMenu(title: "🤖 AI (ChatGPT/Claude/Gemini):", selectedId: $config.serviceAiProfileId)
                            nodePickerMenu(title: "🎬 Media (YouTube/TikTok/Netflix):", selectedId: $config.serviceMediaProfileId)
                            nodePickerMenu(title: "💬 XH (Telegram/Discord/FB/X):", selectedId: $config.serviceSocialProfileId)
                        }
                    }
                    .padding(14)
                    .background(AppTheme.cardDark)
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppTheme.borderDark, lineWidth: 1))
                    .cornerRadius(14)

                    // 0D. Live Traffic / Domain Inspector (v5.7)
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("🔎 GIÁM SÁT TÊN MIỀN TRỰC TIẾP (TRAFFIC INSPECTOR)")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(AppTheme.emerald)
                            Spacer()
                            Button("Làm mới") { vpn.refreshTrafficRecords() }
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(AppTheme.cyanAccent)
                            Button("Xóa") { vpn.clearTrafficRecords() }
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(.red)
                                .padding(.leading, 6)
                        }

                        Toggle("Ghi nhận tên miền đang kết nối (Xray Access Log)", isOn: $config.enableTrafficInspector)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundColor(.white)
                            .onChange(of: config.enableTrafficInspector) { _ in SharedStore.saveConfig(config) }

                        if vpn.trafficRecords.isEmpty {
                            Text(config.enableTrafficInspector ? "Bật kết nối VPN rồi bấm Làm mới để xem tên miền đi qua Proxy / Direct / Block." : "Bật công tắc trên và kết nối lại VPN để theo dõi & chặn/cho phép tên miền 1 chạm.")
                                .font(.system(size: 11))
                                .foregroundColor(AppTheme.textSub)
                        } else {
                            ForEach(vpn.trafficRecords.prefix(20)) { rec in
                                let badgeColor: Color = rec.outboundTag == "block" ? .red : (rec.outboundTag == "direct" ? AppTheme.emerald : AppTheme.primaryBlue)
                                VStack(alignment: .leading, spacing: 5) {
                                    HStack(spacing: 6) {
                                        Text(rec.outboundTag.uppercased())
                                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                            .foregroundColor(.white)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(badgeColor)
                                            .cornerRadius(4)
                                        Text("\(rec.host)\(rec.port.isEmpty ? "" : ":\(rec.port)")")
                                            .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                                            .foregroundColor(.white)
                                            .lineLimit(1)
                                        Spacer()
                                        Text(rec.time)
                                            .font(.system(size: 9.5, design: .monospaced))
                                            .foregroundColor(AppTheme.textSub)
                                    }
                                    HStack(spacing: 6) {
                                        Button("✓ Allow") { addInspectorRule(rec.host, to: "allow") }
                                            .font(.system(size: 10, weight: .bold))
                                            .foregroundColor(AppTheme.emerald)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 4)
                                            .background(AppTheme.bgDark)
                                            .cornerRadius(6)
                                        Button("→ Direct") { addInspectorRule(rec.host, to: "direct") }
                                            .font(.system(size: 10, weight: .bold))
                                            .foregroundColor(AppTheme.cyanAccent)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 4)
                                            .background(AppTheme.bgDark)
                                            .cornerRadius(6)
                                        Button("✕ Block") { addInspectorRule(rec.host, to: "block") }
                                            .font(.system(size: 10, weight: .bold))
                                            .foregroundColor(.red)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 4)
                                            .background(AppTheme.bgDark)
                                            .cornerRadius(6)
                                        Spacer()
                                    }
                                }
                                .padding(8)
                                .background(AppTheme.pillDark)
                                .cornerRadius(8)
                            }
                        }
                    }
                    .padding(14)
                    .background(AppTheme.cardDark)
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppTheme.borderDark, lineWidth: 1))
                    .cornerRadius(14)

                    // 1. Smart Routing Mode Card
                    VStack(alignment: .leading, spacing: 10) {
                        Text("CHẾ ĐỘ ĐỊNH TUYẾN (SPLIT TUNNELING)")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(AppTheme.textSub)

                        ForEach(RoutingMode.allCases) { mode in
                            let selected = (config.routingMode == mode)
                            Button(action: {
                                config.routingMode = mode
                                SharedStore.saveConfig(config)
                            }) {
                                HStack(spacing: 10) {
                                    Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                                        .font(.system(size: 16, weight: .bold))
                                        .foregroundColor(selected ? AppTheme.emerald : AppTheme.textSub)

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(mode.shortLabel)
                                            .font(.system(size: 14, weight: .bold))
                                            .foregroundColor(.white)
                                        Text(mode.detailLabel)
                                            .font(.system(size: 11))
                                            .foregroundColor(AppTheme.textSub)
                                            .multilineTextAlignment(.leading)
                                    }
                                    Spacer()
                                }
                                .padding(10)
                                .background(AppTheme.pillDark)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10)
                                        .stroke(selected ? AppTheme.emerald : AppTheme.borderDark, lineWidth: 1.2)
                                )
                                .cornerRadius(10)
                            }
                        }

                        Text("✓ Chế độ Bỏ qua VN v5.5 đã tích hợp sẵn 1.274 dải CIDR IP Việt Nam (VNNIC/APNIC ~19 KB, siêu nhẹ RAM) + tên miền .vn, Ngân hàng, Zalo, Game VN đi thẳng 100%.")
                            .font(.system(size: 10.5))
                            .foregroundColor(AppTheme.emerald)
                    }
                    .padding(14)
                    .background(AppTheme.cardDark)
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppTheme.borderDark, lineWidth: 1))
                    .cornerRadius(14)

                    // 2. Magic V2Ray Style: Spoof SNI Card
                    VStack(alignment: .leading, spacing: 11) {
                        Text("SNI GIẢ (SPOOF SNI — KIỂU MAGIC V2RAY)")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(AppTheme.cyanAccent)

                        VStack(alignment: .leading, spacing: 3) {
                            Toggle("Tự động Spoof SNI", isOn: $config.autoSpoofSni)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(.white)
                                .onChange(of: config.autoSpoofSni) { _ in SharedStore.saveConfig(config) }
                            Text("Node TLS kết nối tới tên miền khác với SNI sẽ tự dùng tên miền đó làm SNI mồi và giữ xác minh cert gốc.")
                                .font(.system(size: 11))
                                .foregroundColor(AppTheme.textSub)
                        }

                        Divider().background(AppTheme.borderDark)

                        Toggle("SNI giả tùy chỉnh (Spoof SNI / Bug Host 4G)", isOn: $config.enableSpoofSni)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(.white)
                            .onChange(of: config.enableSpoofSni) { enabled in
                                if enabled && config.spoofSni.trimmingCharacters(in: .whitespaces).isEmpty {
                                    if !NetworkDiagnostics.isRawIPAddress(config.host) && config.host.contains(".") {
                                        config.spoofSni = config.host
                                    } else {
                                        config.spoofSni = "www.speedtest.com"
                                    }
                                }
                                SharedStore.saveConfig(config)
                            }

                        if config.enableSpoofSni {
                            VStack(alignment: .leading, spacing: 9) {
                                Text("Tên miền giả (Spoof Domain):")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(AppTheme.textSub)

                                TextField("www.speedtest.com hoặc m.tiktok.com", text: $config.spoofSni)
                                    .keyboardType(.URL)
                                    .autocapitalization(.none)
                                    .disableAutocorrection(true)
                                    .padding(10)
                                    .background(AppTheme.pillDark)
                                    .cornerRadius(8)
                                    .foregroundColor(.white)
                                    .onChange(of: config.spoofSni) { _ in SharedStore.saveConfig(config) }

                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 6) {
                                        ForEach(spoofPresets, id: \.domain) { item in
                                            let active = (XrayBridge.cleanDomainInput(config.spoofSni) == item.domain)
                                            Button(action: {
                                                config.spoofSni = item.domain
                                                SharedStore.saveConfig(config)
                                            }) {
                                                Text(item.label)
                                                    .font(.system(size: 11, weight: .bold))
                                                    .foregroundColor(.white)
                                                    .padding(.horizontal, 10)
                                                    .padding(.vertical, 6)
                                                    .background(active ? AppTheme.primaryBlue : AppTheme.pillDark)
                                                    .cornerRadius(7)
                                            }
                                        }
                                    }
                                }

                                Text("Phương thức giả mạo trên iOS:")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(AppTheme.textSub)

                                ForEach(SpoofSniMode.allCases) { mode in
                                    let sel = (config.spoofMode == mode)
                                    Button(action: {
                                        config.spoofMode = mode
                                        SharedStore.saveConfig(config)
                                    }) {
                                        HStack(spacing: 8) {
                                            Image(systemName: sel ? "checkmark.circle.fill" : "circle")
                                                .font(.system(size: 14))
                                                .foregroundColor(sel ? AppTheme.emerald : AppTheme.textSub)
                                            Text(mode.displayName)
                                                .font(.system(size: 12, weight: .semibold))
                                                .foregroundColor(.white)
                                            Spacer()
                                        }
                                        .padding(9)
                                        .background(AppTheme.pillDark)
                                        .cornerRadius(8)
                                    }
                                }

                                Text("Xác minh chứng chỉ theo tên (verifyPeerCertByName, tùy chọn):")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(AppTheme.textSub)

                                TextField("Để trống = tự động theo tên miền cert gốc của node", text: $config.verifyPeerCertByName)
                                    .autocapitalization(.none)
                                    .disableAutocorrection(true)
                                    .padding(10)
                                    .background(AppTheme.pillDark)
                                    .cornerRadius(8)
                                    .foregroundColor(.white)
                                    .onChange(of: config.verifyPeerCertByName) { _ in SharedStore.saveConfig(config) }
                            }
                            .padding(.top, 2)
                        }

                        Text("Hỗ trợ tự nhận diện luôn các link xuất từ Magic V2Ray có gắn ?spoof=... hoặc ?fm=...")
                            .font(.system(size: 10))
                            .foregroundColor(AppTheme.textSub.opacity(0.85))
                    }
                    .padding(14)
                    .background(AppTheme.cardDark)
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppTheme.borderDark, lineWidth: 1))
                    .cornerRadius(14)

                    // 2B. 4G Bug Host & Cloudflare Clean IP Scanner Card (v5.5)
                    VStack(alignment: .leading, spacing: 10) {
                        Text("🔍 QUÉT BUG HOST 4G & IP SẠCH CLOUDFLARE (1 CHẠM)")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(AppTheme.emerald)

                        Text("Đo độ trễ TLS :443 thực tế ngay trên SIM/Wi-Fi hiện tại để tìm Bug Host nhanh nhất hoặc đổi sang IP sạch Cloudflare gần nhất (SGN/SIN/HKG):")
                            .font(.system(size: 11))
                            .foregroundColor(AppTheme.textSub)

                        HStack(spacing: 8) {
                            Button(action: { vpn.runBugHostScan() }) {
                                Text(vpn.isScanningBugHosts ? "⏳ Đang quét SNI..." : "🔍 Quét Bug Host 4G")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundColor(.white)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 36)
                                    .background(AppTheme.primaryBlue)
                                    .cornerRadius(9)
                            }
                            .disabled(vpn.isScanningBugHosts)

                            Button(action: { vpn.runCleanIpScan() }) {
                                Text(vpn.isScanningCleanIps ? "⏳ Đang quét CF..." : "⚡ Quét IP Sạch CF")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundColor(.white)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 36)
                                    .background(AppTheme.emerald)
                                    .cornerRadius(9)
                            }
                            .disabled(vpn.isScanningCleanIps)
                        }

                        if !vpn.bugHostResults.isEmpty {
                            Text("Kết quả Bug Host TLS :443 nhanh nhất:")
                                .font(.system(size: 10.5, weight: .bold))
                                .foregroundColor(AppTheme.cyanAccent)
                            ForEach(vpn.bugHostResults.prefix(6)) { item in
                                HStack(spacing: 6) {
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text("\(item.target) • \(item.latencyMs) ms")
                                            .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                                            .foregroundColor(.white)
                                        Text(item.tag)
                                            .font(.system(size: 10))
                                            .foregroundColor(AppTheme.textSub)
                                    }
                                    Spacer()
                                    Button(action: {
                                        config.enableSpoofSni = true
                                        config.spoofSni = item.target
                                        SharedStore.saveConfig(config)
                                        vpn.infoBanner = "✓ Đã đặt Spoof SNI chung: \(item.target)"
                                    }) {
                                        Text("Dùng SNI")
                                            .font(.system(size: 10, weight: .bold))
                                            .foregroundColor(.white)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 5)
                                            .background(AppTheme.primaryBlue)
                                            .cornerRadius(6)
                                    }
                                    Button(action: { onApplyNodeBugHost(item.target) }) {
                                        Text("Gắn Node")
                                            .font(.system(size: 10, weight: .bold))
                                            .foregroundColor(.white)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 5)
                                            .background(AppTheme.emerald)
                                            .cornerRadius(6)
                                    }
                                }
                                .padding(8)
                                .background(AppTheme.pillDark)
                                .cornerRadius(8)
                            }
                        }

                        if !vpn.cleanIpResults.isEmpty {
                            Text("Kết quả IP Sạch Cloudflare mở cổng 443 nhanh nhất:")
                                .font(.system(size: 10.5, weight: .bold))
                                .foregroundColor(AppTheme.emerald)
                            ForEach(vpn.cleanIpResults.prefix(6)) { item in
                                HStack(spacing: 6) {
                                    Text("\(item.target) [\(item.tag)] • \(item.latencyMs) ms")
                                        .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                                        .foregroundColor(.white)
                                    Spacer()
                                    Button(action: { onApplyCleanIp(item.target) }) {
                                        Text("Đổi IP Node")
                                            .font(.system(size: 10, weight: .bold))
                                            .foregroundColor(.white)
                                            .padding(.horizontal, 9)
                                            .padding(.vertical, 5)
                                            .background(AppTheme.emerald)
                                            .cornerRadius(6)
                                    }
                                }
                                .padding(8)
                                .background(AppTheme.pillDark)
                                .cornerRadius(8)
                            }
                        }
                    }
                    .padding(14)
                    .background(AppTheme.cardDark)
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppTheme.borderDark, lineWidth: 1))
                    .cornerRadius(14)

                    // 2C. Carrier Auto-Profile Card (v5.6)
                    VStack(alignment: .leading, spacing: 10) {
                        Text("📡 TỰ ĐỘNG NHẬN DIỆN NHÀ MẠNG (CARRIER AUTO-PROFILE)")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(AppTheme.cyanAccent)

                        Toggle("Tự nhận diện & gợi ý tối ưu theo nhà mạng", isOn: $config.carrierAutoProfile)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(.white)
                            .onChange(of: config.carrierAutoProfile) { _ in SharedStore.saveConfig(config) }

                        Text("Nhận diện Viettel, VNPT/VinaPhone, FPT, MobiFone, Vietnamobile, CMC từ IP công khai để gợi ý SNI, Bug Host và Clean IP tối ưu.")
                            .font(.system(size: 11))
                            .foregroundColor(AppTheme.textSub)

                        Button(action: { vpn.detectCurrentCarrier() }) {
                            Text("📡 Nhận diện nhà mạng ngay")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 36)
                                .background(AppTheme.primaryBlue)
                                .cornerRadius(9)
                        }

                        if let carrier = vpn.detectedCarrier {
                            VStack(alignment: .leading, spacing: 5) {
                                Text("Nhà mạng: \(carrier.carrierName)")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundColor(AppTheme.emerald)
                                Text("SNI gợi ý: \(carrier.recommendedSni)")
                                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                    .foregroundColor(.white)
                                Text("Bug Host: \(carrier.recommendedBugHosts.joined(separator: ", "))")
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(AppTheme.textSub)
                                Text("Clean IP: \(carrier.recommendedCleanIps.joined(separator: ", "))")
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(AppTheme.textSub)
                                Text("💡 \(carrier.tip)")
                                    .font(.system(size: 11))
                                    .foregroundColor(AppTheme.textSub)
                                Button(action: { vpn.applyCarrierSuggestion(onConfig: &config) }) {
                                    Text("⚡ Áp SNI + Anti-DPI theo nhà mạng")
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundColor(.white)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 36)
                                        .background(AppTheme.emerald)
                                        .cornerRadius(9)
                                }
                            }
                            .padding(10)
                            .background(AppTheme.pillDark)
                            .cornerRadius(9)
                        } else if !vpn.detectedCarrierRaw.isEmpty {
                            Text("Nhà mạng: \(vpn.detectedCarrierRaw)")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(.white)
                        }
                    }
                    .padding(14)
                    .background(AppTheme.cardDark)
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppTheme.borderDark, lineWidth: 1))
                    .cornerRadius(14)

                    // 3. Magic V2Ray Style: Firewall Fragment (Anti-DPI FinalMask TCP)
                    VStack(alignment: .leading, spacing: 11) {
                        Text("PHÂN MẢNH FIREWALL (CHỐNG DPI / CHẶN — FINALMASK)")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(AppTheme.emerald)

                        Toggle("Bật phân mảnh gói (Anti-DPI Fragment)", isOn: $config.enableTlsFragment)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(.white)
                            .onChange(of: config.enableTlsFragment) { _ in SharedStore.saveConfig(config) }

                        Toggle("Tự động vượt chặn DPI (Auto-DPI Bypass)", isOn: $config.autoDpiBypass)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(.white)
                            .onChange(of: config.autoDpiBypass) { _ in SharedStore.saveConfig(config) }
                        Text("Nếu kết nối được nhưng đường truyền bị chặn/đứt và chưa bật chống DPI, tự bật Fragment + Auto Spoof SNI một lần và kết nối lại.")
                            .font(.system(size: 10.5))
                            .foregroundColor(AppTheme.textSub)

                        if config.enableTlsFragment {
                            VStack(alignment: .leading, spacing: 9) {
                                Text("Đối tượng gói phân mảnh (Packets):")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(AppTheme.textSub)

                                HStack(spacing: 8) {
                                    ForEach(["tlshello", "1-3"], id: \.self) { pkt in
                                        let sel = (config.fragmentPackets == pkt)
                                        Button(action: {
                                            config.fragmentPackets = pkt
                                            SharedStore.saveConfig(config)
                                        }) {
                                            Text(pkt == "tlshello" ? "tlshello (Gói TLS SNI)" : "1-3 (Luồng TCP đầu)")
                                                .font(.system(size: 12, weight: .bold, design: .monospaced))
                                                .foregroundColor(.white)
                                                .frame(maxWidth: .infinity)
                                                .frame(height: 35)
                                                .background(sel ? AppTheme.emerald : AppTheme.pillDark)
                                                .cornerRadius(8)
                                        }
                                    }
                                }

                                Text("Độ dài phân mảnh (Length min-max, hỗ trợ nhiều bước):")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(AppTheme.textSub)

                                TextField("50-100", text: $config.fragmentLength)
                                    .autocapitalization(.none)
                                    .disableAutocorrection(true)
                                    .padding(10)
                                    .background(AppTheme.pillDark)
                                    .cornerRadius(8)
                                    .foregroundColor(.white)
                                    .onChange(of: config.fragmentLength) { _ in SharedStore.saveConfig(config) }

                                HStack(spacing: 6) {
                                    fragPresetChip("Magic Chuẩn", len: "50-100", delay: "10-20")
                                    fragPresetChip("Cắt sâu SNI", len: "1-3, 10-20, 50-100", delay: "10-20")
                                    fragPresetChip("Nhẹ / Nhanh", len: "100-200", delay: "5-10")
                                }

                                HStack(spacing: 10) {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text("Độ trễ (ms):")
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundColor(AppTheme.textSub)
                                        TextField("10-20", text: $config.fragmentInterval)
                                            .autocapitalization(.none)
                                            .disableAutocorrection(true)
                                            .padding(10)
                                            .background(AppTheme.pillDark)
                                            .cornerRadius(8)
                                            .foregroundColor(.white)
                                            .onChange(of: config.fragmentInterval) { _ in SharedStore.saveConfig(config) }
                                    }

                                    VStack(alignment: .leading, spacing: 4) {
                                        Text("Số mảnh tối đa:")
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundColor(AppTheme.textSub)
                                        TextField("Trống = tự do", text: $config.fragmentMaxSplit)
                                            .autocapitalization(.none)
                                            .disableAutocorrection(true)
                                            .padding(10)
                                            .background(AppTheme.pillDark)
                                            .cornerRadius(8)
                                            .foregroundColor(.white)
                                            .onChange(of: config.fragmentMaxSplit) { _ in SharedStore.saveConfig(config) }
                                    }
                                }
                            }
                        }
                    }
                    .padding(14)
                    .background(AppTheme.cardDark)
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppTheme.borderDark, lineWidth: 1))
                    .cornerRadius(14)

                    // 4. Multiplex (Mux / XUDP) & FinalMask UDP Noise Card (v5.5)
                    VStack(alignment: .leading, spacing: 11) {
                        Text("TĂNG TỐC MULTIPLEX (MUX/XUDP) & CHỐNG CHẶN UDP")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(AppTheme.cyanAccent)

                        Toggle("Gộp luồng Multiplex (Mux + XUDP Full-Cone NAT)", isOn: $config.enableMux)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(.white)
                            .onChange(of: config.enableMux) { _ in SharedStore.saveConfig(config) }

                        if config.enableMux {
                            HStack(spacing: 8) {
                                ForEach([4, 8, 16], id: \.self) { conc in
                                    Button(action: {
                                        config.muxConcurrency = conc
                                        SharedStore.saveConfig(config)
                                    }) {
                                        Text("\(conc) luồng")
                                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                                            .foregroundColor(.white)
                                            .frame(maxWidth: .infinity)
                                            .frame(height: 32)
                                            .background(config.muxConcurrency == conc ? AppTheme.primaryBlue : AppTheme.pillDark)
                                            .cornerRadius(7)
                                    }
                                }
                            }
                            Text("Giảm độ trễ mở trang mới & ổn định cổng NAT UDP cho game/gọi thoại. Tự động giữ an toàn cho VLESS Vision.")
                                .font(.system(size: 10.5))
                                .foregroundColor(AppTheme.textSub)
                        }

                        Divider().background(AppTheme.borderDark)

                        Toggle("Bật gói mồi UDP Noise (Chống bóp QUIC / HY2 / WG)", isOn: $config.enableUdpNoise)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(.white)
                            .onChange(of: config.enableUdpNoise) { _ in SharedStore.saveConfig(config) }

                        if config.enableUdpNoise {
                            HStack(spacing: 6) {
                                ForEach([("Nhẹ (16-64)", "16-64"), ("Chuẩn (32-128)", "32-128"), ("Mạnh (64-256)", "64-256")], id: \.1) { (lbl, val) in
                                    Button(action: {
                                        config.udpNoiseLength = val
                                        SharedStore.saveConfig(config)
                                    }) {
                                        Text(lbl)
                                            .font(.system(size: 10.5, weight: .bold))
                                            .foregroundColor(.white)
                                            .frame(maxWidth: .infinity)
                                            .frame(height: 32)
                                            .background(config.udpNoiseLength == val ? AppTheme.emerald : AppTheme.pillDark)
                                            .cornerRadius(7)
                                    }
                                }
                            }
                        }
                    }
                    .padding(14)
                    .background(AppTheme.cardDark)
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppTheme.borderDark, lineWidth: 1))
                    .cornerRadius(14)

                    // 4B. Smart Wi-Fi / 4G Auto-VPN Card (v5.5)
                    VStack(alignment: .leading, spacing: 10) {
                        Text("📶 TỰ ĐỘNG BẬT / TẮT VPN THEO WI-FI & 4G")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(AppTheme.emerald)

                        ForEach(SmartAutoVpnMode.allCases) { mode in
                            let sel = (config.smartAutoVpnMode == mode)
                            Button(action: {
                                config.smartAutoVpnMode = mode
                                SharedStore.saveConfig(config)
                            }) {
                                HStack(spacing: 8) {
                                    Image(systemName: sel ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 14))
                                        .foregroundColor(sel ? AppTheme.emerald : AppTheme.textSub)
                                    Text(mode.displayName)
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundColor(.white)
                                        .multilineTextAlignment(.leading)
                                    Spacer()
                                }
                                .padding(9)
                                .background(AppTheme.pillDark)
                                .cornerRadius(8)
                            }
                        }

                        if config.smartAutoVpnMode == .exceptTrustedWifi {
                            Text("Tên các Wi-Fi tin cậy không cần bật VPN (phân cách bằng dấu phẩy):")
                                .font(.system(size: 11))
                                .foregroundColor(AppTheme.textSub)
                            TextField("vd: Wifi_Nha, VanPhong_5G", text: $config.trustedWifiSsids)
                                .autocapitalization(.none)
                                .disableAutocorrection(true)
                                .padding(10)
                                .background(AppTheme.pillDark)
                                .cornerRadius(8)
                                .foregroundColor(.white)
                                .onChange(of: config.trustedWifiSsids) { _ in SharedStore.saveConfig(config) }
                        }

                        Divider().background(AppTheme.borderDark)

                        Text("Tự động bật VPN khi vào các Wi-Fi chỉ định (SSID, phân cách bằng dấu phẩy):")
                            .font(.system(size: 11))
                            .foregroundColor(AppTheme.textSub)
                        TextField("vd: Nha_Cap, Quan_5G", text: $config.wifiAutoOnSsids)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                            .padding(10)
                            .background(AppTheme.pillDark)
                            .cornerRadius(8)
                            .foregroundColor(.white)
                            .onChange(of: config.wifiAutoOnSsids) { _ in SharedStore.saveConfig(config) }
                    }
                    .padding(14)
                    .background(AppTheme.cardDark)
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppTheme.borderDark, lineWidth: 1))
                    .cornerRadius(14)

                    // 4C. Tunnel Options
                    VStack(alignment: .leading, spacing: 12) {
                        Text("CHẾ ĐỘ ĐƯỜNG HẦM (TUNNEL)")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(AppTheme.textSub)

                        Toggle("Chuyển tiếp UDP (Game / DNS / QUIC)", isOn: $config.enableUdp)
                            .font(.system(size: 14))
                            .foregroundColor(.white)
                            .onChange(of: config.enableUdp) { _ in SharedStore.saveConfig(config) }

                        Toggle("Bỏ qua mạng LAN nội bộ (Chống loop Hotspot)", isOn: $config.bypassLan)
                            .font(.system(size: 14))
                            .foregroundColor(.white)
                            .onChange(of: config.bypassLan) { _ in SharedStore.saveConfig(config) }

                        Toggle("🎮 Chế độ Gaming (TCP Keep-Alive nhanh, giảm ping)", isOn: $config.gamingMode)
                            .font(.system(size: 14))
                            .foregroundColor(.white)
                            .onChange(of: config.gamingMode) { _ in SharedStore.saveConfig(config) }

                        Toggle("🌙 Tiết kiệm pin / Ngủ thông minh (Smart Sleep)", isOn: $config.smartSleep)
                            .font(.system(size: 14))
                            .foregroundColor(.white)
                            .onChange(of: config.smartSleep) { _ in SharedStore.saveConfig(config) }

                        Toggle("Tự đổi sang máy chủ dự phòng khi mất mạng (Auto-Failover)", isOn: $config.autoFailover)
                            .font(.system(size: 14))
                            .foregroundColor(.white)
                            .onChange(of: config.autoFailover) { _ in SharedStore.saveConfig(config) }

                        Toggle("⚡ Tự chuyển node nhanh hơn khi Ping > 400ms (Smart Latency)", isOn: $config.smartLatencySwitch)
                            .font(.system(size: 14))
                            .foregroundColor(.white)
                            .onChange(of: config.smartLatencySwitch) { _ in SharedStore.saveConfig(config) }
                    }
                    .padding(14)
                    .background(AppTheme.cardDark)
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppTheme.borderDark, lineWidth: 1))
                    .cornerRadius(14)

                    // 5. Custom Blocked Domains & AdBlock Levels (v5.6)
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("TÊN MIỀN / IP CIDR / TỪ KHÓA TỰ CHẶN (BLOCKLIST)")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(AppTheme.textSub)
                            Spacer()
                            Button(action: appendBlockIosOtaDomains) {
                                Text("+ Chặn cập nhật iOS")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundColor(AppTheme.amber)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(AppTheme.pillDark)
                                    .cornerRadius(6)
                            }
                        }

                        Text("Mức chặn quảng cáo & tracker tự động:")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(AppTheme.textSub)

                        HStack(spacing: 6) {
                            ForEach(AdBlockLevel.allCases) { level in
                                let sel = (config.adBlockLevel == level)
                                Button(action: {
                                    config.adBlockLevel = level
                                    config.blockAds = (level != .off)
                                    SharedStore.saveConfig(config)
                                }) {
                                    Text(level.shortLabel)
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundColor(.white)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 32)
                                        .background(sel ? AppTheme.emerald : AppTheme.pillDark)
                                        .cornerRadius(7)
                                }
                            }
                        }
                        Text(config.adBlockLevel.detailLabel)
                            .font(.system(size: 10.5))
                            .foregroundColor(AppTheme.textSub)

                        TextField("domain, IP/CIDR (1.2.3.0/24), keyword:ads, *banner*", text: $config.blockedDomains)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                            .padding(10)
                            .background(AppTheme.pillDark)
                            .cornerRadius(8)
                            .foregroundColor(.white)
                            .onChange(of: config.blockedDomains) { _ in SharedStore.saveConfig(config) }

                        Divider().background(AppTheme.borderDark)

                        Text("Danh sách cho phép (Allowlist — luôn đi thẳng, ưu tiên trước chặn):")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(AppTheme.textSub)
                        TextField("vd: zalo.me, momo.vn, *.vietcombank.com.vn", text: $config.allowDomains)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                            .padding(10)
                            .background(AppTheme.pillDark)
                            .cornerRadius(8)
                            .foregroundColor(.white)
                            .onChange(of: config.allowDomains) { _ in SharedStore.saveConfig(config) }

                        Divider().background(AppTheme.borderDark)

                        Text("Nhập Hosts/AdGuard Blocklist từ URL (tối đa 8000 tên miền):")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(AppTheme.textSub)
                        HStack(spacing: 8) {
                            TextField("https://.../hosts.txt", text: $blocklistURL)
                                .keyboardType(.URL)
                                .autocapitalization(.none)
                                .disableAutocorrection(true)
                                .padding(10)
                                .background(AppTheme.pillDark)
                                .cornerRadius(8)
                                .foregroundColor(.white)
                            Button(action: { vpn.downloadBlocklist(url: blocklistURL) }) {
                                Text(vpn.isDownloadingBlocklist ? "⏳" : "Tải")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundColor(.white)
                                    .frame(width: 58, height: 38)
                                    .background(AppTheme.primaryBlue)
                                    .cornerRadius(8)
                            }
                            .disabled(vpn.isDownloadingBlocklist || blocklistURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                        let customCount = SharedStore.customBlocklistRuleCount()
                        if customCount > 0 || !vpn.blocklistImportStatus.isEmpty {
                            HStack {
                                Text(vpn.blocklistImportStatus.isEmpty ? "Đang dùng \(customCount) tên miền từ URL" : vpn.blocklistImportStatus)
                                    .font(.system(size: 11))
                                    .foregroundColor(AppTheme.cyanAccent)
                                Spacer()
                                if customCount > 0 {
                                    Button("Xóa") {
                                        SharedStore.saveCustomBlocklist("")
                                        vpn.blocklistImportStatus = "Đã xóa danh sách chặn nhập từ URL"
                                    }
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundColor(.red)
                                }
                            }
                        }
                    }
                    .padding(14)
                    .background(AppTheme.cardDark)
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppTheme.borderDark, lineWidth: 1))
                    .cornerRadius(14)

                    // 6. DNS Card
                    VStack(alignment: .leading, spacing: 10) {
                        Text("MÁY CHỦ DNS (Xray tự động bọc DoH qua proxy)")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(AppTheme.textSub)

                        TextField("1.1.1.1, 8.8.8.8", text: $config.dnsServer)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                            .padding(10)
                            .background(AppTheme.pillDark)
                            .cornerRadius(8)
                            .foregroundColor(.white)
                            .onChange(of: config.dnsServer) { _ in SharedStore.saveConfig(config) }

                        HStack(spacing: 8) {
                            dnsChip("Cloudflare", "1.1.1.1, 1.0.0.1")
                            dnsChip("Google", "8.8.8.8, 8.8.4.4")
                            dnsChip("Quad9", "9.9.9.9")
                        }

                        Divider().background(AppTheme.borderDark)

                        Text("Chế độ mã hóa DNS (DNS Privacy):")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(AppTheme.textSub)
                        VStack(spacing: 6) {
                            ForEach(DnsPrivacyMode.allCases) { mode in
                                let sel = (config.dnsPrivacyMode == mode)
                                Button(action: {
                                    config.dnsPrivacyMode = mode
                                    SharedStore.saveConfig(config)
                                }) {
                                    HStack(spacing: 8) {
                                        Image(systemName: sel ? "checkmark.circle.fill" : "circle")
                                            .font(.system(size: 13))
                                            .foregroundColor(sel ? AppTheme.emerald : AppTheme.textSub)
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(mode.shortLabel)
                                                .font(.system(size: 12, weight: .semibold))
                                                .foregroundColor(.white)
                                            Text(mode.detailLabel)
                                                .font(.system(size: 10))
                                                .foregroundColor(AppTheme.textSub)
                                                .multilineTextAlignment(.leading)
                                        }
                                        Spacer()
                                    }
                                    .padding(8)
                                    .background(AppTheme.pillDark)
                                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(sel ? AppTheme.emerald : AppTheme.borderDark, lineWidth: 1))
                                    .cornerRadius(8)
                                }
                            }
                        }

                        Toggle("FakeDNS (tránh rò rỉ DNS, tự hồi phục nếu lỗi)", isOn: $config.enableFakeDns)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(.white)
                            .onChange(of: config.enableFakeDns) { _ in SharedStore.saveConfig(config) }
                    }
                    .padding(14)
                    .background(AppTheme.cardDark)
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppTheme.borderDark, lineWidth: 1))
                    .cornerRadius(14)

                    // 7. MTU Card
                    VStack(alignment: .leading, spacing: 10) {
                        Text("KÍCH THƯỚC GÓI MTU (MẶC ĐỊNH: 1500)")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(AppTheme.textSub)

                        HStack(spacing: 8) {
                            ForEach([1280, 1350, 1400, 1500], id: \.self) { val in
                                Button(action: {
                                    config.mtu = val
                                    SharedStore.saveConfig(config)
                                }) {
                                    Text("\(String(val))")
                                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                                        .foregroundColor(.white)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 36)
                                        .background(config.mtu == val ? AppTheme.primaryBlue : AppTheme.pillDark)
                                        .cornerRadius(8)
                                }
                            }
                        }

                        Button(action: { vpn.probeMtu() }) {
                            Text(vpn.isProbingMtu ? "⏳ Đang dò MTU đường truyền..." : "📡 Dò MTU tự động (Path MTU)")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 36)
                                .background(AppTheme.emerald)
                                .cornerRadius(9)
                        }
                        .disabled(vpn.isProbingMtu)

                        if let mtuRes = vpn.mtuProbeResult {
                            HStack(spacing: 8) {
                                Text("MTU phát hiện: \(mtuRes.detected) → TUN khuyến nghị: \(mtuRes.recommended)")
                                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                    .foregroundColor(AppTheme.cyanAccent)
                                Spacer()
                                Button(action: {
                                    config.mtu = mtuRes.recommended
                                    SharedStore.saveConfig(config)
                                    vpn.infoBanner = "✓ Đã áp MTU \(mtuRes.recommended)"
                                }) {
                                    Text("Áp dụng")
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundColor(.white)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 5)
                                        .background(AppTheme.primaryBlue)
                                        .cornerRadius(6)
                                }
                            }
                            .padding(8)
                            .background(AppTheme.pillDark)
                            .cornerRadius(8)
                        }
                    }
                    .padding(14)
                    .background(AppTheme.cardDark)
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppTheme.borderDark, lineWidth: 1))
                    .cornerRadius(14)

                    // 8. Custom Bypass Domains / CIDRs / Keywords
                    VStack(alignment: .leading, spacing: 8) {
                        Text("ĐI THẲNG TÙY CHỈNH (TÊN MIỀN • IP/CIDR • KEYWORD)")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(AppTheme.textSub)

                        TextField("captive.apple.com, 103.28.0.0/16, keyword:bank", text: $config.bypassDomains)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                            .padding(10)
                            .background(AppTheme.pillDark)
                            .cornerRadius(8)
                            .foregroundColor(.white)
                            .onChange(of: config.bypassDomains) { _ in SharedStore.saveConfig(config) }
                    }
                    .padding(14)
                    .background(AppTheme.cardDark)
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppTheme.borderDark, lineWidth: 1))
                    .cornerRadius(14)

                    Button(action: { vpn.resetConnections() }) {
                        Text("♻️ Xóa cache DNS & Reset kết nối")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(AppTheme.cyanAccent)
                            .frame(maxWidth: .infinity)
                            .frame(height: 42)
                            .background(AppTheme.pillDark)
                            .cornerRadius(11)
                    }
                    .disabled(vpn.status != .connected)
                }
                .padding(14)
            }
        }
    }

    private func fragPresetChip(_ label: String, len: String, delay: String) -> some View {
        let active = (config.fragmentLength == len)
        return Button(action: {
            config.fragmentLength = len
            config.fragmentInterval = delay
            SharedStore.saveConfig(config)
        }) {
            Text(label)
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 32)
                .background(active ? AppTheme.emerald : AppTheme.pillDark)
                .cornerRadius(7)
        }
    }

    private func appendBlockIosOtaDomains() {
        let otaDomains = ["mesu.apple.com", "gdmf.apple.com", "updates-http.cdn-apple.com"]
        var existing = config.blockedDomains
            .components(separatedBy: CharacterSet(charactersIn: ",;\n"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        for d in otaDomains where !existing.contains(d) {
            existing.append(d)
        }
        config.blockedDomains = existing.joined(separator: ", ")
        SharedStore.saveConfig(config)
    }

    private func dnsChip(_ label: String, _ servers: String) -> some View {
        Button(action: {
            config.dnsServer = servers
            SharedStore.saveConfig(config)
        }) {
            Text(label)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 34)
                .background(config.dnsServer == servers ? AppTheme.primaryBlue : AppTheme.pillDark)
                .cornerRadius(8)
        }
    }
}

// MARK: - TAB 3: SETTINGS, BACKUP, SHORTCUTS & LOGS

private struct SettingsTabView: View {
    @ObservedObject var vpn: VPNManager
    @ObservedObject var updater: UpdateChecker
    @ObservedObject var appLock: AppLockManager
    @Binding var config: ProxyConfigModel
    let subGroups: [SubscriptionGroup]
    let xrayVersionText: String
    let onExportBackupFile: () -> Void
    let onImportBackupFile: () -> Void
    let onCopyBackupClipboard: () -> Void
    let onPasteBackupClipboard: () -> Void
    let onResetLifetime: () -> Void
    let onResetConnections: () -> Void
    @State private var pinInput: String = ""
    @State private var pinMessage: String = ""
    @State private var themeMode: AppThemeMode = SharedStore.appThemeMode
    @State private var backupPassword: String = ""

    private func minuteToDate(_ minute: Int) -> Date {
        let m = max(0, min(1439, minute))
        let cal = Calendar.current
        return cal.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: Date()) ?? Date()
    }

    private func dateToMinute(_ date: Date) -> Int {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    private func minuteLabel(_ minute: Int) -> String {
        String(format: "%02d:%02d", minute / 60, minute % 60)
    }

    private func diagRow(_ title: String, _ value: String, color: Color) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(AppTheme.textSub)
                .frame(width: 110, alignment: .leading)
            Text(value)
                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                .foregroundColor(color)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var groupsWithQuota: [SubscriptionGroup] {
        subGroups.filter { $0.quota != nil }
    }

    private let shortcutSchemes: [(title: String, url: String)] = [
        ("Bật VPN ngay", "proxyan://connect"),
        ("Tự chọn node nhanh nhất & nối", "proxyan://fast"),
        ("Ngắt kết nối VPN", "proxyan://disconnect"),
        ("Đảo Bật / Tắt VPN", "proxyan://toggle")
    ]

    private let magicSpoofPresets: [(label: String, domain: String)] = [
        ("Speedtest", "www.speedtest.com"),
        ("TikTok", "m.tiktok.com"),
        ("YouTube", "m.youtube.com"),
        ("Zalo", "zalo.me"),
        ("Liên Quân", "dl.kgvn.garenanow.com"),
        ("Facebook", "m.facebook.com")
    ]

    private var magicDpiSummary: String {
        var parts: [String] = []
        if config.enableSpoofSni && !config.spoofSni.trimmingCharacters(in: .whitespaces).isEmpty {
            parts.append("SNI giả: \(config.spoofSni)")
        } else if config.autoSpoofSni {
            parts.append("Tự động Spoof SNI")
        }
        if config.enableTlsFragment {
            parts.append("Fragment: \(config.fragmentPackets) (\(config.fragmentLength))")
        }
        return parts.isEmpty ? "Đang tắt" : parts.joined(separator: " • ")
    }

    private func settingsFragChip(_ label: String, len: String, delay: String) -> some View {
        let active = (config.fragmentLength == len)
        return Button(action: {
            config.fragmentLength = len
            config.fragmentInterval = delay
            SharedStore.saveConfig(config)
        }) {
            Text(label)
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(.white)
                .padding(.horizontal, 9)
                .padding(.vertical, 7)
                .frame(maxWidth: .infinity)
                .background(active ? AppTheme.emerald : AppTheme.pillDark)
                .cornerRadius(7)
        }
    }

    var body: some View {
        ZStack {
            AppTheme.bgDark.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Cài đặt & Sao lưu")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundColor(.white)

                    VStack(alignment: .leading, spacing: 12) {
                        Text("ỨNG DỤNG")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(AppTheme.textSub)

                        Toggle("Tự giữ kết nối khi khóa máy (On-Demand)", isOn: $config.onDemandKeepAlive)
                            .font(.system(size: 14))
                            .foregroundColor(.white)
                            .onChange(of: config.onDemandKeepAlive) { _ in SharedStore.saveConfig(config) }

                        Toggle("Tự kiểm tra IP sau khi kết nối", isOn: $vpn.autoCheckIpOnConnect)
                            .font(.system(size: 14))
                            .foregroundColor(.white)

                        Toggle("Tự làm mới ngầm gói Sub sau mỗi 12 giờ", isOn: $config.autoRefreshSubsOnLaunch)
                            .font(.system(size: 14))
                            .foregroundColor(.white)
                            .onChange(of: config.autoRefreshSubsOnLaunch) { _ in SharedStore.saveConfig(config) }

                        Toggle("Tự đổi sang máy chủ dự phòng khi server chết (Auto-Failover)", isOn: $config.autoFailover)
                            .font(.system(size: 14))
                            .foregroundColor(.white)
                            .onChange(of: config.autoFailover) { _ in SharedStore.saveConfig(config) }

                        Toggle("⚡ Tự chuyển node nhanh hơn khi Ping > 400ms (Smart Latency)", isOn: $config.smartLatencySwitch)
                            .font(.system(size: 14))
                            .foregroundColor(.white)
                            .onChange(of: config.smartLatencySwitch) { _ in SharedStore.saveConfig(config) }
                    }
                    .padding(14)
                    .background(AppTheme.cardDark)
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppTheme.borderDark, lineWidth: 1))
                    .cornerRadius(14)

                    // App Lock & Log Privacy Card (v5.6)
                    // Theme Selector Card (v6.1)
                    VStack(alignment: .leading, spacing: 10) {
                        Text("🎨 GIAO DIỆN (THEME — v6.1)")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(AppTheme.cyanAccent)
                        HStack(spacing: 8) {
                            ForEach(AppThemeMode.allCases) { mode in
                                Button(action: {
                                    themeMode = mode
                                    SharedStore.appThemeMode = mode
                                    vpn.infoBanner = "✓ Đã chuyển giao diện: \(mode.displayName)"
                                }) {
                                    Text(mode.displayName)
                                        .font(.system(size: 11.5, weight: .bold))
                                        .foregroundColor(.white)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 36)
                                        .background(themeMode == mode ? AppTheme.emerald : AppTheme.pillDark)
                                        .cornerRadius(9)
                                }
                            }
                        }
                    }
                    .padding(14)
                    .background(AppTheme.cardDark)
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppTheme.borderDark, lineWidth: 1))
                    .cornerRadius(14)

                    // App Lock & Log Privacy Card (v5.6)
                    VStack(alignment: .leading, spacing: 10) {
                        Text("🔒 KHÓA ỨNG DỤNG & BẢO MẬT NHẬT KÝ (v5.6)")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(AppTheme.cyanAccent)

                        if appLock.enabled {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Đã bật khóa \(appLock.biometricEnabled ? "(PIN + \(appLock.biometricTypeName))" : "(PIN 4 số)")")
                                        .font(.system(size: 13, weight: .bold))
                                        .foregroundColor(AppTheme.emerald)
                                    Text("Tự khóa khi rời app / khóa máy.")
                                        .font(.system(size: 11))
                                        .foregroundColor(AppTheme.textSub)
                                }
                                Spacer()
                                Button("Khóa ngay") {
                                    appLock.lockIfNeeded()
                                    vpn.infoBanner = "🔒 Đã khóa ứng dụng"
                                }
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(AppTheme.pillDark)
                                .cornerRadius(7)
                            }

                            if appLock.biometricAvailable {
                                Toggle("Mở khóa bằng \(appLock.biometricTypeName)", isOn: Binding(
                                    get: { appLock.biometricEnabled },
                                    set: { appLock.setBiometricEnabled($0) }
                                ))
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(.white)
                            }

                            Button("Tắt khóa ứng dụng (xóa PIN)") {
                                appLock.disableLock()
                                pinInput = ""
                                pinMessage = "Đã tắt khóa ứng dụng."
                            }
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(.red)
                        } else {
                            Text("Nhập mã PIN 4 số để bật khóa ứng dụng:")
                                .font(.system(size: 12))
                                .foregroundColor(AppTheme.textSub)
                            HStack(spacing: 8) {
                                SecureField("PIN 4 chữ số", text: $pinInput)
                                    .keyboardType(.numberPad)
                                    .padding(10)
                                    .background(AppTheme.pillDark)
                                    .cornerRadius(8)
                                    .foregroundColor(.white)
                                    .onChange(of: pinInput) { val in
                                        let digits = String(val.filter { $0.isNumber }.prefix(4))
                                        if digits != val { pinInput = digits }
                                    }
                                Button("Bật khóa") {
                                    if appLock.setPin(pinInput, enableBiometric: appLock.biometricAvailable) {
                                        pinInput = ""
                                        pinMessage = "✓ Đã bật khóa ứng dụng bằng PIN 4 số."
                                    }
                                }
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 12)
                                .frame(height: 38)
                                .background(AppTheme.primaryBlue)
                                .cornerRadius(8)
                                .disabled(pinInput.count != 4)
                            }
                        }

                        if !appLock.errorText.isEmpty || !pinMessage.isEmpty {
                            Text(appLock.errorText.isEmpty ? pinMessage : appLock.errorText)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(appLock.errorText.isEmpty ? AppTheme.emerald : .red)
                        }

                        Divider().background(AppTheme.borderDark)

                        Toggle("Ẩn thông tin nhạy cảm trong nhật ký (Hide Log Secrets)", isOn: $config.hideLogSecrets)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(.white)
                            .onChange(of: config.hideLogSecrets) { _ in
                                SharedStore.saveConfig(config)
                                vpn.refreshLogs()
                            }
                        Text("Tự che IP, URL, token/uuid/password/SNI khi xem hoặc copy nhật ký.")
                            .font(.system(size: 10.5))
                            .foregroundColor(AppTheme.textSub)
                    }
                    .padding(14)
                    .background(AppTheme.cardDark)
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppTheme.borderDark, lineWidth: 1))
                    .cornerRadius(14)

                    // Schedule Auto On/Off Card (v5.6)
                    VStack(alignment: .leading, spacing: 10) {
                        Text("⏰ HẸN GIỜ TỰ BẬT / TẮT VPN (SCHEDULE)")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(AppTheme.emerald)

                        Toggle("Bật lịch tự động theo khung giờ", isOn: $config.scheduleEnabled)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(.white)
                            .onChange(of: config.scheduleEnabled) { _ in
                                SharedStore.saveConfig(config)
                                vpn.startScheduleTimerIfNeeded()
                            }

                        if config.scheduleEnabled {
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Bắt đầu")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundColor(AppTheme.textSub)
                                    DatePicker("", selection: Binding(
                                        get: { minuteToDate(config.scheduleStartMinute) },
                                        set: { newDate in
                                            config.scheduleStartMinute = dateToMinute(newDate)
                                            SharedStore.saveConfig(config)
                                            vpn.startScheduleTimerIfNeeded()
                                        }
                                    ), displayedComponents: .hourAndMinute)
                                    .labelsHidden()
                                    .colorScheme(.dark)
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text("Kết thúc")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundColor(AppTheme.textSub)
                                    DatePicker("", selection: Binding(
                                        get: { minuteToDate(config.scheduleEndMinute) },
                                        set: { newDate in
                                            config.scheduleEndMinute = dateToMinute(newDate)
                                            SharedStore.saveConfig(config)
                                            vpn.startScheduleTimerIfNeeded()
                                        }
                                    ), displayedComponents: .hourAndMinute)
                                    .labelsHidden()
                                    .colorScheme(.dark)
                                }
                            }
                            Text("Khung giờ \(minuteLabel(config.scheduleStartMinute)) → \(minuteLabel(config.scheduleEndMinute)) (hỗ trợ qua đêm, vd 23:00 → 07:00). Tự kiểm tra mỗi 30 giây.")
                                .font(.system(size: 10.5))
                                .foregroundColor(AppTheme.textSub)
                        }
                    }
                    .padding(14)
                    .background(AppTheme.cardDark)
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppTheme.borderDark, lineWidth: 1))
                    .cornerRadius(14)

                    // iOS Home Screen Widget Info Card (v5.4)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("WIDGET MÀN HÌNH CHÍNH iOS (v5.4)")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(AppTheme.emerald)
                        Text("Nhấn giữ ngoài màn hình chính iPhone → bấm dấu (+) góc trên → tìm \"Proxyan\" để thêm Widget Nhỏ hoặc Vừa: xem trạng thái VPN, máy chủ, IP/Quốc gia, dung lượng và bấm Bật/Tắt hoặc Tự chọn nhanh nhất 1 chạm.")
                            .font(.system(size: 11))
                            .foregroundColor(AppTheme.textSub)
                    }
                    .padding(14)
                    .background(AppTheme.cardDark)
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppTheme.borderDark, lineWidth: 1))
                    .cornerRadius(14)

                    // Magic V2Ray Spoof SNI & Anti-DPI Quick Card
                    VStack(alignment: .leading, spacing: 11) {
                        Text("SPOOF SNI & CHỐNG CHẶN DPI (MAGIC V2RAY)")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(AppTheme.cyanAccent)

                        Toggle("Tự động Spoof SNI", isOn: $config.autoSpoofSni)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(.white)
                            .onChange(of: config.autoSpoofSni) { _ in SharedStore.saveConfig(config) }

                        Toggle("SNI giả tùy chỉnh (Spoof SNI / Bug Host 4G)", isOn: $config.enableSpoofSni)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(.white)
                            .onChange(of: config.enableSpoofSni) { enabled in
                                if enabled && config.spoofSni.trimmingCharacters(in: .whitespaces).isEmpty {
                                    if !NetworkDiagnostics.isRawIPAddress(config.host) && config.host.contains(".") {
                                        config.spoofSni = config.host
                                    } else {
                                        config.spoofSni = "www.speedtest.com"
                                    }
                                }
                                SharedStore.saveConfig(config)
                            }

                        if config.enableSpoofSni {
                            TextField("Tên miền SNI giả (vd: www.speedtest.com)", text: $config.spoofSni)
                                .keyboardType(.URL)
                                .autocapitalization(.none)
                                .disableAutocorrection(true)
                                .padding(10)
                                .background(AppTheme.pillDark)
                                .cornerRadius(8)
                                .foregroundColor(.white)
                                .onChange(of: config.spoofSni) { _ in SharedStore.saveConfig(config) }

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    ForEach(magicSpoofPresets, id: \.domain) { item in
                                        let active = (XrayBridge.cleanDomainInput(config.spoofSni) == item.domain)
                                        Button(action: {
                                            config.spoofSni = item.domain
                                            SharedStore.saveConfig(config)
                                        }) {
                                            Text(item.label)
                                                .font(.system(size: 11, weight: .bold))
                                                .foregroundColor(.white)
                                                .padding(.horizontal, 10)
                                                .padding(.vertical, 6)
                                                .background(active ? AppTheme.primaryBlue : AppTheme.pillDark)
                                                .cornerRadius(7)
                                        }
                                    }
                                }
                            }
                        }

                        Divider().background(AppTheme.borderDark)

                        Toggle("Bật phân mảnh chống DPI (Anti-DPI Fragment)", isOn: $config.enableTlsFragment)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(.white)
                            .onChange(of: config.enableTlsFragment) { _ in SharedStore.saveConfig(config) }

                        if config.enableTlsFragment {
                            HStack(spacing: 6) {
                                settingsFragChip("Magic Chuẩn", len: "50-100", delay: "10-20")
                                settingsFragChip("Cắt sâu SNI", len: "1-3, 10-20, 50-100", delay: "10-20")
                                settingsFragChip("Nhẹ / Nhanh", len: "100-200", delay: "5-10")
                            }
                        }

                        Text("Trạng thái: \(magicDpiSummary). Tinh chỉnh chi tiết (Phương thức Spoof, verifyPeerCertByName, packets 1-3, maxSplit) ở tab Quy tắc.")
                            .font(.system(size: 11))
                            .foregroundColor(AppTheme.textSub)
                    }
                    .padding(14)
                    .background(AppTheme.cardDark)
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppTheme.borderDark, lineWidth: 1))
                    .cornerRadius(14)

                    // Backup & Restore Card
                    VStack(alignment: .leading, spacing: 10) {
                        Text("SAO LƯU & KHÔI PHỤC (MÁY CHỦ + SUB + QUY TẮC)")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(AppTheme.textSub)

                        HStack(spacing: 8) {
                            Button(action: onExportBackupFile) {
                                Text("📤 Xuất file .json")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundColor(.white)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 38)
                                    .background(AppTheme.primaryBlue)
                                    .cornerRadius(9)
                            }
                            Button(action: onImportBackupFile) {
                                Text("📥 Nhập file .json")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundColor(.white)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 38)
                                    .background(AppTheme.emerald)
                                    .cornerRadius(9)
                            }
                        }

                        HStack(spacing: 8) {
                            Button(action: onCopyBackupClipboard) {
                                Text("📋 Copy JSON Backup")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(AppTheme.cyanAccent)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 34)
                                    .background(AppTheme.pillDark)
                                    .cornerRadius(8)
                            }
                            Button(action: onPasteBackupClipboard) {
                                Text("📥 Khôi phục từ Clipboard")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(.white)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 34)
                                    .background(AppTheme.pillDark)
                                    .cornerRadius(8)
                            }
                        }

                        Divider().background(AppTheme.borderDark)

                        Text("🔐 SAO LƯU MÃ HÓA AES-256 BẰNG MẬT KHẨU (iOS ↔ ANDROID)")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundColor(AppTheme.cyanAccent)

                        SecureField("Nhập mật khẩu mã hóa / giải mã backup", text: $backupPassword)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                            .padding(9)
                            .background(AppTheme.pillDark)
                            .cornerRadius(8)
                            .foregroundColor(.white)

                        HStack(spacing: 8) {
                            Button(action: {
                                guard let plainData = SharedStore.exportBackupData(config: config, profiles: SharedStore.loadProfiles(), subscriptionGroups: subGroups),
                                      let plainStr = String(data: plainData, encoding: .utf8) else { return }
                                do {
                                    let enc = try SharedStore.encryptBackupJson(plainStr, password: backupPassword)
                                    UIPasteboard.general.string = enc
                                    vpn.infoBanner = "🔐 Đã copy Backup mã hóa AES-256 vào Clipboard"
                                } catch {
                                    vpn.errorMessage = error.localizedDescription
                                }
                            }) {
                                Text("🔐 Copy mã hóa AES-256")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundColor(.white)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 34)
                                    .background(AppTheme.primaryBlue)
                                    .cornerRadius(8)
                            }
                            .disabled(backupPassword.trimmingCharacters(in: .whitespaces).isEmpty)

                            Button(action: {
                                guard let raw = UIPasteboard.general.string, !raw.isEmpty else {
                                    vpn.errorMessage = "Clipboard trống."
                                    return
                                }
                                do {
                                    let plain = try SharedStore.decryptBackupJson(raw, password: backupPassword)
                                    UIPasteboard.general.string = plain
                                    onPasteBackupClipboard()
                                } catch {
                                    vpn.errorMessage = "Sai mật khẩu hoặc dữ liệu mã hóa không hợp lệ."
                                }
                            }) {
                                Text("🔓 Giải mã & Khôi phục")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundColor(.white)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 34)
                                    .background(AppTheme.emerald)
                                    .cornerRadius(8)
                            }
                            .disabled(backupPassword.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                    }
                    .padding(14)
                    .background(AppTheme.cardDark)
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppTheme.borderDark, lineWidth: 1))
                    .cornerRadius(14)

                    // iOS Shortcuts URL Scheme Card
                    VStack(alignment: .leading, spacing: 8) {
                        Text("PHÍM TẮT iOS (SHORTCUTS & TỰ ĐỘNG HÓA)")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(AppTheme.textSub)

                        Text("Dùng hành động \"Mở URL\" trong app Phím tắt (Shortcuts) của iOS để tự bật/tắt VPN khi mở TikTok/ChatGPT hoặc khi nối Wi-Fi:")
                            .font(.system(size: 11))
                            .foregroundColor(AppTheme.textSub)

                        ForEach(shortcutSchemes, id: \.url) { sc in
                            HStack {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(sc.title)
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundColor(.white)
                                    Text(sc.url)
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundColor(AppTheme.cyanAccent)
                                }
                                Spacer()
                                Button(action: {
                                    UIPasteboard.general.string = sc.url
                                    vpn.infoBanner = "✓ Đã copy \(sc.url)"
                                }) {
                                    Text("Copy")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundColor(.white)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(AppTheme.pillDark)
                                        .cornerRadius(6)
                                }
                            }
                            .padding(8)
                            .background(AppTheme.bgDark)
                            .cornerRadius(8)
                        }
                    }
                    .padding(14)
                    .background(AppTheme.cardDark)
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppTheme.borderDark, lineWidth: 1))
                    .cornerRadius(14)

                    // Auto-Updater Card
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("CẬP NHẬT ỨNG DỤNG (v\(updater.currentVersion))")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(AppTheme.textSub)
                            Spacer()
                            Button(action: { updater.checkForUpdates(silent: false) }) {
                                Text(updater.isChecking ? "Đang kiểm tra..." : "🔄 Kiểm tra ngay")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundColor(AppTheme.cyanAccent)
                            }
                            .disabled(updater.isChecking)
                        }

                        if !updater.statusText.isEmpty {
                            Text(updater.statusText)
                                .font(.system(size: 12))
                                .foregroundColor(updater.availableUpdate != nil ? AppTheme.emerald : AppTheme.textSub)
                        }
                        if !updater.actionMessage.isEmpty {
                            Text(updater.actionMessage)
                                .font(.system(size: 12))
                                .foregroundColor(AppTheme.cyanAccent)
                        }

                        if let upd = updater.availableUpdate {
                            HStack(spacing: 8) {
                                Button(action: { updater.installWithTrollStore(upd) }) {
                                    Text("🚀 Cài TrollStore")
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundColor(.white)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 36)
                                        .background(AppTheme.emerald)
                                        .cornerRadius(8)
                                }
                                Button(action: { updater.downloadInSafari(upd) }) {
                                    Text("⬇ Tải .ipa")
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundColor(.white)
                                        .frame(width: 96, height: 36)
                                        .background(AppTheme.primaryBlue)
                                        .cornerRadius(8)
                                }
                            }
                            Button(action: { updater.openReleasePage(upd) }) {
                                Text("Xem chi tiết trên GitHub")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(AppTheme.textSub)
                            }
                        }
                    }
                    .padding(14)
                    .background(AppTheme.cardDark)
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppTheme.borderDark, lineWidth: 1))
                    .cornerRadius(14)

                    if !groupsWithQuota.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("HẠN MỨC CÁC GÓI SUBSCRIPTION")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(AppTheme.textSub)

                            ForEach(groupsWithQuota) { grp in
                                if let q = grp.quota {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(grp.name)
                                            .font(.system(size: 13, weight: .bold))
                                            .foregroundColor(AppTheme.emerald)
                                        if let total = q.total, total > 0 {
                                            let used = (q.upload ?? 0) + (q.download ?? 0)
                                            Text("Đã dùng: \(SharedStore.formatBytes(used)) / \(SharedStore.formatBytes(total))")
                                                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                                .foregroundColor(.white)
                                        }
                                        if let exp = q.expireEpoch, exp > 0 {
                                            let date = Date(timeIntervalSince1970: exp)
                                            Text("Hết hạn: \(DateFormatter.localizedString(from: date, dateStyle: .short, timeStyle: .none))")
                                                .font(.system(size: 11))
                                                .foregroundColor(AppTheme.cyanAccent)
                                        }
                                    }
                                    .padding(10)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(AppTheme.pillDark)
                                    .cornerRadius(9)
                                }
                            }
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(AppTheme.cardDark)
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppTheme.borderDark, lineWidth: 1))
                        .cornerRadius(14)
                    }

                    SettingsTrafficCard(telemetry: vpn.telemetry, config: $config, onResetLifetime: onResetLifetime)

                    // v7.0 IP Cleanliness Score & Deep Unlock Card
                    VStack(alignment: .leading, spacing: 10) {
                        Text("🌐 KIỂM TRA IP SẠCH & MỞ KHÓA DỊCH VỤ (v7.0)")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(AppTheme.emerald)

                        Button(action: { vpn.runIpQualityCheck() }) {
                            Text(vpn.isCheckingIpQuality ? "⏳ Đang chấm điểm IP & kiểm tra AI/Netflix/TikTok..." : "🌐 Kiểm tra IP Sạch & Mở khóa (AI • Netflix • TikTok)")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 38)
                                .background(AppTheme.emerald)
                                .cornerRadius(9)
                        }
                        .disabled(vpn.isCheckingIpQuality)

                        if let rep = vpn.ipQualityReport {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(rep.ipTypeLabel)
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundColor(rep.isCleanResidential ? AppTheme.emerald : AppTheme.amber)
                                    Spacer()
                                    Text("Điểm sạch: \(rep.score)/100")
                                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                                        .foregroundColor(.white)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(rep.score >= 80 ? AppTheme.emerald : (rep.score >= 60 ? AppTheme.amber : Color.red))
                                        .cornerRadius(6)
                                }
                                Text("\(rep.ip) • \(rep.country)\(rep.isp.isEmpty ? "" : " • \(rep.isp)")")
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(AppTheme.textSub)
                                diagRow("Netflix", rep.netflixStatus, color: rep.netflixStatus.hasPrefix("✓") ? AppTheme.emerald : AppTheme.amber)
                                diagRow("AI (GPT/Claude/Gemini)", rep.aiSummary, color: rep.aiSummary.hasPrefix("✓") ? AppTheme.emerald : .red)
                                diagRow("TikTok", rep.tiktokStatus, color: rep.tiktokStatus.hasPrefix("✓") ? AppTheme.emerald : AppTheme.amber)
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 6) {
                                        ForEach(rep.services) { svc in
                                            let isOk: Bool = { if case .ok = svc.status { return true }; return false }()
                                            Text("\(isOk ? "✓" : "✕") \(svc.name.replacingOccurrences(of: " AI", with: ""))")
                                                .font(.system(size: 9.5, weight: .semibold))
                                                .foregroundColor(isOk ? AppTheme.emerald : AppTheme.textSub)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 3)
                                                .background(AppTheme.bgDark)
                                                .cornerRadius(5)
                                        }
                                    }
                                }
                            }
                            .padding(10)
                            .background(AppTheme.pillDark)
                            .cornerRadius(9)
                        }
                    }
                    .padding(14)
                    .background(AppTheme.cardDark)
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppTheme.borderDark, lineWidth: 1))
                    .cornerRadius(14)

                    // One-Tap Full Diagnostics Card (v5.6)
                    VStack(alignment: .leading, spacing: 10) {
                        Text("🩺 CHẨN ĐOÁN TOÀN DIỆN 1 CHẠM (v5.6)")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(AppTheme.cyanAccent)

                        Button(action: { vpn.runFullDiagnostics(routingMode: config.routingMode) }) {
                            Text(vpn.isRunningDiagnostics ? "⏳ Đang chẩn đoán toàn diện..." : "🩺 Chẩn đoán toàn diện (IPv4/6 • DNS • UDP • MTU • Nhà mạng)")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 38)
                                .background(AppTheme.primaryBlue)
                                .cornerRadius(9)
                        }
                        .disabled(vpn.isRunningDiagnostics)

                        if let d = vpn.fullDiagnostics {
                            VStack(alignment: .leading, spacing: 5) {
                                diagRow("IPv4 / Nhà mạng", d.carrierText.isEmpty ? d.ipv4 : "\(d.ipv4) • \(d.carrierText)", color: .white)
                                diagRow("IPv6 Leak", d.ipv6Status, color: d.isIpv6Leaking ? AppTheme.amber : AppTheme.emerald)
                                diagRow("DNS", d.dnsResolverText, color: d.isDnsSafe ? AppTheme.emerald : AppTheme.amber)
                                diagRow("UDP / STUN", d.udpStatusText, color: d.isUdpOk ? AppTheme.emerald : AppTheme.amber)
                                diagRow("MTU đường truyền", d.mtuText, color: AppTheme.cyanAccent)
                                if let lat = d.latencyMs {
                                    diagRow("Ping 1.1.1.1:443", "\(lat) ms", color: lat < 150 ? AppTheme.emerald : AppTheme.amber)
                                }
                                if let rec = d.recommendedMtu, rec != config.mtu {
                                    Button(action: {
                                        config.mtu = rec
                                        SharedStore.saveConfig(config)
                                        vpn.infoBanner = "✓ Đã áp MTU khuyến nghị \(rec)"
                                    }) {
                                        Text("Áp dụng MTU khuyến nghị \(rec)")
                                            .font(.system(size: 11, weight: .bold))
                                            .foregroundColor(.white)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 6)
                                            .background(AppTheme.emerald)
                                            .cornerRadius(7)
                                    }
                                }
                            }
                            .padding(10)
                            .background(AppTheme.pillDark)
                            .cornerRadius(9)
                        }
                    }
                    .padding(14)
                    .background(AppTheme.cardDark)
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppTheme.borderDark, lineWidth: 1))
                    .cornerRadius(14)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("LÕI & CHẨN ĐOÁN HỆ THỐNG")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(AppTheme.textSub)

                        Text("Core: Xray \(xrayVersionText) + Tun2SocksKit")
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundColor(AppTheme.emerald)
                        let wifi = NetworkDiagnostics.detectWifiSubnet()
                        Text("Wi-Fi iPhone: \(wifi?.deviceIp ?? "Đang dùng 4G / Chưa nối Wi-Fi")")
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundColor(.white)
                        Text("Gateway Hotspot: \(wifi?.suggestedGatewayIp ?? "--")")
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundColor(AppTheme.cyanAccent)
                        Text("Tự hồi phục đổi mạng (Wi-Fi/4G): Đang bật")
                            .font(.system(size: 12))
                            .foregroundColor(AppTheme.emerald)
                        Text("Ngắt gần nhất: \(vpn.lastDisconnectReason)")
                            .font(.system(size: 12))
                            .foregroundColor(AppTheme.textSub)
                        Button(action: onResetConnections) {
                            Text("♻️ Reset cache DNS / kết nối")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(AppTheme.cyanAccent)
                                .padding(.top, 4)
                        }
                        .disabled(vpn.status != .connected)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(AppTheme.cardDark)
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppTheme.borderDark, lineWidth: 1))
                    .cornerRadius(14)

                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("NHẬT KÝ GẦN ĐÂY")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(AppTheme.textSub)
                            Spacer()
                            Button("Copy") {
                                UIPasteboard.general.string = vpn.logText
                                vpn.infoBanner = "✓ Đã copy nhật ký"
                            }
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(AppTheme.cyanAccent)

                            Button("Xóa") { vpn.clearLogs() }
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(.red)
                                .padding(.leading, 10)
                        }

                        Text(vpn.logText)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(AppTheme.textSub)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(14)
                    .background(AppTheme.cardDark)
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppTheme.borderDark, lineWidth: 1))
                    .cornerRadius(14)
                }
                .padding(14)
            }
        }
    }
}

private struct SettingsTrafficCard: View {
    @ObservedObject var telemetry: TelemetryModel
    @Binding var config: ProxyConfigModel
    let onResetLifetime: () -> Void

    private let limitPresets: [(label: String, mb: Int)] = [
        ("Tắt", 0), ("1 GB", 1024), ("3 GB", 3072), ("5 GB", 5120), ("10 GB", 10240)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("THỐNG KÊ DUNG LƯỢNG & HẠN MỨC NGÀY (v7.0)")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(AppTheme.textSub)
                Spacer()
                Button("Đặt lại tổng", action: onResetLifetime)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(.red)
            }

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Phiên hiện tại")
                        .font(.system(size: 11))
                        .foregroundColor(AppTheme.textSub)
                    Text(SharedStore.formatBytes(telemetry.sessionUp + telemetry.sessionDown))
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(.white)
                    Text("↑ \(SharedStore.formatBytes(telemetry.sessionUp))  ↓ \(SharedStore.formatBytes(telemetry.sessionDown))")
                        .font(.system(size: 11))
                        .foregroundColor(AppTheme.textSub)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("Tổng tích lũy")
                        .font(.system(size: 11))
                        .foregroundColor(AppTheme.textSub)
                    Text(SharedStore.formatBytes(telemetry.lifetimeUp + telemetry.lifetimeDown))
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(AppTheme.emerald)
                    Text("↑ \(SharedStore.formatBytes(telemetry.lifetimeUp))  ↓ \(SharedStore.formatBytes(telemetry.lifetimeDown))")
                        .font(.system(size: 11))
                        .foregroundColor(AppTheme.textSub)
                }
            }

            HStack(spacing: 6) {
                VStack(spacing: 2) {
                    Text("HÔM NAY").font(.system(size: 9, weight: .bold)).foregroundColor(AppTheme.textSub)
                    Text(SharedStore.formatBytes(telemetry.todayBytes))
                        .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                        .foregroundColor(AppTheme.cyanAccent)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 6).background(AppTheme.pillDark).cornerRadius(8)

                VStack(spacing: 2) {
                    Text("7 NGÀY").font(.system(size: 9, weight: .bold)).foregroundColor(AppTheme.textSub)
                    Text(SharedStore.formatBytes(telemetry.last7dBytes))
                        .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                        .foregroundColor(.white)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 6).background(AppTheme.pillDark).cornerRadius(8)

                VStack(spacing: 2) {
                    Text("30 NGÀY").font(.system(size: 9, weight: .bold)).foregroundColor(AppTheme.textSub)
                    Text(SharedStore.formatBytes(telemetry.last30dBytes))
                        .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                        .foregroundColor(AppTheme.emerald)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 6).background(AppTheme.pillDark).cornerRadius(8)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Hạn mức Data mỗi ngày (cảnh báo / tự ngắt)")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(AppTheme.textSub)
                HStack(spacing: 6) {
                    ForEach(limitPresets, id: \.mb) { preset in
                        Button(action: {
                            config.dailyDataLimitMB = preset.mb
                            SharedStore.saveConfig(config)
                        }) {
                            Text(preset.label)
                                .font(.system(size: 10.5, weight: .bold))
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 28)
                                .background(config.dailyDataLimitMB == preset.mb ? AppTheme.primaryBlue : AppTheme.pillDark)
                                .cornerRadius(7)
                        }
                    }
                }
                if config.dailyDataLimitMB > 0 {
                    Toggle("🛑 Tự ngắt VPN khi vượt hạn mức ngày", isOn: $config.autoStopOnDataLimit)
                        .font(.system(size: 12.5))
                        .foregroundColor(.white)
                        .onChange(of: config.autoStopOnDataLimit) { _ in SharedStore.saveConfig(config) }
                }
            }
        }
        .padding(14)
        .background(AppTheme.cardDark)
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppTheme.borderDark, lineWidth: 1))
        .cornerRadius(14)
    }
}

// MARK: - MODALS (Server Editor & Multi-Subscription Manager)

private struct ServerEditorModal: View {
    let editingProfileId: UUID?
    @Binding var editName: String
    @Binding var editProto: ProxyProtocol
    @Binding var editRawUri: String
    @Binding var editHost: String
    @Binding var editPortText: String
    @Binding var editUser: String
    @Binding var editPass: String
    @Binding var editNodeSpoofSni: String
    @Binding var editorError: String?
    let onCancel: () -> Void
    let onSave: () -> Void

    @State private var showVisualFields: Bool = true
    @State private var vFields: XrayNodeFields = XrayNodeFields()
    @State private var vPortText: String = "443"
    @State private var isSyncingUri: Bool = false

    private let nodeSpoofPresets: [(label: String, domain: String)] = [
        ("Theo App", ""),
        ("Speedtest", "www.speedtest.com"),
        ("TikTok", "m.tiktok.com"),
        ("YouTube", "m.youtube.com"),
        ("Zalo", "zalo.me"),
        ("Liên Quân", "dl.kgvn.garenanow.com"),
        ("Facebook", "m.facebook.com")
    ]

    private var parsedPreview: (name: String?, config: ProxyConfigModel)? {
        let trimmed = editRawUri.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return NetworkDiagnostics.parseAnyProxyUri(trimmed)
    }

    private func loadVisualFromRawUri() {
        guard editProto.usesXrayCore else { return }
        if let parsed = XrayNodeInspector.parse(uri: editRawUri, fallbackProto: editProto) {
            vFields = parsed
            vPortText = String(parsed.port)
            if editProto != parsed.protocolType && !editRawUri.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                editProto = parsed.protocolType
            }
            if editName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !parsed.remark.isEmpty {
                editName = parsed.remark
            }
        } else {
            let def = XrayNodeInspector.defaultFields(for: editProto)
            vFields = def
            vPortText = String(def.port)
        }
    }

    private func pushVisualToRawUri() {
        guard editProto.usesXrayCore else { return }
        vFields.protocolType = editProto
        if let p = Int(vPortText.trimmingCharacters(in: .whitespaces)), (1...65535).contains(p) {
            vFields.port = p
        }
        if let rebuilt = XrayNodeInspector.buildUri(from: vFields, customRemark: editName) {
            isSyncingUri = true
            editRawUri = rebuilt
            DispatchQueue.main.async {
                isSyncingUri = false
            }
        }
    }

    private func fieldLabel(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 10, weight: .bold))
            .foregroundColor(AppTheme.textSub)
    }

    var body: some View {
        ZStack {
            AppTheme.bgDark.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text(editingProfileId == nil ? "Thêm máy chủ VPN / Proxy" : "Sửa chi tiết máy chủ")
                            .font(.headline)
                            .foregroundColor(.white)
                        Spacer()
                        Button("Hủy", action: onCancel)
                            .foregroundColor(AppTheme.textSub)
                    }

                    TextField("Tên gợi nhớ", text: $editName)
                        .padding(10)
                        .background(AppTheme.pillDark)
                        .cornerRadius(8)
                        .foregroundColor(.white)
                        .onChange(of: editName) { _ in
                            if editProto.usesXrayCore && !vFields.host.isEmpty && !vFields.credential.isEmpty {
                                pushVisualToRawUri()
                            }
                        }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("GIAO THỨC")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(AppTheme.textSub)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(ProxyProtocol.allCases) { p in
                                    Button(action: {
                                        let prevXray = editProto.usesXrayCore
                                        editProto = p
                                        if p == .socks5 && editPortText == "8080" { editPortText = "1080" }
                                        if p == .http && editPortText == "1080" { editPortText = "8080" }
                                        if p.usesXrayCore {
                                            if !prevXray || editRawUri.trimmingCharacters(in: .whitespaces).isEmpty {
                                                vFields = XrayNodeInspector.defaultFields(for: p)
                                                vPortText = String(vFields.port)
                                            } else {
                                                vFields.protocolType = p
                                                pushVisualToRawUri()
                                            }
                                        }
                                        editorError = nil
                                    }) {
                                        Text(p.badge)
                                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                                            .foregroundColor(.white)
                                            .padding(.horizontal, 11)
                                            .padding(.vertical, 7)
                                            .background(editProto == p ? AppTheme.badgeColor(for: p) : AppTheme.pillDark)
                                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(editProto == p ? Color.white.opacity(0.4) : AppTheme.borderDark, lineWidth: 1))
                                            .cornerRadius(8)
                                    }
                                }
                            }
                        }
                    }

                    if editProto.usesXrayCore {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("LINK GỐC (\(editProto.badge))")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundColor(AppTheme.cyanAccent)
                                Spacer()
                                Button(action: {
                                    if let clip = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines), !clip.isEmpty {
                                        editRawUri = clip
                                        loadVisualFromRawUri()
                                    }
                                }) {
                                    Text("📋 Dán link")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundColor(AppTheme.cyanAccent)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(AppTheme.pillDark)
                                        .cornerRadius(6)
                                }
                            }

                            TextField("vless://, vmess://, trojan://, ss://, hy2://, wg://...", text: $editRawUri)
                                .font(.system(size: 12, design: .monospaced))
                                .autocapitalization(.none)
                                .disableAutocorrection(true)
                                .padding(10)
                                .background(AppTheme.pillDark)
                                .cornerRadius(8)
                                .foregroundColor(.white)
                                .onChange(of: editRawUri) { _ in
                                    editorError = nil
                                    if !isSyncingUri {
                                        loadVisualFromRawUri()
                                    }
                                }

                            if let preview = parsedPreview {
                                Text("✓ Nhận diện: \(preview.config.protocolType.badge) • \(preview.config.host):\(String(preview.config.port))")
                                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                    .foregroundColor(AppTheme.emerald)
                            }
                        }

                        // Visual Xray Node Parameter Editor (v5.4)
                        VStack(alignment: .leading, spacing: 10) {
                            Button(action: { showVisualFields.toggle() }) {
                                HStack {
                                    Text("🛠 CHỈNH SỬA TRỰC TIẾP THÔNG SỐ NODE")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundColor(AppTheme.emerald)
                                    Spacer()
                                    Image(systemName: showVisualFields ? "chevron.up" : "chevron.down")
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundColor(AppTheme.textSub)
                                }
                            }

                            if showVisualFields {
                                HStack(spacing: 8) {
                                    VStack(alignment: .leading, spacing: 4) {
                                        fieldLabel("MÁY CHỦ (IP / DOMAIN)")
                                        TextField("server.example.com", text: $vFields.host)
                                            .keyboardType(.URL)
                                            .autocapitalization(.none)
                                            .disableAutocorrection(true)
                                            .padding(9)
                                            .background(AppTheme.pillDark)
                                            .cornerRadius(8)
                                            .foregroundColor(.white)
                                            .onChange(of: vFields.host) { _ in pushVisualToRawUri() }
                                    }
                                    VStack(alignment: .leading, spacing: 4) {
                                        fieldLabel("PORT")
                                        TextField("443", text: $vPortText)
                                            .keyboardType(.numberPad)
                                            .padding(9)
                                            .background(AppTheme.pillDark)
                                            .cornerRadius(8)
                                            .foregroundColor(.white)
                                            .frame(width: 78)
                                            .onChange(of: vPortText) { _ in pushVisualToRawUri() }
                                    }
                                }

                                VStack(alignment: .leading, spacing: 4) {
                                    fieldLabel(
                                        (editProto == .vless || editProto == .vmess) ? "UUID" :
                                        (editProto == .wireguard ? "PRIVATE KEY" : "MẬT KHẨU (PASSWORD)")
                                    )
                                    TextField("UUID / Mật khẩu / Khóa...", text: $vFields.credential)
                                        .font(.system(size: 12, design: .monospaced))
                                        .autocapitalization(.none)
                                        .disableAutocorrection(true)
                                        .padding(9)
                                        .background(AppTheme.pillDark)
                                        .cornerRadius(8)
                                        .foregroundColor(.white)
                                        .onChange(of: vFields.credential) { _ in pushVisualToRawUri() }
                                }

                                if editProto == .shadowsocks || editProto == .vmess || editProto == .vless || editProto == .wireguard {
                                    VStack(alignment: .leading, spacing: 4) {
                                        fieldLabel(
                                            editProto == .shadowsocks ? "CIPHER (aes-256-gcm, chacha20-ietf-poly1305...)" :
                                            editProto == .vmess ? "MÃ HÓA (auto, aes-128-gcm, none)" :
                                            editProto == .wireguard ? "SERVER PUBLIC KEY" :
                                            "FLOW (để trống hoặc xtls-rprx-vision)"
                                        )
                                        TextField(editProto == .vless ? "Trống hoặc xtls-rprx-vision" : "Cipher / Key", text: $vFields.cipherOrFlow)
                                            .font(.system(size: 12, design: .monospaced))
                                            .autocapitalization(.none)
                                            .disableAutocorrection(true)
                                            .padding(9)
                                            .background(AppTheme.pillDark)
                                            .cornerRadius(8)
                                            .foregroundColor(.white)
                                            .onChange(of: vFields.cipherOrFlow) { _ in pushVisualToRawUri() }
                                    }
                                }

                                if editProto == .vless || editProto == .vmess || editProto == .trojan {
                                    VStack(alignment: .leading, spacing: 5) {
                                        fieldLabel("TRANSPORT (MẠNG TRUYỀN TẢI)")
                                        ScrollView(.horizontal, showsIndicators: false) {
                                            HStack(spacing: 6) {
                                                let nets = (editProto == .vmess)
                                                    ? ["tcp", "ws", "grpc", "httpupgrade", "xhttp", "h2"]
                                                    : ["tcp", "ws", "grpc", "httpupgrade", "xhttp", "http"]
                                                ForEach(nets, id: \.self) { net in
                                                    Button(action: {
                                                        vFields.network = net
                                                        pushVisualToRawUri()
                                                    }) {
                                                        Text(net.uppercased())
                                                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                                                            .foregroundColor(.white)
                                                            .padding(.horizontal, 9)
                                                            .padding(.vertical, 6)
                                                            .background(vFields.network.lowercased() == net ? AppTheme.primaryBlue : AppTheme.pillDark)
                                                            .cornerRadius(7)
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    VStack(alignment: .leading, spacing: 5) {
                                        fieldLabel("BẢO MẬT (SECURITY)")
                                        HStack(spacing: 6) {
                                            let secs = (editProto == .vmess) ? ["none", "tls"] : ["none", "tls", "reality"]
                                            ForEach(secs, id: \.self) { sec in
                                                Button(action: {
                                                    vFields.security = sec
                                                    pushVisualToRawUri()
                                                }) {
                                                    Text(sec.uppercased())
                                                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                                                        .foregroundColor(.white)
                                                        .frame(maxWidth: .infinity)
                                                        .frame(height: 32)
                                                        .background(vFields.security.lowercased() == sec ? AppTheme.emerald : AppTheme.pillDark)
                                                        .cornerRadius(7)
                                                }
                                            }
                                        }
                                    }

                                    if vFields.network != "tcp" {
                                        HStack(spacing: 8) {
                                            VStack(alignment: .leading, spacing: 4) {
                                                fieldLabel("WS / HTTP HOST")
                                                TextField("host header", text: $vFields.wsHost)
                                                    .autocapitalization(.none)
                                                    .disableAutocorrection(true)
                                                    .padding(9)
                                                    .background(AppTheme.pillDark)
                                                    .cornerRadius(8)
                                                    .foregroundColor(.white)
                                                    .onChange(of: vFields.wsHost) { _ in pushVisualToRawUri() }
                                            }
                                            VStack(alignment: .leading, spacing: 4) {
                                                fieldLabel(vFields.network == "grpc" ? "SERVICE NAME" : "PATH")
                                                TextField(vFields.network == "grpc" ? "grpc" : "/path", text: $vFields.path)
                                                    .autocapitalization(.none)
                                                    .disableAutocorrection(true)
                                                    .padding(9)
                                                    .background(AppTheme.pillDark)
                                                    .cornerRadius(8)
                                                    .foregroundColor(.white)
                                                    .onChange(of: vFields.path) { _ in pushVisualToRawUri() }
                                            }
                                        }
                                    }
                                } else if editProto == .wireguard {
                                    VStack(alignment: .leading, spacing: 4) {
                                        fieldLabel("ĐỊA CHỈ TUN NỘI BỘ (ADDRESS)")
                                        TextField("172.16.0.2/32", text: $vFields.path)
                                            .autocapitalization(.none)
                                            .disableAutocorrection(true)
                                            .padding(9)
                                            .background(AppTheme.pillDark)
                                            .cornerRadius(8)
                                            .foregroundColor(.white)
                                            .onChange(of: vFields.path) { _ in pushVisualToRawUri() }
                                    }
                                }

                                if editProto == .hysteria2 || ((editProto == .vless || editProto == .vmess || editProto == .trojan) && (vFields.security == "tls" || vFields.security == "reality")) {
                                    HStack(spacing: 8) {
                                        VStack(alignment: .leading, spacing: 4) {
                                            fieldLabel("TLS SNI GỐC")
                                            TextField("sni.example.com", text: $vFields.sni)
                                                .autocapitalization(.none)
                                                .disableAutocorrection(true)
                                                .padding(9)
                                                .background(AppTheme.pillDark)
                                                .cornerRadius(8)
                                                .foregroundColor(.white)
                                                .onChange(of: vFields.sni) { _ in pushVisualToRawUri() }
                                        }
                                        if editProto != .hysteria2 {
                                            VStack(alignment: .leading, spacing: 4) {
                                                fieldLabel("FINGERPRINT")
                                                TextField("chrome", text: $vFields.fingerprint)
                                                    .autocapitalization(.none)
                                                    .disableAutocorrection(true)
                                                    .padding(9)
                                                    .background(AppTheme.pillDark)
                                                    .cornerRadius(8)
                                                    .foregroundColor(.white)
                                                    .frame(width: 96)
                                                    .onChange(of: vFields.fingerprint) { _ in pushVisualToRawUri() }
                                            }
                                        }
                                    }
                                }

                                if (editProto == .vless || editProto == .trojan) && vFields.security == "reality" {
                                    VStack(alignment: .leading, spacing: 4) {
                                        fieldLabel("REALITY PUBLIC KEY (PBK)")
                                        TextField("PublicKey...", text: $vFields.realityPubKey)
                                            .font(.system(size: 12, design: .monospaced))
                                            .autocapitalization(.none)
                                            .disableAutocorrection(true)
                                            .padding(9)
                                            .background(AppTheme.pillDark)
                                            .cornerRadius(8)
                                            .foregroundColor(.white)
                                            .onChange(of: vFields.realityPubKey) { _ in pushVisualToRawUri() }
                                    }
                                    VStack(alignment: .leading, spacing: 4) {
                                        fieldLabel("REALITY SHORT ID (SID)")
                                        TextField("ShortId...", text: $vFields.realityShortId)
                                            .font(.system(size: 12, design: .monospaced))
                                            .autocapitalization(.none)
                                            .disableAutocorrection(true)
                                            .padding(9)
                                            .background(AppTheme.pillDark)
                                            .cornerRadius(8)
                                            .foregroundColor(.white)
                                            .onChange(of: vFields.realityShortId) { _ in pushVisualToRawUri() }
                                    }
                                }
                            }
                        }
                        .padding(12)
                        .background(AppTheme.cardDark)
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppTheme.borderDark, lineWidth: 1))
                        .cornerRadius(12)

                        // Per-Node Dedicated Spoof SNI / Bug Host Override (v5.4)
                        VStack(alignment: .leading, spacing: 8) {
                            Text("🛡 SPOOF SNI / BUG HOST RIÊNG CHO NODE NÀY")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(AppTheme.cyanAccent)

                            Text("Ưu tiên cao hơn cài đặt Spoof SNI chung của app. Để trống nếu muốn dùng theo cài đặt chung.")
                                .font(.system(size: 10))
                                .foregroundColor(AppTheme.textSub)

                            TextField("Để trống = theo App (vd: m.tiktok.com, zalo.me)", text: $editNodeSpoofSni)
                                .keyboardType(.URL)
                                .autocapitalization(.none)
                                .disableAutocorrection(true)
                                .padding(9)
                                .background(AppTheme.pillDark)
                                .cornerRadius(8)
                                .foregroundColor(.white)

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    ForEach(nodeSpoofPresets, id: \.label) { item in
                                        let active = XrayBridge.cleanDomainInput(editNodeSpoofSni) == item.domain
                                        Button(action: {
                                            editNodeSpoofSni = item.domain
                                        }) {
                                            Text(item.label)
                                                .font(.system(size: 10, weight: .bold))
                                                .foregroundColor(.white)
                                                .padding(.horizontal, 9)
                                                .padding(.vertical, 6)
                                                .background(active ? AppTheme.primaryBlue : AppTheme.pillDark)
                                                .cornerRadius(7)
                                        }
                                    }
                                }
                            }
                        }
                        .padding(12)
                        .background(AppTheme.cardDark)
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppTheme.borderDark, lineWidth: 1))
                        .cornerRadius(12)
                    } else {
                        HStack(spacing: 10) {
                            TextField("IP / Host (vd: 192.168.43.1)", text: $editHost)
                                .keyboardType(.URL)
                                .autocapitalization(.none)
                                .disableAutocorrection(true)
                                .padding(10)
                                .background(AppTheme.pillDark)
                                .cornerRadius(8)
                                .foregroundColor(.white)

                            TextField("Port", text: $editPortText)
                                .keyboardType(.numberPad)
                                .padding(10)
                                .background(AppTheme.pillDark)
                                .cornerRadius(8)
                                .foregroundColor(.white)
                                .frame(width: 84)
                        }

                        HStack(spacing: 10) {
                            TextField("User (tùy chọn)", text: $editUser)
                                .autocapitalization(.none)
                                .disableAutocorrection(true)
                                .padding(10)
                                .background(AppTheme.pillDark)
                                .cornerRadius(8)
                                .foregroundColor(.white)

                            SecureField("Pass (tùy chọn)", text: $editPass)
                                .padding(10)
                                .background(AppTheme.pillDark)
                                .cornerRadius(8)
                                .foregroundColor(.white)
                        }
                    }

                    if let err = editorError, !err.isEmpty {
                        Text("⚠ \(err)")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(.red)
                    }

                    Button(action: onSave) {
                        Text("Lưu máy chủ")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 46)
                            .background(AppTheme.primaryBlue)
                            .cornerRadius(12)
                    }
                }
                .padding(18)
            }
        }
        .onAppear {
            loadVisualFromRawUri()
        }
    }
}

private struct SubscriptionModal: View {
    let subGroups: [SubscriptionGroup]
    @Binding var subNameInput: String
    @Binding var subUrlInput: String
    @Binding var subError: String?
    let isImportingSub: Bool
    let refreshingSubId: UUID?
    let onClose: () -> Void
    let onAddNew: () -> Void
    let onRefreshOne: (SubscriptionGroup) -> Void
    let onRefreshAll: () -> Void
    let onDeleteGroup: (SubscriptionGroup) -> Void

    var body: some View {
        ZStack {
            AppTheme.bgDark.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text("Quản lý gói Subscription")
                            .font(.headline)
                            .foregroundColor(.white)
                        Spacer()
                        Button("Đóng", action: onClose)
                            .foregroundColor(AppTheme.textSub)
                    }

                    Text("Hỗ trợ đầy đủ link Sub chuẩn V2Ray / Happ / Shadowrocket (Base64 & Text) VÀ cả định dạng Clash / Mihomo YAML. Cập nhật Sub không làm mất máy chủ thêm thủ công.")
                        .font(.system(size: 12))
                        .foregroundColor(AppTheme.textSub)

                    VStack(alignment: .leading, spacing: 10) {
                        Text("THÊM GÓI SUB MỚI")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(AppTheme.textSub)

                        TextField("Tên gói (tùy chọn, vd: 4G Viettel / VIP)", text: $subNameInput)
                            .padding(10)
                            .background(AppTheme.pillDark)
                            .cornerRadius(8)
                            .foregroundColor(.white)

                        HStack(spacing: 8) {
                            TextField("https://example.com/api/v1/client/subscribe?token=...", text: $subUrlInput)
                                .keyboardType(.URL)
                                .autocapitalization(.none)
                                .disableAutocorrection(true)
                                .padding(10)
                                .background(AppTheme.pillDark)
                                .cornerRadius(8)
                                .foregroundColor(.white)
                                .onChange(of: subUrlInput) { _ in subError = nil }

                            Button(action: {
                                if let clip = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines),
                                   !clip.isEmpty {
                                    subUrlInput = clip
                                    subError = nil
                                }
                            }) {
                                Text("Dán")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundColor(AppTheme.cyanAccent)
                                    .padding(.horizontal, 12)
                                    .frame(height: 40)
                                    .background(AppTheme.pillDark)
                                    .cornerRadius(8)
                            }
                        }

                        if let err = subError, !err.isEmpty {
                            Text("⚠ \(err)")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(.red)
                        }

                        Button(action: onAddNew) {
                            Text(isImportingSub && refreshingSubId != nil && !subUrlInput.isEmpty ? "Đang tải máy chủ..." : "➕ Tải & Lưu gói Subscription")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 44)
                                .background(isImportingSub ? AppTheme.pillDark : AppTheme.primaryBlue)
                                .cornerRadius(11)
                        }
                        .disabled(isImportingSub || subUrlInput.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    .padding(14)
                    .background(AppTheme.cardDark)
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppTheme.borderDark, lineWidth: 1))
                    .cornerRadius(14)

                    if !subGroups.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("ĐÃ LƯU (\(subGroups.count) GÓI)")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundColor(AppTheme.textSub)
                                Spacer()
                                if subGroups.count > 1 {
                                    Button(action: onRefreshAll) {
                                        Text(isImportingSub ? "Đang tải..." : "🔄 Làm mới tất cả")
                                            .font(.system(size: 12, weight: .bold))
                                            .foregroundColor(AppTheme.emerald)
                                    }
                                    .disabled(isImportingSub)
                                }
                            }

                            ForEach(subGroups) { grp in
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack {
                                        Text(grp.name)
                                            .font(.system(size: 14, weight: .bold))
                                            .foregroundColor(.white)
                                            .lineLimit(1)
                                        Spacer()
                                        Text("\(grp.nodeCount) node")
                                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                                            .foregroundColor(AppTheme.cyanAccent)
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 2)
                                            .background(AppTheme.bgDark)
                                            .cornerRadius(5)
                                    }

                                    Text(grp.url)
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundColor(AppTheme.textSub)
                                        .lineLimit(1)

                                    if let q = grp.quota, let total = q.total, total > 0 {
                                        let used = (q.upload ?? 0) + (q.download ?? 0)
                                        Text("Dung lượng: \(SharedStore.formatBytes(used)) / \(SharedStore.formatBytes(total))")
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundColor(AppTheme.emerald)
                                    }

                                    HStack(spacing: 8) {
                                        Button(action: { onRefreshOne(grp) }) {
                                            Text(refreshingSubId == grp.id ? "⏳ Đang cập nhật..." : "🔄 Làm mới")
                                                .font(.system(size: 12, weight: .bold))
                                                .foregroundColor(.white)
                                                .frame(maxWidth: .infinity)
                                                .frame(height: 34)
                                                .background(AppTheme.primaryBlue)
                                                .cornerRadius(8)
                                        }
                                        .disabled(isImportingSub)

                                        Button(action: {
                                            UIPasteboard.general.string = grp.url
                                        }) {
                                            Text("Copy URL")
                                                .font(.system(size: 11, weight: .semibold))
                                                .foregroundColor(AppTheme.cyanAccent)
                                                .padding(.horizontal, 10)
                                                .frame(height: 34)
                                                .background(AppTheme.bgDark)
                                                .cornerRadius(8)
                                        }

                                        Button(action: { onDeleteGroup(grp) }) {
                                            Image(systemName: "trash")
                                                .font(.system(size: 12, weight: .bold))
                                                .foregroundColor(.red)
                                                .frame(width: 34, height: 34)
                                                .background(AppTheme.bgDark)
                                                .cornerRadius(8)
                                        }
                                        .disabled(isImportingSub)
                                    }
                                }
                                .padding(12)
                                .background(AppTheme.pillDark)
                                .cornerRadius(11)
                            }
                        }
                        .padding(14)
                        .background(AppTheme.cardDark)
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppTheme.borderDark, lineWidth: 1))
                        .cornerRadius(14)
                    }
                }
                .padding(18)
            }
        }
    }
}

import NetworkExtension
import SwiftUI

// MARK: - Theme & Helpers

enum AppTheme {
    static let bgDark = Color(red: 0.04, green: 0.05, blue: 0.08)
    static let cardDark = Color(red: 0.08, green: 0.10, blue: 0.14)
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

// MARK: - Root ContentView (only low-frequency VPNManager state observed here)

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var vpn = VPNManager()
    @StateObject private var updater = UpdateChecker()
    @State private var config: ProxyConfigModel = SharedStore.loadConfig()
    @State private var profiles: [SavedProxyProfile] = SharedStore.loadProfiles()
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
    @State private var editorError: String? = nil

    @State private var showQRScanner = false
    @State private var showSubSheet = false
    @State private var subUrlText: String = SharedStore.savedSubUrl
    @State private var subError: String? = nil
    @State private var isImportingSub = false
    @State private var showResetAlert = false
    @State private var pendingDeleteProfile: SavedProxyProfile? = nil
    @State private var xrayVersionText: String = "Xray-core v26"

    var body: some View {
        TabView(selection: $selectedTab) {
            HomeTabView(
                vpn: vpn,
                updater: updater,
                config: $config,
                profiles: $profiles,
                xrayVersionText: xrayVersionText,
                onAdd: { openEditor(for: nil) },
                onSelect: { item in selectProfile(item) },
                onEdit: { item in openEditor(for: item) },
                onDelete: { item in pendingDeleteProfile = item },
                onCopyLink: { item in
                    UIPasteboard.general.string = item.config.toShareLink(name: item.name)
                    vpn.infoBanner = "✓ Đã copy link cấu hình \(item.name)"
                },
                onPingProfile: { item in vpn.pingProfile(item) },
                onPingAll: { vpn.pingAll(profiles: profiles) },
                onAutoDetectAndroid: autoDetectAndroidHotspot,
                onPaste: pasteFromClipboard,
                onShowQR: { showQRScanner = true },
                onShowSub: { subError = nil; showSubSheet = true },
                onResetLifetime: { showResetAlert = true },
                onClearLogs: { vpn.clearLogs() },
                onResetConnections: { vpn.resetConnections() }
            )
            .tabItem {
                Image(systemName: "bolt.shield.fill")
                Text("Trang chủ")
            }
            .tag(0)

            RoutingTabView(config: $config, vpn: vpn)
                .tabItem {
                    Image(systemName: "arrow.triangle.branch")
                    Text("Quy tắc")
                }
                .tag(1)

            SettingsTabView(
                vpn: vpn,
                updater: updater,
                config: $config,
                xrayVersionText: xrayVersionText,
                onResetLifetime: { showResetAlert = true },
                onResetConnections: { vpn.resetConnections() }
            )
            .tabItem {
                Image(systemName: "gearshape.fill")
                Text("Cài đặt")
            }
            .tag(2)
        }
        .accentColor(AppTheme.cyanAccent)
        .onChange(of: scenePhase) { phase in
            vpn.setForeground(phase == .active)
        }
        .onAppear {
            updater.checkForUpdates(silent: true)
            DispatchQueue.global(qos: .utility).async {
                let ver = XrayBridge.xrayVersion()
                DispatchQueue.main.async {
                    xrayVersionText = ver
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
                editorError: $editorError,
                onCancel: { showEditorSheet = false },
                onSave: commitEditorSave
            )
        }
        .sheet(isPresented: $showQRScanner) {
            ZStack(alignment: .topTrailing) {
                QRScannerView { code in
                    handleImportedUri(code, source: "QR")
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
        .sheet(isPresented: $showSubSheet) {
            SubscriptionModal(
                subUrlText: $subUrlText,
                subError: $subError,
                isImportingSub: isImportingSub,
                onClose: { showSubSheet = false },
                onImport: runSubscriptionImport
            )
        }
        .alert(isPresented: $showResetAlert) {
            Alert(
                title: Text("Đặt lại tổng dung lượng?"),
                message: Text("Bộ đếm tổng MB/GB tích lũy sẽ trở về 0."),
                primaryButton: .destructive(Text("Đặt lại")) {
                    vpn.resetLifetime()
                },
                secondaryButton: .cancel(Text("Hủy"))
            )
        }
        .alert(item: $pendingDeleteProfile) { item in
            Alert(
                title: Text("Xóa máy chủ?"),
                message: Text("Bạn có chắc muốn xóa \"\(item.name)\" khỏi danh sách?"),
                primaryButton: .destructive(Text("Xóa")) {
                    deleteProfile(item.id)
                },
                secondaryButton: .cancel(Text("Hủy"))
            )
        }
    }

    // MARK: - Actions

    private func selectProfile(_ item: SavedProxyProfile) {
        var next = item.config
        next.enableUdp = config.enableUdp
        next.bypassLan = config.bypassLan
        next.dnsServer = config.dnsServer
        next.mtu = config.mtu
        next.bypassDomains = config.bypassDomains
        next.onDemandKeepAlive = config.onDemandKeepAlive
        next.blockAds = config.blockAds

        config = next
        SharedStore.saveConfig(config)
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
        } else {
            editingProfileId = nil
            editName = ""
            editProto = .socks5
            editRawUri = ""
            editHost = NetworkDiagnostics.detectWifiSubnet()?.suggestedGatewayIp ?? "192.168.43.1"
            editPortText = "1080"
            editUser = ""
            editPass = ""
        }
        showEditorSheet = true
    }

    private func commitEditorSave() {
        editorError = nil
        var newCfg = config
        var finalName = editName.trimmingCharacters(in: .whitespacesAndNewlines)

        if editProto.usesXrayCore {
            let rawTrimmed = editRawUri.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !rawTrimmed.isEmpty else {
                editorError = "Vui lòng dán link \(editProto.badge)"
                return
            }
            guard let parsed = NetworkDiagnostics.parseAnyProxyUri(rawTrimmed) else {
                editorError = "Link \(editProto.badge) không hợp lệ. Kiểm tra định dạng link."
                return
            }
            newCfg.protocolType = parsed.config.protocolType
            newCfg.rawUri = parsed.config.rawUri
            newCfg.host = parsed.config.host
            newCfg.port = parsed.config.port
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
            if finalName.isEmpty {
                finalName = "\(editProto.badge) \(host):\(String(port))"
            }
        }

        let savedProfile: SavedProxyProfile
        if let id = editingProfileId, let idx = profiles.firstIndex(where: { $0.id == id }) {
            savedProfile = SavedProxyProfile(id: id, name: finalName, config: newCfg)
            profiles[idx] = savedProfile
        } else {
            savedProfile = SavedProxyProfile(name: finalName, config: newCfg)
            profiles.insert(savedProfile, at: 0)
        }
        SharedStore.saveProfiles(profiles)
        config = newCfg
        SharedStore.saveConfig(config)
        vpn.telemetry.activePingMs = nil
        vpn.profilePings.removeValue(forKey: savedProfile.id)
        showEditorSheet = false
        vpn.infoBanner = "✓ Đã lưu máy chủ \(finalName)"
    }

    private func deleteProfile(_ id: UUID) {
        profiles.removeAll { $0.id == id }
        SharedStore.saveProfiles(profiles)
        vpn.profilePings.removeValue(forKey: id)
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
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            vpn.errorMessage = "Clipboard đang trống."
            return
        }

        // 1. Subscription URL detection (plain HTTPS/HTTP link with path)
        if NetworkDiagnostics.isLikelySubscriptionURL(trimmed) {
            subUrlText = trimmed
            subError = nil
            showSubSheet = true
            return
        }

        // 2. Single/multi share links or base64 subscription blob pasted directly
        let parsedList = NetworkChecker.parseSubscriptionText(trimmed)
        if !parsedList.isEmpty {
            profiles.insert(contentsOf: parsedList, at: 0)
            SharedStore.saveProfiles(profiles)
            if let first = parsedList.first {
                var next = first.config
                next.enableUdp = config.enableUdp
                next.bypassLan = config.bypassLan
                next.dnsServer = config.dnsServer
                next.mtu = config.mtu
                next.bypassDomains = config.bypassDomains
                next.onDemandKeepAlive = config.onDemandKeepAlive
                next.blockAds = config.blockAds
                config = next
                SharedStore.saveConfig(config)
            }
            vpn.errorMessage = nil
            vpn.infoBanner = "✓ Đã nhập \(parsedList.count) máy chủ từ Clipboard"
            return
        }

        // 3. Try raw URI (samples ip:port or http proxy manually)
        handleImportedUri(trimmed, source: "Clipboard")
    }

    private func handleImportedUri(_ raw: String, source: String) {
        let parsedList = NetworkChecker.parseSubscriptionText(raw)
        guard !parsedList.isEmpty else {
            vpn.errorMessage = "Không nhận diện được link từ \(source) (hỗ trợ vless://, vmess://, trojan://, ss://, hy2://, wg://, socks5://, http://)"
            return
        }
        profiles.insert(contentsOf: parsedList, at: 0)
        SharedStore.saveProfiles(profiles)
        if let first = parsedList.first {
            config = first.config
            SharedStore.saveConfig(config)
        }
        vpn.errorMessage = nil
        vpn.infoBanner = "✓ Đã nhập \(parsedList.count) máy chủ từ \(source)"
    }

    private func runSubscriptionImport() {
        subError = nil
        isImportingSub = true
        SharedStore.savedSubUrl = subUrlText.trimmingCharacters(in: .whitespacesAndNewlines)
        NetworkChecker.importSubscription(urlString: subUrlText) { result in
            isImportingSub = false
            switch result {
            case .success(let (list, quota)):
                SharedStore.savedSubQuota = quota
                // Preserve manual Proxyan Android profiles; replace old imported servers
                let localProxyan = profiles.filter { !$0.config.protocolType.usesXrayCore }
                profiles = list + localProxyan
                SharedStore.saveProfiles(profiles)
                if let first = list.first {
                    var next = first.config
                    next.enableUdp = config.enableUdp
                    next.bypassLan = config.bypassLan
                    next.dnsServer = config.dnsServer
                    next.mtu = config.mtu
                    next.bypassDomains = config.bypassDomains
                    next.onDemandKeepAlive = config.onDemandKeepAlive
                    next.blockAds = config.blockAds
                    config = next
                    SharedStore.saveConfig(config)
                }
                showSubSheet = false
                vpn.telemetry.activePingMs = nil
                vpn.infoBanner = "✓ Đã nhập \(list.count) máy chủ từ Subscription"
                vpn.pingAll(profiles: profiles)
            case .failure(let err):
                subError = err.localizedDescription
            }
        }
    }
}

// MARK: - TAB 1: HOME

private struct HomeTabView: View {
    @ObservedObject var vpn: VPNManager
    @ObservedObject var updater: UpdateChecker
    @Binding var config: ProxyConfigModel
    @Binding var profiles: [SavedProxyProfile]
    let xrayVersionText: String

    let onAdd: () -> Void
    let onSelect: (SavedProxyProfile) -> Void
    let onEdit: (SavedProxyProfile) -> Void
    let onDelete: (SavedProxyProfile) -> Void
    let onCopyLink: (SavedProxyProfile) -> Void
    let onPingProfile: (SavedProxyProfile) -> Void
    let onPingAll: () -> Void
    let onAutoDetectAndroid: () -> Void
    let onPaste: () -> Void
    let onShowQR: () -> Void
    let onShowSub: () -> Void
    let onResetLifetime: () -> Void
    let onClearLogs: () -> Void
    let onResetConnections: () -> Void

    @State private var searchText: String = ""
    @State private var sortByPing: Bool = false

    private var isConnected: Bool { vpn.status == .connected }
    private var isBusy: Bool { vpn.status == .connecting || vpn.status == .disconnecting || vpn.status == .reasserting }

    private var displayedProfiles: [SavedProxyProfile] {
        var list = profiles
        if !searchText.trimmingCharacters(in: .whitespaces).isEmpty {
            let q = searchText.lowercased()
            list = list.filter {
                $0.name.lowercased().contains(q) ||
                $0.config.host.lowercased().contains(q) ||
                $0.config.protocolType.badge.lowercased().contains(q)
            }
        }
        if sortByPing {
            list.sort { a, b in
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
        return list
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

    // Composite wrapper: only PowerCircleSection + TelemetryStatsStrip observe `vpn.telemetry`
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
            HStack(spacing: 6) {
                Text("MÁY CHỦ (\(profiles.count))")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(AppTheme.textSub)
                Spacer()
                if profiles.count > 1 {
                    Button(action: { sortByPing.toggle() }) {
                        Text(sortByPing ? "↕ Theo Ping" : "↕ Mặc định")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(sortByPing ? AppTheme.emerald : AppTheme.textSub)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(AppTheme.pillDark)
                            .cornerRadius(7)
                    }
                }
                Button(action: onPingAll) {
                    Text(vpn.isPingingAll ? "Đang đo..." : "⚡ Ping tất cả")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(AppTheme.cyanAccent)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(AppTheme.pillDark)
                        .cornerRadius(7)
                }
                .disabled(vpn.isPingingAll)
            }

            // Quick action row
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
                    Text("☁️ Sub")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 62, height: 34)
                        .background(AppTheme.pillDark)
                        .cornerRadius(8)
                }
            }

            if profiles.count >= 6 {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12))
                        .foregroundColor(AppTheme.textSub)
                    TextField("Tìm máy chủ theo tên / IP / giao thức...", text: $searchText)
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
                        onSelect: { onSelect(item) },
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
}

// MARK: - Isolated High-Frequency Leaf Views (Prevent whole-screen SwiftUI lag)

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

    var body: some View {
        VStack(spacing: 12) {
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
        }
    }
}

private struct TelemetryStatsStrip: View {
    @ObservedObject var telemetry: TelemetryModel
    let isConnected: Bool

    var body: some View {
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
    let onSelect: () -> Void
    let onEdit: () -> Void
    let onCopy: () -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Button(action: onSelect) {
                HStack(spacing: 10) {
                    Text(item.config.protocolType.badge)
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundColor(.white)
                        .frame(width: 46, height: 26)
                        .background(AppTheme.badgeColor(for: item.config.protocolType))
                        .cornerRadius(6)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.name)
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(.white)
                            .lineLimit(1)
                        Text("\(item.config.host):\(String(item.config.port))")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(AppTheme.textSub)
                            .lineLimit(1)
                    }
                    Spacer()

                    if let p = pingVal {
                        Text(p > 0 ? "\(p) ms" : "Lỗi")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundColor(p <= 0 ? .red : (p < 150 ? AppTheme.emerald : AppTheme.amber))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(AppTheme.bgDark)
                            .cornerRadius(5)
                    } else if active {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundColor(AppTheme.emerald)
                    }
                }
            }

            Button(action: onEdit) {
                Image(systemName: "pencil")
                    .font(.system(size: 12))
                    .foregroundColor(AppTheme.textSub)
                    .padding(5)
            }

            Button(action: onCopy) {
                Image(systemName: "doc.on.doc")
                    .font(.system(size: 12))
                    .foregroundColor(AppTheme.textSub)
                    .padding(5)
            }

            if canDelete {
                Button(action: onDelete) {
                    Image(systemName: "trash")
                        .font(.system(size: 12))
                        .foregroundColor(.red.opacity(0.8))
                        .padding(5)
                }
            }
        }
        .padding(10)
        .background(AppTheme.pillDark)
        .overlay(RoundedRectangle(cornerRadius: 11).stroke(active ? AppTheme.emerald : AppTheme.borderDark, lineWidth: active ? 1.5 : 1))
        .cornerRadius(11)
    }
}

// MARK: - TAB 2: ROUTING (Observes VPNManager only for status banner, never telemetry)

private struct RoutingTabView: View {
    @Binding var config: ProxyConfigModel
    @ObservedObject var vpn: VPNManager

    var body: some View {
        ZStack {
            AppTheme.bgDark.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Quy tắc & Định tuyến")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundColor(.white)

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

                        Toggle("Chặn quảng cáo & tracker (AdBlock Xray)", isOn: $config.blockAds)
                            .font(.system(size: 14))
                            .foregroundColor(.white)
                            .onChange(of: config.blockAds) { _ in SharedStore.saveConfig(config) }
                    }
                    .padding(14)
                    .background(AppTheme.cardDark)
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppTheme.borderDark, lineWidth: 1))
                    .cornerRadius(14)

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
                    }
                    .padding(14)
                    .background(AppTheme.cardDark)
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppTheme.borderDark, lineWidth: 1))
                    .cornerRadius(14)

                    VStack(alignment: .leading, spacing: 10) {
                        Text("KÍCH THƯỚC GÓI MTU (MẶC ĐỊNH: 1500)")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(AppTheme.textSub)

                        HStack(spacing: 8) {
                            ForEach([1280, 1400, 1500, 9000], id: \.self) { val in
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
                    }
                    .padding(14)
                    .background(AppTheme.cardDark)
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppTheme.borderDark, lineWidth: 1))
                    .cornerRadius(14)

                    VStack(alignment: .leading, spacing: 8) {
                        Text("TÊN MIỀN BỎ QUA PROXY (XRAY & HTTP)")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(AppTheme.textSub)

                        TextField("captive.apple.com, *.local", text: $config.bypassDomains)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                            .padding(10)
                            .background(AppTheme.pillDark)
                            .cornerRadius(8)
                            .foregroundColor(.white)
                            .onChange(of: config.bypassDomains) { _ in SharedStore.saveConfig(config) }

                        Text("Sau khi đổi Quy tắc / DNS / MTU, hãy Ngắt kết nối rồi Kết nối lại để áp dụng.")
                            .font(.system(size: 11))
                            .foregroundColor(AppTheme.textSub)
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

// MARK: - TAB 3: SETTINGS & LOGS

private struct SettingsTabView: View {
    @ObservedObject var vpn: VPNManager
    @ObservedObject var updater: UpdateChecker
    @Binding var config: ProxyConfigModel
    let xrayVersionText: String
    let onResetLifetime: () -> Void
    let onResetConnections: () -> Void

    @State private var subQuota: SubscriptionQuota? = SharedStore.savedSubQuota

    var body: some View {
        ZStack {
            AppTheme.bgDark.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Cài đặt & Nhật ký")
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

                    // Subscription Quota card (if header was present)
                    if let q = subQuota {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("HẠN MỨC SUBSCRIPTION")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(AppTheme.textSub)
                            if let total = q.total, total > 0 {
                                let used = (q.upload ?? 0) + (q.download ?? 0)
                                Text("Đã dùng: \(SharedStore.formatBytes(used)) / \(SharedStore.formatBytes(total))")
                                    .font(.system(size: 13, weight: .bold, design: .monospaced))
                                    .foregroundColor(.white)
                            }
                            if let exp = q.expireEpoch, exp > 0 {
                                let date = Date(timeIntervalSince1970: exp)
                                Text("Hết hạn: \(DateFormatter.localizedString(from: date, dateStyle: .short, timeStyle: .none))")
                                    .font(.system(size: 12))
                                    .foregroundColor(AppTheme.cyanAccent)
                            }
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(AppTheme.cardDark)
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppTheme.borderDark, lineWidth: 1))
                        .cornerRadius(14)
                    }

                    // Separate telemetry card so only this section updates on 2s tick
                    SettingsTrafficCard(telemetry: vpn.telemetry, onResetLifetime: onResetLifetime)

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
        .onAppear {
            subQuota = SharedStore.savedSubQuota
        }
    }
}

private struct SettingsTrafficCard: View {
    @ObservedObject var telemetry: TelemetryModel
    let onResetLifetime: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("THỐNG KÊ DUNG LƯỢNG")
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
        }
        .padding(14)
        .background(AppTheme.cardDark)
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppTheme.borderDark, lineWidth: 1))
        .cornerRadius(14)
    }
}

// MARK: - MODALS (Server Editor & Subscription Importer)

private struct ServerEditorModal: View {
    let editingProfileId: UUID?
    @Binding var editName: String
    @Binding var editProto: ProxyProtocol
    @Binding var editRawUri: String
    @Binding var editHost: String
    @Binding var editPortText: String
    @Binding var editUser: String
    @Binding var editPass: String
    @Binding var editorError: String?
    let onCancel: () -> Void
    let onSave: () -> Void

    private var parsedPreview: (name: String?, config: ProxyConfigModel)? {
        let trimmed = editRawUri.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return NetworkDiagnostics.parseAnyProxyUri(trimmed)
    }

    var body: some View {
        ZStack {
            AppTheme.bgDark.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text(editingProfileId == nil ? "Thêm máy chủ VPN / Proxy" : "Sửa máy chủ")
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

                    // Scrollable protocol pills: fits cleanly on 375pt iPhone 7 Plus
                    VStack(alignment: .leading, spacing: 6) {
                        Text("GIAO THỨC")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(AppTheme.textSub)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(ProxyProtocol.allCases) { p in
                                    Button(action: {
                                        editProto = p
                                        if p == .socks5 && editPortText == "8080" { editPortText = "1080" }
                                        if p == .http && editPortText == "1080" { editPortText = "8080" }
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
                        Text("Dán link \(editProto.badge):")
                            .font(.system(size: 12))
                            .foregroundColor(AppTheme.textSub)

                        TextField("vless://, vmess://, trojan://, ss://, hy2://, wg://...", text: $editRawUri)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                            .padding(10)
                            .background(AppTheme.pillDark)
                            .cornerRadius(8)
                            .foregroundColor(.white)
                            .onChange(of: editRawUri) { _ in editorError = nil }

                        if let preview = parsedPreview {
                            Text("✓ Nhận diện: \(preview.config.protocolType.badge) • \(preview.config.host):\(String(preview.config.port))")
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .foregroundColor(AppTheme.emerald)
                        }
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
    }
}

private struct SubscriptionModal: View {
    @Binding var subUrlText: String
    @Binding var subError: String?
    let isImportingSub: Bool
    let onClose: () -> Void
    let onImport: () -> Void

    var body: some View {
        ZStack {
            AppTheme.bgDark.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Nhập Subscription URL")
                        .font(.headline)
                        .foregroundColor(.white)
                    Spacer()
                    Button("Đóng", action: onClose)
                        .foregroundColor(AppTheme.textSub)
                }

                Text("Hỗ trợ đầy đủ link Sub của Shadowrocket / Happ / v2RayTun (VLESS, VMess, Trojan, Shadowsocks, Hysteria2, WireGuard, SOCKS5, HTTP — base64 hoặc text thường).")
                    .font(.system(size: 12))
                    .foregroundColor(AppTheme.textSub)

                TextField("https://example.com/api/v1/client/subscribe?token=...", text: $subUrlText)
                    .keyboardType(.URL)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                    .padding(10)
                    .background(AppTheme.pillDark)
                    .cornerRadius(8)
                    .foregroundColor(.white)
                    .onChange(of: subUrlText) { _ in subError = nil }

                if let err = subError, !err.isEmpty {
                    Text("⚠ \(err)")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.red)
                }

                Button(action: onImport) {
                    Text(isImportingSub ? "Đang tải máy chủ..." : "Tải & Nhập danh sách máy chủ")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .background(isImportingSub ? AppTheme.pillDark : AppTheme.primaryBlue)
                        .cornerRadius(12)
                }
                .disabled(isImportingSub || subUrlText.trimmingCharacters(in: .whitespaces).isEmpty)

                Spacer()
            }
            .padding(18)
        }
    }
}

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
    return next
}

private enum ContentAlert: Identifiable {
    case resetTraffic
    case deleteProfile(SavedProxyProfile)

    var id: String {
        switch self {
        case .resetTraffic:
            return "reset_traffic"
        case .deleteProfile(let p):
            return "del_profile_\(p.id.uuidString)"
        }
    }
}

private enum ServerGroupFilter: Equatable {
    case all
    case manual
    case sub(UUID)
}

// MARK: - Root ContentView (only low-frequency VPNManager state observed here)

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var vpn = VPNManager()
    @StateObject private var updater = UpdateChecker()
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
    @State private var editorError: String? = nil

    @State private var showQRScanner = false
    @State private var qrShareProfile: SavedProxyProfile? = nil

    @State private var showSubSheet = false
    @State private var subNameInput: String = ""
    @State private var subUrlInput: String = ""
    @State private var subError: String? = nil
    @State private var isImportingSub = false
    @State private var refreshingSubId: UUID? = nil

    @State private var activeAlert: ContentAlert? = nil
    @State private var xrayVersionText: String = "Xray-core v26"

    var body: some View {
        TabView(selection: $selectedTab) {
            HomeTabView(
                vpn: vpn,
                updater: updater,
                config: $config,
                profiles: $profiles,
                subGroups: subGroups,
                isRefreshingSub: isImportingSub,
                onAdd: { openEditor(for: nil) },
                onSelect: { item in selectProfile(item) },
                onEdit: { item in openEditor(for: item) },
                onDelete: { item in activeAlert = .deleteProfile(item) },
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
                        refreshAllSubscriptions()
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
                onApplyNow: {
                    vpn.switchAndReconnect(config: config)
                    vpn.infoBanner = "↻ Đang kết nối lại để áp dụng Quy tắc mới..."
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
                config: $config,
                subGroups: subGroups,
                xrayVersionText: xrayVersionText,
                onResetLifetime: { activeAlert = .resetTraffic },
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
                onRefreshAll: refreshAllSubscriptions,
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
            }
        }
    }

    // MARK: - Actions

    private func toggleRoutingModeQuick() {
        config.routingMode = (config.routingMode == .global) ? .bypassVN : .global
        SharedStore.saveConfig(config)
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
            let old = profiles[idx]
            savedProfile = SavedProxyProfile(
                id: id,
                name: finalName,
                config: newCfg,
                subscriptionId: old.subscriptionId,
                groupName: old.groupName
            )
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

        // 1. Subscription URL detection (supports both V2Ray & Clash YAML URLs)
        if NetworkDiagnostics.isLikelySubscriptionURL(trimmed) {
            subUrlInput = trimmed
            subNameInput = ""
            subError = nil
            showSubSheet = true
            return
        }

        // 2. Single/multi share links, base64 blob, OR Clash YAML `proxies:` pasted/scanned directly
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

    // MARK: - Multi-Subscription Management (Preserves 100% of manual nodes!)

    private func addNewSubscription() {
        let cleanUrl = subUrlInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanUrl.isEmpty else { return }
        subError = nil

        // Reuse existing group if user enters an already-saved URL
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

    private func refreshAllSubscriptions() {
        guard !isImportingSub, !subGroups.isEmpty else { return }
        subError = nil
        isImportingSub = true

        let snapshot = subGroups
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
            if resultsByGroup.isEmpty, let err = lastErr {
                subError = err
                vpn.errorMessage = err
            } else {
                vpn.infoBanner = "✓ Đã cập nhật \(totalImported) máy chủ từ \(resultsByGroup.count)/\(snapshot.count) gói Sub"
                vpn.pingAll(profiles: profiles)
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
        let updatedGroup = SubscriptionGroup(
            id: groupId,
            name: name,
            url: url,
            updatedAtEpoch: Date().timeIntervalSince1970,
            quota: quota,
            nodeCount: importedProfiles.count
        )
        if let idx = subGroups.firstIndex(where: { $0.id == groupId }) {
            subGroups[idx] = updatedGroup
        } else {
            subGroups.append(updatedGroup)
        }
        SharedStore.saveSubscriptionGroups(subGroups)

        // Preserve ALL manual nodes (both Xray & Proxyan SOCKS5/HTTP) and all OTHER subscription groups!
        let preserved = profiles.filter { $0.subscriptionId != groupId }
        profiles = importedProfiles + preserved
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

    let onAdd: () -> Void
    let onSelect: (SavedProxyProfile) -> Void
    let onEdit: (SavedProxyProfile) -> Void
    let onDelete: (SavedProxyProfile) -> Void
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
        if !searchText.trimmingCharacters(in: .whitespaces).isEmpty {
            let q = searchText.lowercased()
            list = list.filter {
                $0.name.lowercased().contains(q) ||
                $0.config.host.lowercased().contains(q) ||
                $0.config.protocolType.badge.lowercased().contains(q) ||
                ($0.groupName?.lowercased().contains(q) ?? false)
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
                Text("MÁY CHỦ (\(displayedProfiles.count))")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(AppTheme.textSub)
                Spacer()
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
                    Text(subGroups.isEmpty ? "☁️ Sub" : "☁️ Sub (\(subGroups.count))")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 9)
                        .frame(height: 34)
                        .background(AppTheme.pillDark)
                        .cornerRadius(8)
                }
            }

            // Subscription & Manual group filter bar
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
                        onSelect: { onSelect(item) },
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

            if let prof = activeProfile {
                Text(prof.name)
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
    let onShowQR: () -> Void
    let onEdit: () -> Void
    let onCopy: () -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Button(action: onSelect) {
                HStack(spacing: 9) {
                    Text(item.config.protocolType.badge)
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundColor(.white)
                        .frame(width: 44, height: 26)
                        .background(AppTheme.badgeColor(for: item.config.protocolType))
                        .cornerRadius(6)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.name)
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
                        }
                    }
                    Spacer(minLength: 2)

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
                    .font(.system(size: 12))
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
        .padding(10)
        .background(AppTheme.pillDark)
        .overlay(RoundedRectangle(cornerRadius: 11).stroke(active ? AppTheme.emerald : AppTheme.borderDark, lineWidth: active ? 1.5 : 1))
        .cornerRadius(11)
    }
}

// MARK: - TAB 2: ROUTING (Observes VPNManager only for status & activeTunnelConfig, never telemetry)

private struct RoutingTabView: View {
    @Binding var config: ProxyConfigModel
    @ObservedObject var vpn: VPNManager
    let onApplyNow: () -> Void

    private var hasUnappliedChanges: Bool {
        guard vpn.status == .connected, let running = vpn.activeTunnelConfig else {
            return false
        }
        return config.hasRoutingDiff(from: running)
    }

    var body: some View {
        ZStack {
            AppTheme.bgDark.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Quy tắc & Định tuyến")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundColor(.white)

                    // 1-Tap Reconnect Banner when routing rules changed while connected
                    if hasUnappliedChanges {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Quy tắc đã thay đổi")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundColor(.white)
                                Text("Bấm Áp dụng ngay để khởi động lại đường hầm với quy tắc mới.")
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

                    // Smart Routing Mode Card (Global vs Bypass VN)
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
                    }
                    .padding(14)
                    .background(AppTheme.cardDark)
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppTheme.borderDark, lineWidth: 1))
                    .cornerRadius(14)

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

                        Toggle("Chặn quảng cáo & tracker (AdBlock Quốc tế + VN)", isOn: $config.blockAds)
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
                        Text("TÊN MIỀN BỎ QUA TÙY CHỈNH (XRAY & HTTP)")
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
    let subGroups: [SubscriptionGroup]
    let xrayVersionText: String
    let onResetLifetime: () -> Void
    let onResetConnections: () -> Void

    private var groupsWithQuota: [SubscriptionGroup] {
        subGroups.filter { $0.quota != nil }
    }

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

                    // Subscription Quota card (supports multiple subscriptions)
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

                    // Add new subscription card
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

                    // Existing subscriptions list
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

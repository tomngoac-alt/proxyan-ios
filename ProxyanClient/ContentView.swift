import NetworkExtension
import SwiftUI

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

    @State private var showQRScanner = false
    @State private var showSubSheet = false
    @State private var subUrlText: String = SharedStore.savedSubUrl
    @State private var isImportingSub = false
    @State private var showResetAlert = false
    @State private var xrayVersionText: String = "Xray-core v26"

    // Theme Palette (Shadowrocket / Happ Dark OLED)
    private let bgDark = Color(red: 0.04, green: 0.05, blue: 0.08)
    private let cardDark = Color(red: 0.08, green: 0.10, blue: 0.14)
    private let pillDark = Color(red: 0.13, green: 0.16, blue: 0.22)
    private let borderDark = Color(red: 0.16, green: 0.20, blue: 0.27)
    private let primaryBlue = Color(red: 0.18, green: 0.50, blue: 0.95)
    private let emerald = Color(red: 0.06, green: 0.74, blue: 0.51)
    private let cyanAccent = Color(red: 0.22, green: 0.75, blue: 0.98)
    private let purpleAccent = Color(red: 0.58, green: 0.35, blue: 0.96)
    private let amber = Color(red: 0.96, green: 0.62, blue: 0.04)
    private let textSub = Color(red: 0.60, green: 0.64, blue: 0.70)

    private var isConnected: Bool { vpn.status == .connected }
    private var isBusy: Bool { vpn.status == .connecting || vpn.status == .disconnecting || vpn.status == .reasserting }

    var body: some View {
        TabView(selection: $selectedTab) {
            homeTab
                .tabItem {
                    Image(systemName: "bolt.shield.fill")
                    Text("Trang chủ")
                }
                .tag(0)

            routingTab
                .tabItem {
                    Image(systemName: "arrow.triangle.branch")
                    Text("Quy tắc")
                }
                .tag(1)

            settingsTab
                .tabItem {
                    Image(systemName: "gearshape.fill")
                    Text("Cài đặt")
                }
                .tag(2)
        }
        .accentColor(cyanAccent)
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
            serverEditorModal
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
                        .background(Color.black.opacity(0.7))
                        .cornerRadius(10)
                        .padding()
                }
            }
        }
        .sheet(isPresented: $showSubSheet) {
            subscriptionModal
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
    }

    private func badgeColor(for proto: ProxyProtocol) -> Color {
        switch proto {
        case .vless: return purpleAccent
        case .vmess: return primaryBlue
        case .trojan: return amber
        case .shadowsocks: return Color(red: 0.08, green: 0.65, blue: 0.65)
        case .socks5: return emerald
        case .http: return cyanAccent
        }
    }

    // =========================================================================
    // MARK: - TAB 1: HOME (Shadowrocket / Happ / v2RayTun Style)
    // =========================================================================

    private var homeTab: some View {
        ZStack {
            bgDark.ignoresSafeArea()
            ScrollView {
                LazyVStack(spacing: 14) {
                    homeHeader
                    if let upd = updater.availableUpdate {
                        updateBannerCard(upd)
                    }
                    powerHeroCard
                    publicIpBar
                    serverListCard
                }
                .padding(14)
            }
        }
    }

    private func updateBannerCard(_ info: AppUpdateInfo) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("✨ Có bản cập nhật mới v\(info.version)")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(.white)
                Spacer()
                Button("Đóng") { updater.availableUpdate = nil }
                    .font(.system(size: 11))
                    .foregroundColor(textSub)
            }
            HStack(spacing: 8) {
                Button(action: { updater.installWithTrollStore(info) }) {
                    Text("🚀 Cài bằng TrollStore")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 34)
                        .background(emerald)
                        .cornerRadius(8)
                }
                Button(action: { updater.downloadInSafari(info) }) {
                    Text("⬇ Tải .ipa")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 96, height: 34)
                        .background(primaryBlue)
                        .cornerRadius(8)
                }
            }
        }
        .padding(12)
        .background(cardDark)
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(emerald, lineWidth: 1.2))
        .cornerRadius(14)
    }

    private var homeHeader: some View {
        HStack(spacing: 8) {
            Text("Proxyan")
                .font(.system(size: 24, weight: .bold))
                .foregroundColor(.white)
            Text("v\(updater.currentVersion)")
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(cyanAccent)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(pillDark)
                .cornerRadius(6)
            Spacer()
            Text(String(format: "%.1f MB", vpn.appRamMB))
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundColor(textSub)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(pillDark)
                .cornerRadius(8)
            Button(action: { openEditor(for: nil) }) {
                Image(systemName: "plus")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 32, height: 32)
                    .background(primaryBlue)
                    .cornerRadius(9)
            }
        }
    }

    private var powerHeroCard: some View {
        VStack(spacing: 14) {
            Button(action: {
                vpn.toggle(config: config)
            }) {
                ZStack {
                    Circle()
                        .fill((isConnected ? emerald : (isBusy ? amber : primaryBlue)).opacity(0.16))
                        .frame(width: 154, height: 154)

                    Circle()
                        .stroke(isConnected ? emerald : (isBusy ? amber : primaryBlue), lineWidth: 3)
                        .frame(width: 134, height: 134)

                    Circle()
                        .fill(
                            LinearGradient(
                                gradient: Gradient(colors: isConnected
                                    ? [emerald, Color(red: 0.03, green: 0.52, blue: 0.38)]
                                    : (isBusy
                                        ? [amber, Color(red: 0.78, green: 0.45, blue: 0.02)]
                                        : [primaryBlue, Color(red: 0.10, green: 0.32, blue: 0.74)])),
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 120, height: 120)

                    VStack(spacing: 6) {
                        Image(systemName: "power")
                            .font(.system(size: 34, weight: .bold))
                            .foregroundColor(.white)
                        Text(isConnected ? SharedStore.formatDuration(vpn.connectedSeconds) : (isBusy ? "Đang nối..." : "Kết nối"))
                            .font(.system(size: 13, weight: .bold, design: .monospaced))
                            .foregroundColor(.white)
                    }
                }
            }
            .disabled(isBusy)
            .padding(.top, 4)

            HStack(spacing: 6) {
                Text(config.protocolType.badge)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(badgeColor(for: config.protocolType))
                    .cornerRadius(5)

                Text("\(config.host):\(String(config.port))")
                    .font(.system(size: 13, weight: .bold, design: .monospaced))
                    .foregroundColor(.white)
                    .lineLimit(1)

                if let ms = vpn.pingMs {
                    Text("• \(ms) ms")
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundColor(ms < 120 ? emerald : amber)
                }
            }

            HStack(spacing: 8) {
                VStack(spacing: 2) {
                    Text("TỐC ĐỘ ↑")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundColor(textSub)
                    Text("\(SharedStore.formatBytes(vpn.speedUp))/s")
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundColor(cyanAccent)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(pillDark)
                .cornerRadius(9)

                VStack(spacing: 2) {
                    Text("TỐC ĐỘ ↓")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundColor(textSub)
                    Text("\(SharedStore.formatBytes(vpn.speedDown))/s")
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundColor(emerald)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(pillDark)
                .cornerRadius(9)

                VStack(spacing: 2) {
                    Text("TỔNG DÙNG")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundColor(textSub)
                    Text(SharedStore.formatBytes(vpn.lifetimeUp + vpn.lifetimeDown))
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundColor(.white)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(pillDark)
                .cornerRadius(9)
            }

            if let banner = vpn.infoBanner, !banner.isEmpty {
                Text(banner)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(emerald)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if let err = vpn.errorMessage, !err.isEmpty {
                Text("Lỗi: \(err)")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(14)
        .background(cardDark)
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(borderDark, lineWidth: 1))
        .cornerRadius(16)
    }

    private var publicIpBar: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("IP HIỆN TẠI")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(textSub)
                if vpn.isCheckingIp {
                    Text("Đang kiểm tra IP...")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(cyanAccent)
                } else if let err = vpn.ipCheckError {
                    Text(err)
                        .font(.system(size: 12))
                        .foregroundColor(amber)
                } else if let info = vpn.publicIp {
                    Text("\(info.ip) • \(info.country)")
                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                        .foregroundColor(emerald)
                    if !info.isp.isEmpty {
                        Text(info.isp)
                            .font(.system(size: 11))
                            .foregroundColor(textSub)
                    }
                } else {
                    Text("Bấm Kiểm tra để xem IP đầu ra")
                        .font(.system(size: 12))
                        .foregroundColor(textSub)
                }
            }
            Spacer()
            Button(action: { vpn.checkPublicIp() }) {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 36, height: 36)
                    .background(pillDark)
                    .cornerRadius(9)
            }
            .disabled(vpn.isCheckingIp)
        }
        .padding(12)
        .background(cardDark)
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(borderDark, lineWidth: 1))
        .cornerRadius(14)
    }

    private var serverListCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("MÁY CHỦ (\(profiles.count))")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(textSub)
                Spacer()
                Button(action: { vpn.pingAll(profiles: profiles) }) {
                    Text(vpn.isPingingAll ? "Đang đo..." : "⚡ Ping tất cả")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(cyanAccent)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(pillDark)
                        .cornerRadius(7)
                }
                .disabled(vpn.isPingingAll)
            }

            HStack(spacing: 6) {
                Button(action: autoDetectAndroidHotspot) {
                    Text("🔍 Android")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 34)
                        .background(pillDark)
                        .cornerRadius(8)
                }

                Button(action: pasteFromClipboard) {
                    Text("📋 Dán")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 62, height: 34)
                        .background(pillDark)
                        .cornerRadius(8)
                }

                Button(action: { showQRScanner = true }) {
                    Text("📷 QR")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 58, height: 34)
                        .background(pillDark)
                        .cornerRadius(8)
                }

                Button(action: { showSubSheet = true }) {
                    Text("☁️ Sub")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 62, height: 34)
                        .background(pillDark)
                        .cornerRadius(8)
                }
            }

            LazyVStack(spacing: 8) {
                ForEach(profiles) { item in
                let active = (item.config.protocolType == config.protocolType &&
                              item.config.host == config.host &&
                              item.config.port == config.port &&
                              item.config.rawUri == config.rawUri)
                let pingVal = vpn.profilePings[item.id]

                HStack(spacing: 8) {
                    Button(action: {
                        selectProfile(item)
                    }) {
                        HStack(spacing: 10) {
                            Text(item.config.protocolType.badge)
                                .font(.system(size: 9, weight: .bold, design: .monospaced))
                                .foregroundColor(.white)
                                .frame(width: 44, height: 26)
                                .background(badgeColor(for: item.config.protocolType))
                                .cornerRadius(6)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.name)
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundColor(.white)
                                    .lineLimit(1)
                                Text("\(item.config.host):\(String(item.config.port))")
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(textSub)
                                    .lineLimit(1)
                            }
                            Spacer()

                            if let p = pingVal {
                                Text(p > 0 ? "\(p) ms" : "Lỗi")
                                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                                    .foregroundColor(p <= 0 ? .red : (p < 150 ? emerald : amber))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 3)
                                    .background(bgDark)
                                    .cornerRadius(5)
                            } else if active {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundColor(emerald)
                            }
                        }
                    }

                    Button(action: { openEditor(for: item) }) {
                        Image(systemName: "pencil")
                            .font(.system(size: 12))
                            .foregroundColor(textSub)
                            .padding(5)
                    }

                    Button(action: {
                        let uri = item.config.toShareLink(name: item.name)
                        UIPasteboard.general.string = uri
                        vpn.infoBanner = "✓ Đã copy link cấu hình"
                    }) {
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 12))
                            .foregroundColor(textSub)
                            .padding(5)
                    }

                    if profiles.count > 1 {
                        Button(action: { deleteProfile(item.id) }) {
                            Image(systemName: "trash")
                                .font(.system(size: 12))
                                .foregroundColor(.red.opacity(0.8))
                                .padding(5)
                        }
                    }
                }
                .padding(10)
                .background(pillDark)
                .overlay(RoundedRectangle(cornerRadius: 11).stroke(active ? emerald : borderDark, lineWidth: active ? 1.5 : 1))
                .cornerRadius(11)
                }
            }
        }
        .padding(14)
        .background(cardDark)
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(borderDark, lineWidth: 1))
        .cornerRadius(14)
    }

    // =========================================================================
    // MARK: - TAB 2: ROUTING (Shadowrocket / Happ Style)
    // =========================================================================

    private var routingTab: some View {
        ZStack {
            bgDark.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Quy tắc & Định tuyến")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundColor(.white)

                    VStack(alignment: .leading, spacing: 12) {
                        Text("CHẾ ĐỘ ĐƯỜNG HẦM (TUNNEL)")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(textSub)

                        Toggle("Chuyển tiếp UDP (Game / DNS / QUIC)", isOn: $config.enableUdp)
                            .font(.system(size: 14))
                            .foregroundColor(.white)
                            .onChange(of: config.enableUdp) { _ in SharedStore.saveConfig(config) }

                        Toggle("Bỏ qua mạng LAN nội bộ (Chống loop Hotspot)", isOn: $config.bypassLan)
                            .font(.system(size: 14))
                            .foregroundColor(.white)
                            .onChange(of: config.bypassLan) { _ in SharedStore.saveConfig(config) }
                    }
                    .padding(14)
                    .background(cardDark)
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(borderDark, lineWidth: 1))
                    .cornerRadius(14)

                    VStack(alignment: .leading, spacing: 10) {
                        Text("MÁY CHỦ DNS")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(textSub)

                        TextField("1.1.1.1, 8.8.8.8", text: $config.dnsServer)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                            .padding(10)
                            .background(pillDark)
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
                    .background(cardDark)
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(borderDark, lineWidth: 1))
                    .cornerRadius(14)

                    VStack(alignment: .leading, spacing: 10) {
                        Text("KÍCH THƯỚC GÓI MTU (MẶC ĐỊNH: 1500)")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(textSub)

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
                                        .background(config.mtu == val ? primaryBlue : pillDark)
                                        .cornerRadius(8)
                                }
                            }
                        }
                    }
                    .padding(14)
                    .background(cardDark)
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(borderDark, lineWidth: 1))
                    .cornerRadius(14)

                    VStack(alignment: .leading, spacing: 8) {
                        Text("TÊN MIỀN BỎ QUA PROXY (HTTP MODE)")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(textSub)

                        TextField("captive.apple.com, *.local", text: $config.bypassDomains)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                            .padding(10)
                            .background(pillDark)
                            .cornerRadius(8)
                            .foregroundColor(.white)
                            .onChange(of: config.bypassDomains) { _ in SharedStore.saveConfig(config) }

                        Text("Sau khi đổi Quy tắc / DNS / MTU, hãy Ngắt kết nối rồi Kết nối lại để áp dụng.")
                            .font(.system(size: 11))
                            .foregroundColor(textSub)
                    }
                    .padding(14)
                    .background(cardDark)
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(borderDark, lineWidth: 1))
                    .cornerRadius(14)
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
                .background(config.dnsServer == servers ? primaryBlue : pillDark)
                .cornerRadius(8)
        }
    }

    // =========================================================================
    // MARK: - TAB 3: SETTINGS & LOGS
    // =========================================================================

    private var settingsTab: some View {
        ZStack {
            bgDark.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Cài đặt & Nhật ký")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundColor(.white)

                    VStack(alignment: .leading, spacing: 12) {
                        Text("ỨNG DỤNG")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(textSub)

                        Toggle("Tự giữ kết nối khi khóa máy (On-Demand)", isOn: $config.onDemandKeepAlive)
                            .font(.system(size: 14))
                            .foregroundColor(.white)
                            .onChange(of: config.onDemandKeepAlive) { _ in SharedStore.saveConfig(config) }

                        Toggle("Tự kiểm tra IP sau khi kết nối", isOn: $vpn.autoCheckIpOnConnect)
                            .font(.system(size: 14))
                            .foregroundColor(.white)
                    }
                    .padding(14)
                    .background(cardDark)
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(borderDark, lineWidth: 1))
                    .cornerRadius(14)

                    // Auto-Updater Card
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("CẬP NHẬT ỨNG DỤNG (v\(updater.currentVersion))")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(textSub)
                            Spacer()
                            Button(action: { updater.checkForUpdates(silent: false) }) {
                                Text(updater.isChecking ? "Đang kiểm tra..." : "🔄 Kiểm tra ngay")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundColor(cyanAccent)
                            }
                            .disabled(updater.isChecking)
                        }

                        if !updater.statusText.isEmpty {
                            Text(updater.statusText)
                                .font(.system(size: 12))
                                .foregroundColor(updater.availableUpdate != nil ? emerald : textSub)
                        }

                        if let upd = updater.availableUpdate {
                            HStack(spacing: 8) {
                                Button(action: { updater.installWithTrollStore(upd) }) {
                                    Text("🚀 Cài bằng TrollStore")
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundColor(.white)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 36)
                                        .background(emerald)
                                        .cornerRadius(8)
                                }
                                Button(action: { updater.downloadInSafari(upd) }) {
                                    Text("⬇ Tải file .ipa")
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundColor(.white)
                                        .frame(width: 112, height: 36)
                                        .background(primaryBlue)
                                        .cornerRadius(8)
                                }
                            }
                        }
                    }
                    .padding(14)
                    .background(cardDark)
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(borderDark, lineWidth: 1))
                    .cornerRadius(14)

                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("THỐNG KÊ DUNG LƯỢNG")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(textSub)
                            Spacer()
                            Button("Đặt lại tổng") { showResetAlert = true }
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(.red)
                        }

                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Phiên hiện tại")
                                    .font(.system(size: 11))
                                    .foregroundColor(textSub)
                                Text(SharedStore.formatBytes(vpn.sessionUp + vpn.sessionDown))
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundColor(.white)
                                Text("↑ \(SharedStore.formatBytes(vpn.sessionUp))  ↓ \(SharedStore.formatBytes(vpn.sessionDown))")
                                    .font(.system(size: 11))
                                    .foregroundColor(textSub)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text("Tổng tích lũy")
                                    .font(.system(size: 11))
                                    .foregroundColor(textSub)
                                Text(SharedStore.formatBytes(vpn.lifetimeUp + vpn.lifetimeDown))
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundColor(emerald)
                                Text("↑ \(SharedStore.formatBytes(vpn.lifetimeUp))  ↓ \(SharedStore.formatBytes(vpn.lifetimeDown))")
                                    .font(.system(size: 11))
                                    .foregroundColor(textSub)
                            }
                        }
                    }
                    .padding(14)
                    .background(cardDark)
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(borderDark, lineWidth: 1))
                    .cornerRadius(14)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("LÕI & CHẨN ĐOÁN HỆ THỐNG")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(textSub)

                        Text("Core: Xray \(xrayVersionText) + hev-socks5-tunnel")
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundColor(emerald)
                        let wifi = NetworkDiagnostics.detectWifiSubnet()
                        Text("Wi-Fi iPhone: \(wifi?.deviceIp ?? "Đang dùng 4G / Chưa nối Wi-Fi")")
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundColor(.white)
                        Text("Gateway Hotspot: \(wifi?.suggestedGatewayIp ?? "--")")
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundColor(cyanAccent)
                        Text("Ngắt gần nhất: \(vpn.lastDisconnectReason)")
                            .font(.system(size: 12))
                            .foregroundColor(textSub)
                    }
                    .padding(14)
                    .background(cardDark)
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(borderDark, lineWidth: 1))
                    .cornerRadius(14)

                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("NHẬT KÝ HOẠT ĐỘNG")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(textSub)
                            Spacer()
                            Button("Copy") {
                                UIPasteboard.general.string = vpn.logText
                                vpn.infoBanner = "✓ Đã copy nhật ký"
                            }
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(cyanAccent)

                            Button("Xóa") { vpn.clearLogs() }
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(.red)
                                .padding(.leading, 10)
                        }

                        Text(vpn.logText)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(textSub)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(14)
                    .background(cardDark)
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(borderDark, lineWidth: 1))
                    .cornerRadius(14)
                }
                .padding(14)
            }
        }
    }

    // =========================================================================
    // MARK: - MODALS (Server Editor & Subscription Importer)
    // =========================================================================

    private var serverEditorModal: some View {
        ZStack {
            bgDark.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text(editingProfileId == nil ? "Thêm máy chủ VPN / Proxy" : "Sửa máy chủ")
                            .font(.headline)
                            .foregroundColor(.white)
                        Spacer()
                        Button("Hủy") { showEditorSheet = false }
                            .foregroundColor(textSub)
                    }

                    TextField("Tên gợi nhớ", text: $editName)
                        .padding(10)
                        .background(pillDark)
                        .cornerRadius(8)
                        .foregroundColor(.white)

                    Picker("Loại", selection: $editProto) {
                        Text("VLESS").tag(ProxyProtocol.vless)
                        Text("VMess").tag(ProxyProtocol.vmess)
                        Text("Trojan").tag(ProxyProtocol.trojan)
                        Text("SS").tag(ProxyProtocol.shadowsocks)
                        Text("SOCKS5").tag(ProxyProtocol.socks5)
                        Text("HTTP").tag(ProxyProtocol.http)
                    }
                    .pickerStyle(SegmentedPickerStyle())
                    .onChange(of: editProto) { p in
                        if p == .socks5 && editPortText == "8080" { editPortText = "1080" }
                        if p == .http && editPortText == "1080" { editPortText = "8080" }
                    }

                    if editProto.usesXrayCore {
                        Text("Dán link vless://, vmess://, trojan:// hoặc ss://:")
                            .font(.system(size: 12))
                            .foregroundColor(textSub)

                        TextField("vless://... hoặc vmess://...", text: $editRawUri)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                            .padding(10)
                            .background(pillDark)
                            .cornerRadius(8)
                            .foregroundColor(.white)
                    } else {
                        HStack(spacing: 10) {
                            TextField("IP / Host (vd: 192.168.43.1)", text: $editHost)
                                .keyboardType(.URL)
                                .autocapitalization(.none)
                                .disableAutocorrection(true)
                                .padding(10)
                                .background(pillDark)
                                .cornerRadius(8)
                                .foregroundColor(.white)

                            TextField("Port", text: $editPortText)
                                .keyboardType(.numberPad)
                                .padding(10)
                                .background(pillDark)
                                .cornerRadius(8)
                                .foregroundColor(.white)
                                .frame(width: 84)
                        }

                        HStack(spacing: 10) {
                            TextField("User (tùy chọn)", text: $editUser)
                                .autocapitalization(.none)
                                .disableAutocorrection(true)
                                .padding(10)
                                .background(pillDark)
                                .cornerRadius(8)
                                .foregroundColor(.white)

                            SecureField("Pass (tùy chọn)", text: $editPass)
                                .padding(10)
                                .background(pillDark)
                                .cornerRadius(8)
                                .foregroundColor(.white)
                        }
                    }

                    Button(action: commitEditorSave) {
                        Text("Lưu máy chủ")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 46)
                            .background(primaryBlue)
                            .cornerRadius(12)
                    }
                }
                .padding(18)
            }
        }
    }

    private var subscriptionModal: some View {
        ZStack {
            bgDark.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Nhập Subscription URL")
                        .font(.headline)
                        .foregroundColor(.white)
                    Spacer()
                    Button("Đóng") { showSubSheet = false }
                        .foregroundColor(textSub)
                }

                Text("Hỗ trợ đầy đủ link Sub của Shadowrocket / Happ / v2RayTun (VMess, VLESS, Trojan, Shadowsocks, SOCKS5, HTTP — base64 hoặc text thường).")
                    .font(.system(size: 12))
                    .foregroundColor(textSub)

                TextField("https://example.com/api/v1/client/subscribe?token=...", text: $subUrlText)
                    .keyboardType(.URL)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                    .padding(10)
                    .background(pillDark)
                    .cornerRadius(8)
                    .foregroundColor(.white)

                Button(action: runSubscriptionImport) {
                    Text(isImportingSub ? "Đang tải máy chủ..." : "Tải & Nhập danh sách máy chủ")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .background(primaryBlue)
                        .cornerRadius(12)
                }
                .disabled(isImportingSub || subUrlText.trimmingCharacters(in: .whitespaces).isEmpty)

                Spacer()
            }
            .padding(18)
        }
    }

    // =========================================================================
    // MARK: - ACTIONS
    // =========================================================================

    private func selectProfile(_ item: SavedProxyProfile) {
        var next = item.config
        next.enableUdp = config.enableUdp
        next.bypassLan = config.bypassLan
        next.dnsServer = config.dnsServer
        next.mtu = config.mtu
        next.bypassDomains = config.bypassDomains
        next.onDemandKeepAlive = config.onDemandKeepAlive

        config = next
        SharedStore.saveConfig(config)
        vpn.pingMs = vpn.profilePings[item.id].flatMap { $0 > 0 ? $0 : nil }
        if isConnected {
            vpn.switchAndReconnect(config: config)
            vpn.infoBanner = "↻ Đang chuyển sang \(item.name)..."
        }
    }

    private func openEditor(for profile: SavedProxyProfile?) {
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
        var newCfg = config
        var finalName = editName.trimmingCharacters(in: .whitespacesAndNewlines)

        if editProto.usesXrayCore {
            guard let parsed = NetworkDiagnostics.parseAnyProxyUri(editRawUri) else {
                vpn.errorMessage = "Link \(editProto.badge) không hợp lệ"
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
                vpn.errorMessage = "IP hoặc Port không hợp lệ"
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

        if let id = editingProfileId, let idx = profiles.firstIndex(where: { $0.id == id }) {
            profiles[idx] = SavedProxyProfile(id: id, name: finalName, config: newCfg)
        } else {
            profiles.insert(SavedProxyProfile(name: finalName, config: newCfg), at: 0)
        }
        SharedStore.saveProfiles(profiles)
        config = newCfg
        SharedStore.saveConfig(config)
        showEditorSheet = false
        vpn.infoBanner = "✓ Đã lưu máy chủ \(finalName)"
    }

    private func deleteProfile(_ id: UUID) {
        profiles.removeAll { $0.id == id }
        SharedStore.saveProfiles(profiles)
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
        if trimmed.lowercased().hasPrefix("http://") || trimmed.lowercased().hasPrefix("https://"),
           trimmed.contains("sub") || trimmed.contains("token") || trimmed.contains("subscribe") {
            subUrlText = trimmed
            showSubSheet = true
            return
        }
        handleImportedUri(trimmed, source: "Clipboard")
    }

    private func handleImportedUri(_ raw: String, source: String) {
        var added: [SavedProxyProfile] = []
        for line in raw.components(separatedBy: .newlines) {
            let l = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !l.isEmpty else { continue }
            if let parsed = NetworkDiagnostics.parseAnyProxyUri(l) {
                let title = parsed.name ?? "\(parsed.config.protocolType.badge) \(parsed.config.host):\(String(parsed.config.port))"
                added.append(SavedProxyProfile(name: title, config: parsed.config))
            }
        }
        guard !added.isEmpty else {
            vpn.errorMessage = "Không nhận diện được link từ \(source) (hỗ trợ vless://, vmess://, trojan://, ss://, socks5://, http://)"
            return
        }
        profiles.insert(contentsOf: added, at: 0)
        SharedStore.saveProfiles(profiles)
        if let first = added.first {
            config = first.config
            SharedStore.saveConfig(config)
        }
        vpn.errorMessage = nil
        vpn.infoBanner = "✓ Đã nhập \(added.count) máy chủ từ \(source)"
    }

    private func runSubscriptionImport() {
        isImportingSub = true
        SharedStore.savedSubUrl = subUrlText.trimmingCharacters(in: .whitespacesAndNewlines)
        NetworkChecker.importSubscription(urlString: subUrlText) { result in
            isImportingSub = false
            switch result {
            case .success(let list):
                // Keep manual Proxyan Android profiles, replace/prepend new subscription servers
                let localProxyan = profiles.filter { !$0.config.protocolType.usesXrayCore }
                profiles = list + localProxyan
                SharedStore.saveProfiles(profiles)
                if let first = list.first {
                    config = first.config
                    SharedStore.saveConfig(config)
                }
                showSubSheet = false
                vpn.infoBanner = "✓ Đã nhập \(list.count) máy chủ (VMess/VLESS/Trojan/SS)"
                vpn.pingAll(profiles: profiles)
            case .failure(let err):
                vpn.errorMessage = "Lỗi Subscription: \(err.localizedDescription)"
                showSubSheet = false
            }
        }
    }
}

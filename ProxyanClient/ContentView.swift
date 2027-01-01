import NetworkExtension
import SwiftUI

struct ContentView: View {
    @StateObject private var vpn = VPNManager()
    @State private var config: ProxyConfigModel = SharedStore.loadConfig()
    @State private var profiles: [SavedProxyProfile] = SharedStore.loadProfiles()
    @State private var selectedTab: Int = 0

    // Editor / Modal states
    @State private var showEditorSheet = false
    @State private var editingProfileId: UUID? = nil
    @State private var editName: String = ""
    @State private var editMode: ProxyMode = .socks5Full
    @State private var editHost: String = "192.168.43.1"
    @State private var editPortText: String = "1080"
    @State private var editUser: String = ""
    @State private var editPass: String = ""

    @State private var showQRScanner = false
    @State private var showSubSheet = false
    @State private var subUrlText: String = ""
    @State private var isImportingSub = false
    @State private var showResetAlert = false

    // Theme Palette (Happ / v2RayTun Dark OLED)
    private let bgDark = Color(red: 0.04, green: 0.05, blue: 0.08)
    private let cardDark = Color(red: 0.08, green: 0.10, blue: 0.14)
    private let pillDark = Color(red: 0.13, green: 0.16, blue: 0.22)
    private let borderDark = Color(red: 0.16, green: 0.20, blue: 0.27)
    private let primaryBlue = Color(red: 0.18, green: 0.50, blue: 0.95)
    private let emerald = Color(red: 0.06, green: 0.74, blue: 0.51)
    private let cyanAccent = Color(red: 0.22, green: 0.75, blue: 0.98)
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

    // =========================================================================
    // MARK: - TAB 1: HOME (Happ / v2RayTun Style)
    // =========================================================================

    private var homeTab: some View {
        ZStack {
            bgDark.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 14) {
                    homeHeader
                    powerHeroCard
                    publicIpBar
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
            Text("v3.0")
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(cyanAccent)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(pillDark)
                .cornerRadius(6)
            Spacer()
            Text(String(format: "%.1f MB", SharedStore.currentRamMB()))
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
            // Big Circular Power Button (Happ / v2RayTun centerpiece)
            Button(action: {
                vpn.toggle(config: config)
            }) {
                ZStack {
                    Circle()
                        .fill((isConnected ? emerald : (isBusy ? amber : primaryBlue)).opacity(0.16))
                        .frame(width: 156, height: 156)

                    Circle()
                        .stroke(isConnected ? emerald : (isBusy ? amber : primaryBlue), lineWidth: 3)
                        .frame(width: 136, height: 136)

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
                        .frame(width: 122, height: 122)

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

            // Active Endpoint Badge
            HStack(spacing: 6) {
                Text(config.mode == .socks5Full ? "SOCKS5" : "HTTP")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(config.mode == .socks5Full ? emerald : primaryBlue)
                    .cornerRadius(5)

                Text("\(config.host):\(String(config.port))")
                    .font(.system(size: 13, weight: .bold, design: .monospaced))
                    .foregroundColor(.white)

                if let ms = vpn.pingMs {
                    Text("• \(ms) ms")
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundColor(ms < 80 ? emerald : amber)
                }
            }

            // Live Speed & Traffic Strip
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
                Text("MÁY CHỦ PROXY (\(profiles.count))")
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

            // Quick Action Row (Auto Android IP, Paste, QR, Subscription)
            HStack(spacing: 6) {
                Button(action: autoDetectAndroidHotspot) {
                    Text("🔍 Tìm Android")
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
                        .frame(width: 60, height: 34)
                        .background(pillDark)
                        .cornerRadius(8)
                }
            }

            // Server Rows
            ForEach(profiles) { item in
                let active = (item.config.mode == config.mode && item.config.host == config.host && item.config.port == config.port)
                let pingVal = vpn.profilePings[item.id]

                HStack(spacing: 8) {
                    Button(action: {
                        selectProfile(item)
                    }) {
                        HStack(spacing: 10) {
                            Text(item.config.mode == .socks5Full ? "S5" : "HT")
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .foregroundColor(.white)
                                .frame(width: 28, height: 28)
                                .background(item.config.mode == .socks5Full ? emerald.opacity(0.85) : primaryBlue.opacity(0.85))
                                .cornerRadius(7)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.name)
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundColor(.white)
                                    .lineLimit(1)
                                Text("\(item.config.host):\(String(item.config.port))")
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(textSub)
                            }
                            Spacer()

                            if let p = pingVal {
                                Text(p > 0 ? "\(p) ms" : "Lỗi")
                                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                                    .foregroundColor(p <= 0 ? .red : (p < 80 ? emerald : amber))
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
                            .padding(6)
                    }

                    Button(action: {
                        let uri = item.config.toUriString(name: item.name)
                        UIPasteboard.general.string = uri
                        vpn.infoBanner = "✓ Đã copy: \(uri)"
                    }) {
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 12))
                            .foregroundColor(textSub)
                            .padding(6)
                    }

                    if profiles.count > 1 {
                        Button(action: { deleteProfile(item.id) }) {
                            Image(systemName: "trash")
                                .font(.system(size: 12))
                                .foregroundColor(.red.opacity(0.8))
                                .padding(6)
                        }
                    }
                }
                .padding(10)
                .background(pillDark)
                .overlay(RoundedRectangle(cornerRadius: 11).stroke(active ? emerald : borderDark, lineWidth: active ? 1.5 : 1))
                .cornerRadius(11)
            }
        }
        .padding(14)
        .background(cardDark)
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(borderDark, lineWidth: 1))
        .cornerRadius(14)
    }

    // =========================================================================
    // MARK: - TAB 2: ROUTING (Happ Style)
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

                    // DNS Presets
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

                    // MTU Selector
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

                    // Bypass Domains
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

                        Text("Mẹo: Sau khi đổi Quy tắc / DNS / MTU, hãy Ngắt kết nối rồi Kết nối lại để áp dụng.")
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
    // MARK: - TAB 3: SETTINGS & LOGS (v2RayTun / Happ Style)
    // =========================================================================

    private var settingsTab: some View {
        ZStack {
            bgDark.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Cài đặt & Nhật ký")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundColor(.white)

                    // Connection Behavior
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

                    // Traffic Counter Summary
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

                    // Diagnostics Card
                    VStack(alignment: .leading, spacing: 6) {
                        Text("CHẨN ĐOÁN VPN")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(textSub)

                        let wifi = NetworkDiagnostics.detectWifiSubnet()
                        Text("Wi-Fi iPhone: \(wifi?.deviceIp ?? "Chưa kết nối Wi-Fi")")
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundColor(.white)
                        Text("Gateway dự kiến: \(wifi?.suggestedGatewayIp ?? "--")")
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

                    // Persistent Log Viewer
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
                        Text(editingProfileId == nil ? "Thêm máy chủ Proxy" : "Sửa máy chủ Proxy")
                            .font(.headline)
                            .foregroundColor(.white)
                        Spacer()
                        Button("Hủy") { showEditorSheet = false }
                            .foregroundColor(textSub)
                    }

                    TextField("Tên gợi nhớ (vd: Proxyan Android)", text: $editName)
                        .padding(10)
                        .background(pillDark)
                        .cornerRadius(8)
                        .foregroundColor(.white)

                    Picker("Giao thức", selection: $editMode) {
                        ForEach(ProxyMode.allCases) { m in
                            Text(m.displayName).tag(m)
                        }
                    }
                    .pickerStyle(SegmentedPickerStyle())
                    .onChange(of: editMode) { m in
                        if m == .socks5Full && editPortText == "8080" { editPortText = "1080" }
                        if m == .httpProxy && editPortText == "1080" { editPortText = "8080" }
                    }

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

                Text("Hỗ trợ link danh sách socks5:// hoặc http:// (dạng text thường hoặc base64 giống Happ / v2RayTun).")
                    .font(.system(size: 12))
                    .foregroundColor(textSub)

                TextField("https://example.com/sub.txt", text: $subUrlText)
                    .keyboardType(.URL)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                    .padding(10)
                    .background(pillDark)
                    .cornerRadius(8)
                    .foregroundColor(.white)

                Button(action: runSubscriptionImport) {
                    Text(isImportingSub ? "Đang tải danh sách..." : "Tải & Nhập máy chủ")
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
        // Keep current global routing preferences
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
            editMode = p.config.mode
            editHost = p.config.host
            editPortText = String(p.config.port)
            editUser = p.config.username
            editPass = p.config.password
        } else {
            editingProfileId = nil
            editName = ""
            editMode = .socks5Full
            editHost = NetworkDiagnostics.detectWifiSubnet()?.suggestedGatewayIp ?? "192.168.43.1"
            editPortText = "1080"
            editUser = ""
            editPass = ""
        }
        showEditorSheet = true
    }

    private func commitEditorSave() {
        let host = editHost.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !host.isEmpty, let port = Int(editPortText.trimmingCharacters(in: .whitespaces)), (1...65535).contains(port) else {
            vpn.errorMessage = "IP hoặc Port không hợp lệ"
            return
        }
        let name = editName.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = name.isEmpty ? "\(editMode == .socks5Full ? "SOCKS5" : "HTTP") \(host):\(String(port))" : name

        var newCfg = config
        newCfg.mode = editMode
        newCfg.host = host
        newCfg.port = port
        newCfg.username = editUser
        newCfg.password = editPass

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
        config.host = gw
        SharedStore.saveConfig(config)

        // Update default Proxyan profiles or prepend if missing
        var updatedAny = false
        for i in profiles.indices {
            if profiles[i].name.contains("Proxyan") {
                profiles[i].config.host = gw
                updatedAny = true
            }
        }
        if !updatedAny {
            profiles.insert(
                SavedProxyProfile(name: "Proxyan SOCKS5 (Toàn máy)", config: ProxyConfigModel(mode: .socks5Full, host: gw, port: 1080)),
                at: 0
            )
        }
        SharedStore.saveProfiles(profiles)
        vpn.errorMessage = nil
        vpn.infoBanner = "✓ Tìm thấy Hotspot Android: \(gw) (iPhone: \(sub.deviceIp))"
        vpn.runPing(host: gw, port: config.port)
    }

    private func pasteFromClipboard() {
        guard let raw = UIPasteboard.general.string else {
            vpn.errorMessage = "Clipboard đang trống."
            return
        }
        handleImportedUri(raw, source: "Clipboard")
    }

    private func handleImportedUri(_ raw: String, source: String) {
        guard let parsed = NetworkDiagnostics.parseProxyUri(raw) else {
            vpn.errorMessage = "Không nhận diện được link proxy từ \(source) (hỗ trợ socks5://, http://, ip:port)"
            return
        }
        let title = parsed.name ?? "\(parsed.config.mode == .socks5Full ? "SOCKS5" : "HTTP") \(parsed.config.host):\(String(parsed.config.port))"
        let item = SavedProxyProfile(name: title, config: parsed.config)
        profiles.insert(item, at: 0)
        SharedStore.saveProfiles(profiles)
        config = parsed.config
        SharedStore.saveConfig(config)
        vpn.errorMessage = nil
        vpn.infoBanner = "✓ Đã nhập từ \(source): \(title)"
    }

    private func runSubscriptionImport() {
        isImportingSub = true
        NetworkChecker.importSubscription(urlString: subUrlText) { result in
            isImportingSub = false
            switch result {
            case .success(let list):
                profiles.insert(contentsOf: list, at: 0)
                SharedStore.saveProfiles(profiles)
                if let first = list.first {
                    config = first.config
                    SharedStore.saveConfig(config)
                }
                showSubSheet = false
                vpn.infoBanner = "✓ Đã nhập \(list.count) máy chủ từ Subscription"
                vpn.pingAll(profiles: profiles)
            case .failure(let err):
                vpn.errorMessage = "Lỗi Subscription: \(err.localizedDescription)"
                showSubSheet = false
            }
        }
    }
}

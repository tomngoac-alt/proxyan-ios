import NetworkExtension
import SwiftUI

struct ContentView: View {
    @StateObject private var vpn = VPNManager()
    @State private var config: ProxyConfigModel = SharedStore.loadConfig()
    @State private var profiles: [SavedProxyProfile] = SharedStore.loadProfiles()
    @State private var selectedProfileId: UUID?
    @State private var portText: String = "\(SharedStore.loadConfig().port)"
    @State private var newProfileName: String = ""
    @State private var showSaveProfileSheet = false
    @State private var showResetAlert = false
    @State private var showFullLogSheet = false

    private let bgDark = Color(red: 0.04, green: 0.05, blue: 0.07)
    private let cardDark = Color(red: 0.08, green: 0.10, blue: 0.13)
    private let pillDark = Color(red: 0.12, green: 0.15, blue: 0.20)
    private let borderDark = Color(red: 0.14, green: 0.17, blue: 0.23)
    private let primaryBlue = Color(red: 0.18, green: 0.50, blue: 0.93)
    private let emerald = Color(red: 0.06, green: 0.73, blue: 0.51)
    private let cyanAccent = Color(red: 0.22, green: 0.74, blue: 0.97)
    private let amber = Color(red: 0.96, green: 0.62, blue: 0.04)
    private let textSub = Color(red: 0.61, green: 0.64, blue: 0.69)

    private var isConnected: Bool { vpn.status == .connected }
    private var isBusy: Bool { vpn.status == .connecting || vpn.status == .disconnecting || vpn.status == .reasserting }

    var body: some View {
        ZStack {
            bgDark.ignoresSafeArea()

            ScrollView {
                VStack(spacing: 14) {
                    headerBar
                    heroCard
                    publicIpCard
                    powerButton
                    profilesCard
                    serverConfigCard
                    advancedCard
                    logCard
                }
                .padding(14)
            }
        }
        .alert(isPresented: $showResetAlert) {
            Alert(
                title: Text("Đặt lại tổng dung lượng?"),
                message: Text("Bộ đếm tổng MB/GB tích lũy từ trước tới nay sẽ trở về 0."),
                primaryButton: .destructive(Text("Đặt lại")) {
                    vpn.resetLifetime()
                },
                secondaryButton: .cancel(Text("Hủy"))
            )
        }
        .sheet(isPresented: $showFullLogSheet) {
            fullLogModal
        }
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack(alignment: .center, spacing: 8) {
            Text("Proxyan")
                .font(.system(size: 24, weight: .bold))
                .foregroundColor(.white)
            Text("v2.1 Pro")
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
                .padding(.horizontal, 7)
                .padding(.vertical, 5)
                .background(pillDark)
                .cornerRadius(8)
            if isConnected {
                Text(SharedStore.formatDuration(vpn.connectedSeconds))
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .foregroundColor(cyanAccent)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(pillDark)
                    .cornerRadius(8)
            }
            Text(statusBadgeText)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(isConnected ? emerald : textSub)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(pillDark)
                .cornerRadius(8)
        }
    }

    private var statusBadgeText: String {
        switch vpn.status {
        case .connected: return "● ĐÃ KẾT NỐI"
        case .connecting: return "◌ ĐANG NỐI..."
        case .disconnecting: return "◌ ĐANG NGẮT..."
        case .reasserting: return "◌ NỐI LẠI..."
        default: return "○ ĐÃ TẮT"
        }
    }

    // MARK: - Hero Status & Traffic Card

    private var heroCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("\(config.mode == .socks5Full ? "SOCKS5" : "HTTP") • \(config.host):\(String(syncPortPreview))")
                    .font(.system(size: 13, weight: .bold, design: .monospaced))
                    .foregroundColor(.white)
                Spacer()
                Button(action: {
                    let p = Int(portText.trimmingCharacters(in: .whitespaces)) ?? config.port
                    vpn.runPing(host: config.host, port: p)
                }) {
                    HStack(spacing: 4) {
                        if vpn.isPinging {
                            Text("Ping...")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(textSub)
                        } else if let ms = vpn.pingMs {
                            Text("⚡ \(ms) ms")
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .foregroundColor(ms < 80 ? emerald : amber)
                        } else {
                            Text("⚡ Đo Ping")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(cyanAccent)
                        }
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(pillDark)
                    .cornerRadius(8)
                }
            }

            Text("↑ \(SharedStore.formatBytes(vpn.speedUp))/s   •   ↓ \(SharedStore.formatBytes(vpn.speedDown))/s")
                .font(.system(size: 16, weight: .bold, design: .monospaced))
                .foregroundColor(cyanAccent)

            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("PHIÊN NÀY")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(textSub)
                    Text(SharedStore.formatBytes(vpn.sessionUp + vpn.sessionDown))
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(.white)
                    Text("↑ \(SharedStore.formatBytes(vpn.sessionUp)) ↓ \(SharedStore.formatBytes(vpn.sessionDown))")
                        .font(.system(size: 11))
                        .foregroundColor(textSub)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(pillDark)
                .cornerRadius(10)

                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text("TỔNG ĐÃ DÙNG")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(textSub)
                        Spacer()
                        Button(action: { showResetAlert = true }) {
                            Text("Đặt lại")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(cyanAccent)
                        }
                    }
                    Text(SharedStore.formatBytes(vpn.lifetimeUp + vpn.lifetimeDown))
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(emerald)
                    Text("↑ \(SharedStore.formatBytes(vpn.lifetimeUp)) ↓ \(SharedStore.formatBytes(vpn.lifetimeDown))")
                        .font(.system(size: 11))
                        .foregroundColor(textSub)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(pillDark)
                .cornerRadius(10)
            }

            if let banner = vpn.infoBanner, !banner.isEmpty {
                Text(banner)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(emerald)
            }

            if let err = vpn.errorMessage, !err.isEmpty {
                Text("Lỗi: \(err)")
                    .font(.system(size: 12))
                    .foregroundColor(.red)
            }
        }
        .padding(14)
        .background(cardDark)
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(borderDark, lineWidth: 1))
        .cornerRadius(14)
    }

    private var syncPortPreview: Int {
        Int(portText.trimmingCharacters(in: .whitespaces)) ?? config.port
    }

    // MARK: - Public IP Verification Card (VPSTTT Style)

    private var publicIpCard: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text("IP HIỆN TẠI (QUA PROXY / VPN)")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(textSub)

                if vpn.isCheckingIp {
                    Text("Đang kiểm tra địa chỉ IP...")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(cyanAccent)
                } else if let err = vpn.ipCheckError {
                    Text(err)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(amber)
                } else if let info = vpn.publicIp {
                    Text("\(info.ip) • \(info.country)")
                        .font(.system(size: 14, weight: .bold, design: .monospaced))
                        .foregroundColor(emerald)
                    if !info.isp.isEmpty {
                        Text(info.isp)
                            .font(.system(size: 11))
                            .foregroundColor(textSub)
                    }
                } else {
                    Text("Bấm Kiểm tra để xem IP mạng ra ngoài")
                        .font(.system(size: 12))
                        .foregroundColor(textSub)
                }
            }
            Spacer()
            Button(action: { vpn.checkPublicIp() }) {
                Text("↻ Kiểm tra")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(pillDark)
                    .cornerRadius(8)
            }
            .disabled(vpn.isCheckingIp)
        }
        .padding(14)
        .background(cardDark)
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(borderDark, lineWidth: 1))
        .cornerRadius(14)
    }

    // MARK: - Power Button

    private var powerButton: some View {
        Button(action: {
            applyPortFromText()
            vpn.toggle(config: config)
        }) {
            Text(isConnected ? "NGẮT KẾT NỐI" : (isBusy ? "ĐANG XỬ LÝ..." : "KẾT NỐI PROXYAN"))
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .background(isConnected ? emerald : primaryBlue)
                .cornerRadius(14)
        }
        .disabled(isBusy)
    }

    // MARK: - Multi-Profile Manager Card

    private var profilesCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("DANH SÁCH HỒ SƠ PROXY")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(textSub)
                Spacer()
                Button(action: copyCurrentProxyUri) {
                    Text("📤 Copy link")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(pillDark)
                        .cornerRadius(6)
                }

                Button(action: pasteProxyFromClipboard) {
                    Text("📋 Dán link")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(cyanAccent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(pillDark)
                        .cornerRadius(6)
                }
                .disabled(isConnected)

                Button(action: saveCurrentAsProfile) {
                    Text("+ Lưu mới")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(emerald)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(pillDark)
                        .cornerRadius(6)
                }
            }

            ForEach(profiles) { item in
                let active = (item.config.mode == config.mode && item.config.host == config.host && item.config.port == syncPortPreview)
                HStack(spacing: 10) {
                    Button(action: {
                        guard !isConnected else { return }
                        config = item.config
                        portText = "\(item.config.port)"
                        selectedProfileId = item.id
                        SharedStore.saveConfig(config)
                    }) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.name)
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundColor(.white)
                                Text("\(item.config.mode == .socks5Full ? "SOCKS5" : "HTTP") • \(item.config.host):\(String(item.config.port))")
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(textSub)
                            }
                            Spacer()
                            if active {
                                Text("Đang chọn")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundColor(emerald)
                            }
                        }
                    }
                    .disabled(isConnected)

                    if profiles.count > 1 {
                        Button(action: { deleteProfile(item.id) }) {
                            Text("✕")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(textSub)
                                .padding(6)
                        }
                        .disabled(isConnected)
                    }
                }
                .padding(10)
                .background(pillDark)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(active ? emerald : borderDark, lineWidth: 1))
                .cornerRadius(10)
            }
        }
        .padding(14)
        .background(cardDark)
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(borderDark, lineWidth: 1))
        .cornerRadius(14)
    }

    // MARK: - Server Config & Auto-Detect Hotspot Gateway

    private var serverConfigCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("CẤU HÌNH MÁY CHỦ PROXYAN")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(textSub)
                Spacer()
                Button(action: autoDetectHotspotGateway) {
                    Text("🔍 Tự tìm IP Android")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(cyanAccent)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(pillDark)
                        .cornerRadius(7)
                }
                .disabled(isConnected)
            }

            Picker("Chế độ", selection: $config.mode) {
                ForEach(ProxyMode.allCases) { m in
                    Text(m.displayName).tag(m)
                }
            }
            .pickerStyle(SegmentedPickerStyle())
            .onChange(of: config.mode) { newMode in
                if newMode == .socks5Full && portText == "8080" {
                    portText = "1080"
                    config.port = 1080
                } else if newMode == .httpProxy && portText == "1080" {
                    portText = "8080"
                    config.port = 8080
                }
            }
            .disabled(isConnected)

            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("IP Hotspot Android")
                        .font(.system(size: 11))
                        .foregroundColor(textSub)
                    TextField("192.168.43.1", text: $config.host)
                        .keyboardType(.URL)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                        .padding(10)
                        .background(pillDark)
                        .cornerRadius(8)
                        .foregroundColor(.white)
                        .disabled(isConnected)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Port")
                        .font(.system(size: 11))
                        .foregroundColor(textSub)
                    TextField("1080", text: $portText)
                        .keyboardType(.numberPad)
                        .padding(10)
                        .background(pillDark)
                        .cornerRadius(8)
                        .foregroundColor(.white)
                        .frame(width: 84)
                        .disabled(isConnected)
                }
            }

            HStack(spacing: 10) {
                TextField("User (tùy chọn)", text: $config.username)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                    .padding(10)
                    .background(pillDark)
                    .cornerRadius(8)
                    .foregroundColor(.white)
                    .disabled(isConnected)

                SecureField("Pass (tùy chọn)", text: $config.password)
                    .padding(10)
                    .background(pillDark)
                    .cornerRadius(8)
                    .foregroundColor(.white)
                    .disabled(isConnected)
            }
        }
        .padding(14)
        .background(cardDark)
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(borderDark, lineWidth: 1))
        .cornerRadius(14)
    }

    // MARK: - Advanced Options

    private var advancedCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("TỐI ƯU KẾT NỐI & ĐỘ ỔN ĐỊNH")
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(textSub)

            if config.mode == .socks5Full {
                Toggle("Chuyển tiếp UDP (Game / DNS / QUIC)", isOn: $config.enableUdp)
                    .font(.system(size: 13))
                    .foregroundColor(.white)
                    .disabled(isConnected)

                Toggle("Bỏ qua mạng LAN nội bộ (Chống loop)", isOn: $config.bypassLan)
                    .font(.system(size: 13))
                    .foregroundColor(.white)
                    .disabled(isConnected)
            }

            Toggle("Tự giữ kết nối khi khóa màn hình (On-Demand)", isOn: $config.onDemandKeepAlive)
                .font(.system(size: 13))
                .foregroundColor(.white)
                .disabled(isConnected)

            if config.mode == .socks5Full {
                HStack {
                    Text("DNS:")
                        .font(.system(size: 13))
                        .foregroundColor(textSub)
                    TextField("1.1.1.1, 8.8.8.8", text: $config.dnsServer)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                        .padding(8)
                        .background(pillDark)
                        .cornerRadius(8)
                        .foregroundColor(.white)
                        .disabled(isConnected)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Quy tắc bỏ qua tên miền (cách nhau dấu phẩy):")
                    .font(.system(size: 11))
                    .foregroundColor(textSub)
                TextField("captive.apple.com, *.local", text: $config.bypassDomains)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                    .padding(8)
                    .background(pillDark)
                    .cornerRadius(8)
                    .foregroundColor(.white)
                    .disabled(isConnected)
            }
        }
        .padding(14)
        .background(cardDark)
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(borderDark, lineWidth: 1))
        .cornerRadius(14)
    }

    // MARK: - Persistent Log Card

    private var logCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("NHẬT KÝ HOẠT ĐỘNG (LƯU LÂU DÀI)")
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(textSub)

            Text(vpn.logText)
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(textSub)
                .lineLimit(6)
                .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 8) {
                Button(action: {
                    vpn.refreshLogs()
                    showFullLogSheet = true
                }) {
                    Text("Xem đầy đủ")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 34)
                        .background(pillDark)
                        .cornerRadius(8)
                }

                Button(action: {
                    UIPasteboard.general.string = vpn.logText
                }) {
                    Text("Copy")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 34)
                        .background(pillDark)
                        .cornerRadius(8)
                }

                Button(action: { vpn.clearLogs() }) {
                    Text("Xóa log")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.red)
                        .frame(maxWidth: .infinity)
                        .frame(height: 34)
                        .background(pillDark)
                        .cornerRadius(8)
                }
            }
        }
        .padding(14)
        .background(cardDark)
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(borderDark, lineWidth: 1))
        .cornerRadius(14)
    }

    private var fullLogModal: some View {
        ZStack {
            bgDark.ignoresSafeArea()
            VStack(spacing: 12) {
                HStack {
                    Text("Nhật ký đầy đủ")
                        .font(.headline)
                        .foregroundColor(.white)
                    Spacer()
                    Button("Đóng") { showFullLogSheet = false }
                        .foregroundColor(cyanAccent)
                }
                .padding(.horizontal)
                .padding(.top)

                ScrollView {
                    Text(vpn.logText)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                }
            }
        }
    }

    // MARK: - Actions

    private func applyPortFromText() {
        if let p = Int(portText.trimmingCharacters(in: .whitespaces)), (1...65535).contains(p) {
            config.port = p
        }
    }

    private func autoDetectHotspotGateway() {
        if let sub = NetworkDiagnostics.detectWifiSubnet() {
            config.host = sub.suggestedGatewayIp
            SharedStore.saveConfig(config)
            vpn.errorMessage = nil
            vpn.infoBanner = "✓ Đã tìm thấy IP Hotspot: \(sub.suggestedGatewayIp) (Wi-Fi iPhone: \(sub.deviceIp))"
            vpn.runPing(host: config.host, port: syncPortPreview)
        } else {
            vpn.errorMessage = "Chưa kết nối Wi-Fi — hãy nối iPhone vào Wi-Fi Hotspot của Android trước."
        }
    }

    private func copyCurrentProxyUri() {
        applyPortFromText()
        let uri = config.toUriString(name: "Proxyan")
        UIPasteboard.general.string = uri
        vpn.infoBanner = "✓ Đã copy link: \(uri)"
    }

    private func pasteProxyFromClipboard() {
        guard let raw = UIPasteboard.general.string,
              let parsed = NetworkDiagnostics.parseProxyUri(raw) else {
            vpn.errorMessage = "Clipboard không có link proxy hợp lệ (vd: socks5://192.168.43.1:1080)"
            return
        }
        config = parsed.config
        portText = "\(parsed.config.port)"
        SharedStore.saveConfig(config)
        let title = parsed.name ?? "\(parsed.config.mode == .socks5Full ? "SOCKS5" : "HTTP") \(parsed.config.host):\(parsed.config.port)"
        let saved = SavedProxyProfile(name: title, config: parsed.config)
        profiles.insert(saved, at: 0)
        SharedStore.saveProfiles(profiles)
        vpn.errorMessage = nil
        vpn.infoBanner = "✓ Đã nhập hồ sơ: \(title)"
    }

    private func saveCurrentAsProfile() {
        applyPortFromText()
        let label = "\(config.mode == .socks5Full ? "SOCKS5" : "HTTP") \(config.host):\(config.port)"
        let item = SavedProxyProfile(name: label, config: config)
        profiles.insert(item, at: 0)
        SharedStore.saveProfiles(profiles)
        SharedStore.saveConfig(config)
        vpn.infoBanner = "✓ Đã lưu hồ sơ: \(label)"
    }

    private func deleteProfile(_ id: UUID) {
        profiles.removeAll { $0.id == id }
        SharedStore.saveProfiles(profiles)
    }
}

import SwiftUI
import WidgetKit

struct ProxyanWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetStatusSnapshot
    let totalTraffic: String
}

struct ProxyanWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> ProxyanWidgetEntry {
        ProxyanWidgetEntry(
            date: Date(),
            snapshot: WidgetStatusSnapshot(
                isConnected: true,
                serverName: "🇸🇬 Singapore VIP",
                protocolBadge: "VLESS",
                endpoint: "sg.example.com:443",
                routingLabel: "🇻🇳 Bỏ qua VN",
                publicIp: "103.28.54.12",
                country: "SG",
                dpiBadge: "SNI•Frag"
            ),
            totalTraffic: "1.25 GB"
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (ProxyanWidgetEntry) -> Void) {
        completion(loadCurrentEntry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ProxyanWidgetEntry>) -> Void) {
        let entry = loadCurrentEntry()
        let nextRefresh = Calendar.current.date(byAdding: .minute, value: 15, to: Date()) ?? Date().addingTimeInterval(900)
        completion(Timeline(entries: [entry], policy: .after(nextRefresh)))
    }

    private func loadCurrentEntry() -> ProxyanWidgetEntry {
        let snap = SharedStore.loadWidgetSnapshot()
        let total = SharedStore.formatBytes(SharedStore.lifetimeUp + SharedStore.lifetimeDown)
        return ProxyanWidgetEntry(date: Date(), snapshot: snap, totalTraffic: total)
    }
}

private enum WidgetPalette {
    static let bg = Color(red: 0.05, green: 0.07, blue: 0.12)
    static let card = Color(red: 0.10, green: 0.14, blue: 0.22)
    static let emerald = Color(red: 0.06, green: 0.74, blue: 0.51)
    static let blue = Color(red: 0.18, green: 0.50, blue: 0.95)
    static let cyan = Color(red: 0.22, green: 0.75, blue: 0.98)
    static let red = Color(red: 0.92, green: 0.26, blue: 0.26)
    static let sub = Color(red: 0.60, green: 0.65, blue: 0.73)
}

private extension View {
    @ViewBuilder
    func proxyanWidgetBg(_ color: Color) -> some View {
        if #available(iOS 17.0, *) {
            self.containerBackground(for: .widget) { color }
        } else {
            self.background(color)
        }
    }
}

struct ProxyanWidgetEntryView: View {
    @Environment(\.widgetFamily) var family
    var entry: ProxyanWidgetProvider.Entry

    var body: some View {
        switch family {
        case .systemMedium:
            mediumView
        default:
            smallView
        }
    }

    private var smallView: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Circle()
                    .fill(entry.snapshot.isConnected ? WidgetPalette.emerald : WidgetPalette.sub)
                    .frame(width: 8, height: 8)
                Text(entry.snapshot.isConnected ? "ĐANG BẬT" : "ĐÃ TẮT")
                    .font(.system(size: 10, weight: .heavy))
                    .foregroundColor(entry.snapshot.isConnected ? WidgetPalette.emerald : WidgetPalette.sub)
                Spacer()
                Text(entry.snapshot.protocolBadge)
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .foregroundColor(.white)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(WidgetPalette.blue)
                    .cornerRadius(4)
            }

            Text(entry.snapshot.serverName)
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(.white)
                .lineLimit(1)

            if !entry.snapshot.publicIp.isEmpty {
                Text(entry.snapshot.publicIp)
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundColor(WidgetPalette.cyan)
                    .lineLimit(1)
            } else {
                Text(entry.snapshot.endpoint)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(WidgetPalette.sub)
                    .lineLimit(1)
            }

            Spacer(minLength: 2)

            HStack {
                Text("∑ \(entry.totalTraffic)")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundColor(WidgetPalette.sub)
                    .lineLimit(1)
                Spacer()
            }

            HStack {
                Image(systemName: "power")
                    .font(.system(size: 10, weight: .bold))
                Text(entry.snapshot.isConnected ? "Chạm để Tắt" : "Chạm để Bật")
                    .font(.system(size: 10, weight: .bold))
            }
            .foregroundColor(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 5)
            .background(entry.snapshot.isConnected ? WidgetPalette.emerald : WidgetPalette.blue)
            .cornerRadius(7)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .proxyanWidgetBg(WidgetPalette.bg)
        .widgetURL(URL(string: "proxyan://toggle"))
    }

    private var mediumView: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(entry.snapshot.isConnected ? WidgetPalette.emerald : WidgetPalette.sub)
                        .frame(width: 8, height: 8)
                    Text(entry.snapshot.isConnected ? "VPN ĐANG KẾT NỐI" : "VPN ĐANG TẮT")
                        .font(.system(size: 10, weight: .heavy))
                        .foregroundColor(entry.snapshot.isConnected ? WidgetPalette.emerald : WidgetPalette.sub)
                    Text(entry.snapshot.protocolBadge)
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundColor(.white)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(WidgetPalette.blue)
                        .cornerRadius(4)
                }

                Text(entry.snapshot.serverName)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(.white)
                    .lineLimit(1)

                Text(entry.snapshot.endpoint)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(WidgetPalette.sub)
                    .lineLimit(1)

                if !entry.snapshot.publicIp.isEmpty {
                    Text("IP: \(entry.snapshot.publicIp)\(entry.snapshot.country.isEmpty ? "" : " • \(entry.snapshot.country)")")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundColor(WidgetPalette.cyan)
                        .lineLimit(1)
                }

                Spacer(minLength: 2)

                HStack(spacing: 6) {
                    Text(entry.snapshot.routingLabel)
                        .font(.system(size: 9, weight: .bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(WidgetPalette.card)
                        .cornerRadius(5)

                    if !entry.snapshot.dpiBadge.isEmpty {
                        Text("🛡 \(entry.snapshot.dpiBadge)")
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .foregroundColor(WidgetPalette.emerald)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 2)
                    Text("∑ \(entry.totalTraffic)")
                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                        .foregroundColor(WidgetPalette.sub)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(spacing: 7) {
                if let toggleUrl = URL(string: "proxyan://toggle") {
                    Link(destination: toggleUrl) {
                        HStack(spacing: 4) {
                            Image(systemName: "power")
                                .font(.system(size: 11, weight: .bold))
                            Text(entry.snapshot.isConnected ? "Ngắt VPN" : "Kết nối")
                                .font(.system(size: 11, weight: .bold))
                        }
                        .foregroundColor(.white)
                        .frame(width: 104, height: 36)
                        .background(entry.snapshot.isConnected ? WidgetPalette.red : WidgetPalette.emerald)
                        .cornerRadius(9)
                    }
                }

                if let fastUrl = URL(string: "proxyan://fast") {
                    Link(destination: fastUrl) {
                        HStack(spacing: 4) {
                            Image(systemName: "bolt.fill")
                                .font(.system(size: 10, weight: .bold))
                            Text("Nhanh nhất")
                                .font(.system(size: 11, weight: .bold))
                        }
                        .foregroundColor(.white)
                        .frame(width: 104, height: 34)
                        .background(WidgetPalette.blue)
                        .cornerRadius(9)
                    }
                }

                let nextMode = entry.snapshot.routingLabel.contains("VN") ? "global" : "vn"
                if let modeUrl = URL(string: "proxyan://mode?type=\(nextMode)") {
                    Link(destination: modeUrl) {
                        Text(nextMode == "vn" ? "Chuyển Bỏ qua VN" : "Chuyển Toàn cục")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundColor(WidgetPalette.cyan)
                            .frame(width: 104, height: 26)
                            .background(WidgetPalette.card)
                            .cornerRadius(7)
                    }
                }
            }
        }
        .padding(13)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .proxyanWidgetBg(WidgetPalette.bg)
    }
}

@main
struct ProxyanWidget: Widget {
    let kind: String = "ProxyanStatusWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ProxyanWidgetProvider()) { entry in
            ProxyanWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Proxyan VPN")
        .description("Xem trạng thái VPN, IP đầu ra, tổng dung lượng và bật/tắt hoặc chọn máy chủ nhanh nhất 1 chạm.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

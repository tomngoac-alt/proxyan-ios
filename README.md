# Proxyan Client v5.4 — iOS (TrollStore + Widget) & Android (APK + Hotspot Share)

Ứng dụng VPN/Proxy đa nền tảng (**iOS** dùng SwiftUI + NetworkExtension + WidgetKit + libXray + Tun2SocksKit; **Android** dùng Kotlin + VpnService TUN + Quick Settings Tile + libXray.aar v26.12.31).

## Tải về (bản phát hành hợp nhất v5.4)

Tải cả 2 nền tảng tại cùng 1 trang Release:
- **GitHub Releases**: https://github.com/tomngoac-alt/proxyan-ios/releases/tag/v5.4
- **iOS**: `ProxyanClient-TrollStore.ipa` / `ProxyanClient-TrollStore.tipa` (iOS 15.0+ arm64, cài qua TrollStore, kèm Home Screen Widget Nhỏ & Vừa)
- **Android**: `ProxyanClient-Android.apk` (Android 7.0+, arm64-v8a + armeabi-v7a, đã ký sẵn release key)

## Điểm mới nổi bật trên v5.4

1. **📡 Trạm phát VPN qua Hotspot / Wi-Fi LAN trên Android (2 trong 1)**:
   - Bật 1 chạm mở cổng `SOCKS5 (:1080)` & `HTTP (:8080)` ngay bên trong Xray `inbounds`, tự phát hiện IP Hotspot/LAN và tạo **mã QR** để iPhone/Laptop quét dùng chung đường truyền VPN + Spoof SNI + Fragment.
2. **📲 Quick Settings Tile, Tốc độ trực tiếp trên Notification & Tắt tối ưu Pin 1 chạm (Android)**:
   - Ô bật/tắt nhanh `Proxyan VPN` trên khay Thanh trạng thái Android.
   - Hiển thị tốc độ `↑ ↓ KB/s` trực tiếp trên thông báo nền và nút miễn tối ưu hóa Pin chống ngắt ngầm ban đêm.
3. **📱 iOS Home Screen Widget (Nhỏ & Vừa)**:
   - Xem nhanh trạng thái kết nối, máy chủ + cờ quốc gia, IP công khai, tổng dung lượng và bấm **Bật/Tắt VPN**, **Chọn nhanh nhất** hoặc **Đổi chế độ Bỏ qua VN** ngay từ màn hình chính iPhone.
4. **🛠 Visual Node Editor & Spoof SNI riêng từng máy chủ**:
   - Form sửa trực tiếp `IP/Host`, `Port`, `UUID/Password`, `Transport`, `TLS/Reality`, `SNI`, `WS Host/Path` đồng bộ 2 chiều với link gốc; cho phép đặt **Bug Host / Spoof SNI riêng** cho từng node.
5. **⚡ Real Ping (HTTP 204) xuyên qua cả 8 giao thức**:
   - Đo độ trễ thông mạng thực tế HTTP 204 cho cả `SOCKS5` (hỗ trợ xác thực RFC 1929) & `HTTP` bên cạnh `VLESS / VMess / Trojan / SS / HY2 / WG`.
6. **🛡 Auto-Failover Watchdog & Chuyển mạng Wi-Fi ↔ 4G mượt + DNS Bootstrap**:
   - Tự động chuyển ngầm sang máy chủ dự phòng sống nhanh nhất (ưu tiên node đã Ghim ⭐) khi máy chủ hiện tại mất phản hồi; tự làm mới kết nối khi đổi giữa Wi-Fi và 4G/5G.

## Cấu trúc dự án & Build tự động

- `.github/workflows/build-ipa.yml`: 3 job trên GitHub Actions (`build-ipa` trên macOS + `build-apk` trên Ubuntu JDK 17/Gradle 8.7) gom chung vào 1 release `v5.4`.
- iOS: `project.yml` (XcodeGen, iOS 15.0), `Shared/`, `PacketTunnel/`, `ProxyanWidget/`, `ProxyanClient/`.
- Android: `android/` (`com.proxyan.client`, minSdk 24, target/compileSdk 34, ký bằng `android/app/proxyan-release.jks`).
- Lịch sử & trạng thái dự án: xem `project_full_history.json` và `project_state.json`.

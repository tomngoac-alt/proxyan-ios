# Proxyan Client v5.3 — iOS (TrollStore) & Android (APK)

Ứng dụng VPN/Proxy đa nền tảng (**iOS** dùng SwiftUI + NetworkExtension + libXray + Tun2SocksKit; **Android** dùng Kotlin + VpnService TUN + libXray.aar v26.12.31). Hỗ trợ đầy đủ các giao thức Xray-core, kết nối SOCKS5/HTTP proxy, định tuyến thông minh, Magic V2Ray Spoof SNI & Anti-DPI Fragment, Clash YAML/Subscription, QR, Speedtest, kiểm tra chặn dịch vụ, sao lưu JSON và phím tắt `proxyan://`.

## Tải về (bản phát hành hợp nhất v5.3)

Tải cả 2 nền tảng tại cùng 1 trang Release:
- **GitHub Releases**: https://github.com/tomngoac-alt/proxyan-ios/releases/tag/v5.3
- **iOS**: `ProxyanClient-TrollStore.ipa` / `ProxyanClient-TrollStore.tipa` (iOS 15.0+ arm64, cài qua TrollStore)
- **Android**: `ProxyanClient-Android.apk` (Android 7.0+, arm64-v8a + armeabi-v7a, đã ký sẵn release key)

## Tính năng chính

1. **Kết nối đa giao thức**:
   - Xray-core (VLESS / VMess / Trojan / Shadowsocks / Hysteria2 / WireGuard) và SOCKS5 / HTTP qua TUN toàn máy (IPv4 + IPv6).
   - HTTP proxy hệ thống siêu nhẹ trên iOS (`NEProxySettings`).
2. **Định tuyến & Tối ưu**:
   - Toàn cục hoặc Bỏ qua VN (Web `.vn`, ngân hàng VN, Zalo, VNeID, MoMo đi trực tiếp).
   - Bỏ qua LAN, chặn quảng cáo, chặn cập nhật iOS/Android, DNS DoH, tinh chỉnh MTU/UDP, tự kết nối lại sau khởi động.
3. **Magic V2Ray (Spoof SNI & FinalMask Anti-DPI Fragment)**:
   - Spoof SNI Tự động & Tùy chỉnh kèm preset, `verifyPeerCertByName`, đọc `?spoof=` & `?fm=` từ link.
   - Phân mảnh TCP chống DPI (`finalmask.tcp.fragment`): Magic Chuẩn / Cắt sâu SNI / Nhẹ, kèm thẻ bật nhanh ngay tab Cài đặt.
4. **Quản lý máy chủ & Gói Subscription**:
   - Nhập Clash YAML / V2Ray / Base64, tự làm mới ngầm mỗi 12 giờ, hiển thị hạn mức gói.
   - Quét QR Camera/ảnh, dán link, ghim máy chủ, dọn node chết, tự chọn node nhanh nhất, đo ping từng node / tất cả.
5. **Công cụ mạng & Tiện ích**:
   - Speedtest đo tốc độ mạng, kiểm tra chặn Google/YouTube/TikTok/ChatGPT/Telegram, IP công khai + cờ quốc gia.
   - Sao lưu/khôi phục JSON (file & clipboard), phím tắt URL scheme `proxyan://`, nhật ký hoạt động, tự kiểm tra cập nhật bản mới.

## Cấu trúc dự án & Build tự động

- `.github/workflows/build-ipa.yml`: 3 job trên GitHub Actions (`build-ipa` trên macOS + `build-apk` trên Ubuntu JDK 17/Gradle 8.7) gom chung vào 1 release `v5.3`.
- iOS: `project.yml` (XcodeGen, iOS 15.0), `Shared/`, `PacketTunnel/`, `ProxyanClient/` — tải `libXray` static iOS và ký ad-hoc với entitlements TrollStore + `packet-tunnel-provider`.
- Android: `android/` (`com.proxyan.client`, minSdk 24, target/compileSdk 34, ký bằng `android/app/proxyan-release.jks`) — tự tải `libXray.aar` v26.12.31 trong CI.
- Lịch sử chi tiết nâng cấp: xem `project_full_history.json` và `project_state.json`.

# Proxyan Client v5.5 — iOS (TrollStore + Widget) & Android (APK + Arm64 nhẹ)

Ứng dụng VPN/Proxy đa nền tảng (**iOS** dùng SwiftUI + NetworkExtension + WidgetKit + libXray + Tun2SocksKit; **Android** dùng Kotlin + VpnService TUN + Quick Settings Tile + libXray.aar v26.12.31).

## Tải về (bản phát hành hợp nhất v5.5)

Tải cả 2 nền tảng tại cùng 1 trang Release:
- **GitHub Releases**: https://github.com/tomngoac-alt/proxyan-ios/releases/tag/v5.5
- **iOS**: `ProxyanClient-TrollStore.ipa` / `ProxyanClient-TrollStore.tipa` (iOS 15.0+ arm64, cài qua TrollStore, kèm Home Screen Widget Nhỏ & Vừa)
- **Android (arm64-v8a, nhẹ ~36 MB)**: `ProxyanClient-Android-arm64-v8a.apk` (Android 7.0+, đã ký sẵn release key)
- **Android (đầy đủ arm64 + armeabi-v7a)**: `ProxyanClient-Android.apk`

## Điểm mới nổi bật trên v5.5

1. **🇻🇳 Bỏ qua VN v5.5 chuẩn 1.274 dải CIDR IP Việt Nam (VNNIC/APNIC)**:
   - Tích hợp sẵn 1.274 supernet IPv4 (~19 KB) cho chế độ Bỏ qua VN + định tuyến thông minh IP/CIDR/tên miền/từ khóa (`keyword:`, `full:`, `regexp:`).
2. **🔍 Quét Bug Host 4G & IP Sạch Cloudflare 1 chạm**:
   - Đo TLS `:443` thực tế trên SIM/Wi-Fi hiện tại, chọn nhanh Bug Host nhanh nhất (`Dùng SNI` / `Gắn Node`) hoặc đổi sang IP sạch Cloudflare gần nhất (kèm mã airport `SGN/SIN/HKG`).
3. **⚡ Multiplex (Mux + XUDP Full-Cone NAT) & Gói mồi UDP Noise (FinalMask)**:
   - Gộp luồng giảm độ trễ mở trang mới & cổng NAT UDP ổn định (4/8/16 luồng, tự an toàn với VLESS Vision); gói mồi UDP Noise chống bóp `QUIC / Hysteria2 / WireGuard`.
4. **📶 Smart Auto-VPN theo Wi-Fi/4G & DNS/UDP Test**:
   - Tự bật VPN khi ra 4G/5G, tự tắt khi vào Wi-Fi hoặc các Wi-Fi tin cậy tự chọn (SSID).
   - Kiểm tra rò rỉ DNS (EDNS + Cloudflare Edge) và UDP STUN thực tế (RFC 5389).
5. **📦 Tự cập nhật APK trong ứng dụng (Android) & APK arm64 nhẹ**:
   - Tải APK ngay trong app kèm thanh tiến độ %, tự chọn bản `arm64-v8a` nhẹ (~36 MB) theo ABI và mở trình cài đặt đè qua FileProvider.
6. **Nâng cấp giao diện Android ngang iOS**:
   - Đầy đủ thẻ Mux/UDP Noise, Smart Auto-VPN + Wi-Fi tin cậy, Scanner Bug Host/Clean IP, DNS & UDP test, định tuyến IP/CIDR/keyword.

## Cấu trúc dự án & Build tự động

- `.github/workflows/build-ipa.yml`: 3 job trên GitHub Actions (`build-ipa` trên macOS + `build-apk` trên Ubuntu JDK 17/Gradle 8.7, xuất cả APK arm64-v8a và universal) gom chung vào 1 release `v5.5`.
- iOS: `project.yml` (XcodeGen, iOS 15.0), `Shared/`, `PacketTunnel/`, `ProxyanWidget/`, `ProxyanClient/`.
- Android: `android/` (`com.proxyan.client`, minSdk 24, target/compileSdk 34, ký bằng `android/app/proxyan-release.jks`).
- Lịch sử & trạng thái dự án: xem `project_full_history.json` và `project_state.json`.

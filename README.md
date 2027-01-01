# Proxyan Client iOS v2.0 Pro (TrollStore)

Ứng dụng iPhone (iOS 14.0+) kết nối toàn máy qua proxy **Proxyan** đang phát từ điện thoại Android.

## Tổng hợp toàn bộ tính năng v2.0 Pro
1. **2 chế độ kết nối linh hoạt**:
   - **SOCKS5 Full-Tunnel (Toàn máy TCP + UDP)**: dùng lõi C `hev-socks5-tunnel` (`Tun2SocksKit`) đẩy 100% trình duyệt, YouTube, TikTok, Discord, game online và DNS UDP qua Proxyan `:1080`, chỉ tốn **~2–4 MB RAM** trong `NEPacketTunnelProvider` (không bị iOS jetsam giết trên iPhone cũ).
   - **HTTP / HTTPS Proxy (Siêu nhẹ)**: dùng `NEProxySettings` tích hợp sẵn của iOS (~0 MB RAM) cho cổng `:8080`, kèm danh sách bỏ qua tên miền (`captive.apple.com, *.local`).
2. **🔍 Tự tìm IP Android Hotspot (Auto-Detect Gateway)**:
   - Tự quét card Wi-Fi `en0` của iPhone để điền đúng IP máy Android phát mạng (ví dụ `192.168.43.1`, `192.168.184.1`... kể cả trên Android 11+ tự nhảy IP ngẫu nhiên mỗi lần bật Hotspot!).
   - Tự động loại trừ đúng dải mạng Hotspot hiện tại và mạng LAN nội bộ ra khỏi TUN để **không bao giờ bị vòng lặp mạng (routing loop)**.
3. **⚡ Đo Ping TCP (`ms`) & Khung kiểm tra IP hiện tại (kiểu VPSTTT)**:
   - Bấm **⚡ Đo Ping** để kiểm tra độ trễ kết nối tới máy Android trước và trong khi nối.
   - Tự động kiểm tra và hiển thị **IP công cộng + Quốc gia + Nhà mạng/VPN** ngay sau khi kết nối thành công.
4. **Quản lý nhiều Hồ sơ Proxy & Nhập/Xuất Link 1 chạm**:
   - Lưu danh sách nhiều máy chủ proxy, đổi nhanh 1 chạm.
   - **📋 Dán link** (`socks5://user:pass@ip:port#Tên` hoặc `http://...`) từ Clipboard và **📤 Copy link** để chia sẻ/sao lưu.
5. **Tối ưu & Theo dõi chuyên sâu (Dark OLED v2.0)**:
   - Hiển thị **Tốc độ ↑↓ realtime**, **Đồng hồ đếm thời gian kết nối (`00:00:00`)**, **Mức RAM app đang dùng (`MB`)**.
   - Lưu bền vững **Phiên này** & **Tổng MB/GB đã dùng** + **Nhật ký hoạt động** qua App Group (cài đè bản mới không mất).
   - Tùy chọn **VPN On-Demand (Tự giữ kết nối khi khóa màn hình)** (tự tắt On-Demand sạch sẽ khi bấm Ngắt kết nối).
6. **Xuất tự động cả `.ipa` và `.tipa` chuẩn TrollStore**:
   - Tự ký ad-hoc bằng `ldid` kèm entitlements `packet-tunnel-provider` + `application-groups` cho mọi framework, `.appex` và `.app`, đồng thời tự tạo **GitHub Release** tải trực tiếp trên Safari iPhone mở thẳng vào TrollStore.

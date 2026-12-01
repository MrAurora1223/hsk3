# App iOS HSK 3 (Capacitor) — cách build và cài (Windows + Apple ID miễn phí)

1. Upload lên repo MrAurora1223/hsk3 (giữ đúng đường dẫn): `index.html`, `sw.js`, thư mục `ios-app/`, file `.github/workflows/ios-build.yml`.
2. GitHub → tab **Actions** → "Build app iOS" → **Run workflow** (lần đầu có thể phải bấm bật Actions). Chờ 10–15 phút.
3. Mở lượt chạy xanh → mục **Artifacts** → tải `HSK3-ipa` → giải nén ra `HSK3.ipa`. Lượt đỏ: chụp bước bị lỗi gửi Claude.
4. Máy Windows: cài **iTunes** và **iCloud** bản tải từ apple.com (không dùng bản Microsoft Store), cài **Sideloadly** (sideloadly.io).
5. Cắm iPhone bằng cáp, bấm "Tin cậy". Kéo `HSK3.ipa` vào Sideloadly, nhập Apple ID, bấm Start (nhập mã xác minh nếu hỏi).
6. iPhone: Cài đặt → Cài đặt chung → Quản lý VPN & thiết bị → tin cậy Apple ID của m. Cài đặt → Quyền riêng tư & Bảo mật → **Chế độ nhà phát triển** → Bật (máy khởi động lại).
7. Mở app HSK 3: Tôi → Cài đặt → Đồng bộ → dán token gist để kéo tiến độ (dữ liệu app iOS tách riêng với bản web). Đặt Nhắc học ở thẻ "Nhắc học (app iOS)".
8. **Mỗi 7 ngày** mở Sideloadly cài lại `HSK3.ipa` (bản mới nhất ở Actions) — không xoá app thì dữ liệu còn nguyên. Quá 7 ngày app không mở được, cài lại là chạy.

Cập nhật app: upload `index.html` mới như mọi khi → Actions tự build `.ipa` mới → cài đè bằng Sideloadly. Bản web vẫn chạy bình thường.

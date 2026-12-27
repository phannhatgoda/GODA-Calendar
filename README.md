# GODA Calendar

Widget lịch Âm – Dương Việt Nam & đồng bộ đa lịch dành cho macOS, đồng bộ nhận diện thương hiệu **GODA** (`#152A51` Navy · `#1C3D73` Cobalt · `#2A92C2` Ocean Blue · `#3BF0CD` Mint).

## Tính năng chính
- **Đổi kích thước tự do** (kéo cạnh/góc hoặc chọn preset), kéo thả mượt ở mọi vị trí trên widget.
- **Đổi độ trong suốt, kính mờ & màu sắc** (mặc định bộ màu **GODA Navy** / **GODA Glass** / **GODA Sáng**, kèm tuỳ chỉnh màu tự do).
- **Lịch Âm – Dương Việt Nam chuẩn (UTC+7)** theo thuật toán Hồ Ngọc Đức: Can Chi, tháng nhuận, ngày lễ Việt Nam, nổi bật Mùng 1 & Rằm, nút **Hôm nay** về nhanh.
- **Tự động đồng bộ đa lịch:**
  - Google Calendar / iCloud / Outlook qua Lịch macOS (EventKit) — tự đẩy sự kiện mới tạo lên Google.
  - Link iCal / `.ics` trực tiếp (vd: GODA OPS, Google Calendar secret URL) — bấm đúp mở thẳng link gốc.
- **Thêm & xoá nhanh sự kiện ngay trên widget:** chỉ cho phép xoá các sự kiện được tạo từ widget (bảo vệ an toàn sự kiện từ Google / GODA OPS).
- **Báo cập nhật & tự động cập nhật qua GitHub Releases:**
  - Tự kiểm tra bản mới mỗi 12 giờ.
  - Bấm 1 lần để tải, thay thế app cũ và tự khởi động lại (hoặc bật **Tự động tải và cài đặt** trong tab *Cập nhật*).

## Cài đặt cho người dùng macOS
1. Mở file **`GODA-Calendar-1.0.0.dmg`** (hoặc giải nén **`GODA-Calendar-1.0.0.zip`**).
2. Kéo **`GODA Calendar.app`** vào thư mục **Applications**.
3. **Lần đầu mở** (do app ký ad-hoc, chưa có Apple Developer ID notarization):
   - Nhấn **chuột phải** vào `GODA Calendar.app` → chọn **Open** → bấm **Open** xác nhận.
   - *(Hoặc chạy trong Terminal nếu macOS chặn: `xattr -cr "/Applications/GODA Calendar.app"`.)*
4. Khi macOS hỏi quyền **Truy cập Lịch (Full Access)** → bấm **Cho phép** để đồng bộ lịch Google/iCloud.

## Phát hành bản cập nhật mới (dành cho tác giả)
1. Tạo repo GitHub (mặc định: `phannhatgoda/GODA-Calendar`).
2. Chạy 1 lệnh:
   ```bash
   chmod +x release.sh
   ./release.sh 1.0.1 "Mô tả những điểm mới"
   ```
   *(Hoặc đẩy tag `git tag v1.0.1 && git push --tags` để GitHub Actions tự build Universal DMG/ZIP và tạo Release.)*
3. Mọi máy đang cài `GODA Calendar` sẽ tự nhận thông báo có bản mới và cập nhật chỉ với 1 bấm!

## Tác giả
Phan Nhật · **GODA.MEDIA** (`www.goda.media`)

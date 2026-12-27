import SwiftUI
import AppKit

final class SettingsFormState: ObservableObject {
    @Published var newICSName: String = ""
    @Published var newICSURL: String = ""
    @Published var newICSColor: Color = .blue
    @Published var icsAddError: String?
    @Published var isAddingICS: Bool = false
}

struct SettingsView: View {
    @ObservedObject var settings: SettingsStore
    @ObservedObject var syncManager: CalendarSyncManager
    @ObservedObject var updateManager: UpdateManager
    @ObservedObject var lockScreen = LockScreenManager.shared
    @ObservedObject var form: SettingsFormState

    var body: some View {
        TabView {
            appearanceTab
                .tabItem { Label("Giao diện", systemImage: "paintpalette") }

            displayTab
                .tabItem { Label("Hiển thị", systemImage: "calendar") }

            syncTab
                .tabItem { Label("Đồng bộ lịch", systemImage: "arrow.triangle.2.circlepath") }

            windowTab
                .tabItem { Label("Cửa sổ", systemImage: "macwindow") }

            updatesTab
                .tabItem { Label("Cập nhật", systemImage: "arrow.down.circle") }
        }
        .padding(16)
        .frame(width: 520, height: 570)
    }

    // MARK: - Appearance Tab
    private var appearanceTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                groupCard(title: "Bộ màu nhanh (Presets)") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 8) {
                        ForEach(ThemePreset.presets) { preset in
                            Button {
                                settings.applyPreset(preset)
                            } label: {
                                VStack(spacing: 5) {
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(preset.backgroundColor.withAlpha(max(0.2, preset.backgroundOpacity)))
                                            .frame(height: 30)
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                    .strokeBorder(
                                                        settings.selectedPresetId == preset.id
                                                            ? Color.accentColor
                                                            : preset.borderColor.withAlpha(0.6),
                                                        lineWidth: settings.selectedPresetId == preset.id ? 2 : 1
                                                    )
                                            )
                                        HStack(spacing: 4) {
                                            Circle().fill(preset.accentColor.color).frame(width: 8, height: 8)
                                            Circle().fill(preset.lunarColor.color).frame(width: 8, height: 8)
                                            Circle().fill(preset.textColor.color).frame(width: 8, height: 8)
                                        }
                                    }
                                    Text(preset.name)
                                        .font(.system(size: 10.5, weight: settings.selectedPresetId == preset.id ? .bold : .regular))
                                        .lineLimit(1)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                groupCard(title: "Độ trong suốt & Hiệu ứng kính") {
                    sliderRow(
                        label: "Độ mờ nền",
                        value: Binding(
                            get: { settings.backgroundOpacity },
                            set: {
                                settings.backgroundOpacity = $0
                                settings.selectedPresetId = "custom"
                            }
                        ),
                        range: 0...1,
                        valueText: "\(Int(round(settings.backgroundOpacity * 100)))%"
                    )

                    Toggle("Bật kính mờ (Blur wallpaper)", isOn: Binding(
                        get: { settings.useBlur },
                        set: {
                            settings.useBlur = $0
                            settings.onWindowStyleChanged?()
                        }
                    ))

                    if settings.useBlur {
                        Picker("Chất liệu kính", selection: Binding(
                            get: { settings.blurStyle },
                            set: {
                                settings.blurStyle = $0
                                settings.onWindowStyleChanged?()
                            }
                        )) {
                            ForEach(GlassMaterialStyle.allCases) { style in
                                Text(style.label).tag(style)
                            }
                        }
                    }

                    sliderRow(
                        label: "Bo góc",
                        value: $settings.cornerRadius,
                        range: 0...38,
                        valueText: "\(Int(round(settings.cornerRadius))) px"
                    )

                    HStack(spacing: 20) {
                        Toggle("Viền mỏng", isOn: $settings.showBorder)
                        Toggle("Đổ bóng", isOn: Binding(
                            get: { settings.showShadow },
                            set: {
                                settings.showShadow = $0
                                settings.onWindowStyleChanged?()
                            }
                        ))
                    }
                }

                groupCard(title: "Tuỳ chỉnh màu sắc") {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                        colorPickerRow(title: "Màu nền", binding: colorBinding(\.backgroundColor))
                        colorPickerRow(title: "Chữ chính", binding: colorBinding(\.textColor))
                        colorPickerRow(title: "Chữ phụ / Cuối tuần", binding: colorBinding(\.secondaryTextColor))
                        colorPickerRow(title: "Màu nhấn / Hôm nay", binding: colorBinding(\.accentColor))
                        colorPickerRow(title: "Màu âm lịch", binding: colorBinding(\.lunarColor))
                        colorPickerRow(title: "Màu viền", binding: colorBinding(\.borderColor))
                    }
                }

                groupCard(title: "Kích thước widget (có thể kéo góc trực tiếp)") {
                    HStack(spacing: 6) {
                        sizeButton("Gọn (230×250)", w: 230, h: 250)
                        sizeButton("Vừa (300×330)", w: 300, h: 330)
                        sizeButton("Lớn (420×400)", w: 420, h: 400)
                        sizeButton("Rộng (640×380)", w: 640, h: 380)
                    }

                    sliderRow(
                        label: "Chiều rộng",
                        value: Binding(
                            get: { settings.windowWidth },
                            set: { settings.setSizePreset(width: $0, height: settings.windowHeight) }
                        ),
                        range: 210...1000,
                        valueText: "\(Int(round(settings.windowWidth))) px"
                    )

                    sliderRow(
                        label: "Chiều cao",
                        value: Binding(
                            get: { settings.windowHeight },
                            set: { settings.setSizePreset(width: settings.windowWidth, height: $0) }
                        ),
                        range: 225...800,
                        valueText: "\(Int(round(settings.windowHeight))) px"
                    )

                    sliderRow(
                        label: "Tỉ lệ chữ",
                        value: $settings.fontScale,
                        range: 0.8...1.45,
                        valueText: "\(Int(round(settings.fontScale * 100)))%"
                    )
                }
            }
            .padding(.vertical, 4)
        }
    }

    // MARK: - Display Tab
    private var displayTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                groupCard(title: "Lịch Âm – Dương Việt Nam (UTC+7)") {
                    Toggle("Hiển thị ngày âm lịch trên từng ô ngày", isOn: $settings.showLunarDates)
                    Toggle("Hiển thị Can Chi (Ngày / Tháng / Năm) ở cỡ vừa & lớn", isOn: $settings.showCanChi)
                    Toggle("Hiển thị ngày lễ Việt Nam & Tết", isOn: $settings.showHolidays)
                    Toggle("Làm nổi bật Mùng 1 và ngày Rằm (15 ÂL)", isOn: $settings.highlightSpecialLunarDays)
                }

                groupCard(title: "Bố cục lịch") {
                    Picker("Ngày bắt đầu tuần", selection: $settings.startWeekOnMonday) {
                        Text("Thứ Hai (T2 – CN)").tag(true)
                        Text("Chủ Nhật (CN – T7)").tag(false)
                    }
                    .pickerStyle(.segmented)

                    Toggle("Đánh dấu màu cuối tuần (T7, CN)", isOn: $settings.showWeekendHighlight)
                    Toggle("Hiển thị số thứ tự tuần trong năm", isOn: $settings.showWeekNumbers)
                }

                groupCard(title: "Hiển thị sự kiện") {
                    Toggle("Chấm màu sự kiện dưới mỗi ngày", isOn: $settings.showEventIndicators)
                    Toggle("Hiện tên sự kiện trực tiếp trong ô khi widget lớn", isOn: $settings.showEventPillsWhenLarge)

                    Picker("Danh sách sự kiện ngày đang chọn", selection: $settings.agendaLayout) {
                        ForEach(AgendaLayoutMode.allCases) { mode in
                            Text(mode.label).tag(mode)
                        }
                    }
                }
            }
            .padding(.vertical, 4)
        }
    }

    // MARK: - Sync Tab
    private var syncTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                groupCard(title: "Đồng bộ tự động") {
                    Toggle("Bật đồng bộ sự kiện lịch", isOn: Binding(
                        get: { settings.syncEnabled },
                        set: {
                            settings.syncEnabled = $0
                            settings.onSyncSettingsChanged?()
                        }
                    ))

                    HStack {
                        Picker("Tần suất tự cập nhật", selection: Binding(
                            get: { settings.autoSyncMinutes },
                            set: {
                                settings.autoSyncMinutes = $0
                                settings.onSyncSettingsChanged?()
                            }
                        )) {
                            Text("5 phút").tag(5)
                            Text("15 phút").tag(15)
                            Text("30 phút").tag(30)
                            Text("60 phút").tag(60)
                        }
                        Spacer()
                        Button {
                            Task { await syncManager.syncAll(forceICSFetch: true) }
                        } label: {
                            HStack(spacing: 5) {
                                if syncManager.isSyncing {
                                    ProgressView().controlSize(.small)
                                } else {
                                    Image(systemName: "arrow.triangle.2.circlepath")
                                }
                                Text("Đồng bộ ngay")
                            }
                        }
                        .disabled(syncManager.isSyncing)
                    }

                    Text(syncManager.syncStatusText)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                groupCard(title: "Lịch macOS (Google, iCloud, Outlook...)") {
                    if !syncManager.hasFullAccess {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Kết nối Google Calendar / iCloud / Outlook qua Cài đặt macOS (Internet Accounts) để widget tự động lấy lịch theo thời gian thực.")
                                .font(.caption)
                                .foregroundColor(.secondary)
                            HStack {
                                Button("Cấp quyền truy cập Lịch") {
                                    syncManager.requestCalendarAccess()
                                }
                                .buttonStyle(.borderedProminent)
                                Button("Mở Quyền riêng tư") {
                                    syncManager.openSystemCalendarSettings()
                                }
                            }
                        }
                    } else {
                        if syncManager.availableCalendars.isEmpty {
                            Text("Chưa tìm thấy lịch nào. Hãy thêm tài khoản Google trong Tài khoản Internet.")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        } else {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(syncManager.availableCalendars) { cal in
                                    Toggle(isOn: Binding(
                                        get: { settings.isCalendarEnabled(id: cal.id) },
                                        set: { settings.setCalendarEnabled(id: cal.id, enabled: $0) }
                                    )) {
                                        HStack(spacing: 7) {
                                            Circle()
                                                .fill(cal.color.color)
                                                .frame(width: 9, height: 9)
                                            Text(cal.title)
                                                .font(.system(size: 12))
                                            Spacer()
                                            Text(cal.sourceTitle)
                                                .font(.caption2)
                                                .foregroundColor(.secondary)
                                        }
                                    }
                                }
                            }
                        }
                        HStack {
                            Button("Thêm tài khoản Google / Outlook...") {
                                syncManager.openInternetAccountsSettings()
                            }
                            Spacer()
                            Button("Mở app Lịch") {
                                syncManager.openAppleCalendarApp()
                            }
                        }
                        .padding(.top, 4)
                    }
                }

                groupCard(title: "Link iCal / Google Calendar (.ics) trực tiếp") {
                    Text("Dán đường dẫn bí mật dạng iCal (.ics / webcal://) từ Google Calendar → Cài đặt lịch → Địa chỉ bí mật ở định dạng iCal.")
                        .font(.caption)
                        .foregroundColor(.secondary)

                    if !settings.icsSubscriptions.isEmpty {
                        VStack(spacing: 6) {
                            ForEach(settings.icsSubscriptions) { sub in
                                HStack(spacing: 8) {
                                    Toggle("", isOn: Binding(
                                        get: { sub.isEnabled },
                                        set: { newVal in
                                            if let idx = settings.icsSubscriptions.firstIndex(where: { $0.id == sub.id }) {
                                                settings.icsSubscriptions[idx].isEnabled = newVal
                                                settings.save()
                                                settings.onSyncSettingsChanged?()
                                            }
                                        }
                                    ))
                                    .labelsHidden()
                                    Circle()
                                        .fill(sub.color.color)
                                        .frame(width: 9, height: 9)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(sub.name)
                                            .font(.system(size: 12, weight: .medium))
                                        if let err = sub.lastError {
                                            Text(err)
                                                .font(.caption2)
                                                .foregroundColor(.red)
                                        } else {
                                            Text(sub.urlString)
                                                .font(.caption2)
                                                .foregroundColor(.secondary)
                                                .lineLimit(1)
                                        }
                                    }
                                    Spacer()
                                    Button {
                                        syncManager.removeICSSubscription(id: sub.id)
                                    } label: {
                                        Image(systemName: "trash")
                                            .foregroundColor(.red.opacity(0.85))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .padding(.vertical, 2)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            TextField("Tên lịch (vd: Công việc Google)", text: $form.newICSName)
                                .textFieldStyle(.roundedBorder)
                            ColorPicker("", selection: $form.newICSColor, supportsOpacity: false)
                                .labelsHidden()
                        }
                        HStack(spacing: 6) {
                            TextField("https://calendar.google.com/calendar/ical/...", text: $form.newICSURL)
                                .textFieldStyle(.roundedBorder)
                            Button("Dán") {
                                if let str = NSPasteboard.general.string(forType: .string) {
                                    form.newICSURL = str.trimmingCharacters(in: .whitespacesAndNewlines)
                                    form.icsAddError = nil
                                }
                            }
                            Button(form.isAddingICS ? "Đang tải..." : "Thêm") {
                                Task {
                                    form.isAddingICS = true
                                    let err = await syncManager.addICSSubscription(
                                        name: form.newICSName,
                                        urlString: form.newICSURL,
                                        color: CodableColor(color: form.newICSColor)
                                    )
                                    form.isAddingICS = false
                                    form.icsAddError = err
                                    if err == nil {
                                        form.newICSName = ""
                                        form.newICSURL = ""
                                    }
                                }
                            }
                            .disabled(form.isAddingICS || form.newICSURL.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                        if let err = form.icsAddError {
                            Text(err)
                                .font(.caption)
                                .foregroundColor(.red)
                        }
                    }
                }
            }
            .padding(.vertical, 4)
        }
    }

    // MARK: - Window Tab
    private var windowTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                groupCard(title: "Vị trí hiển thị") {
                    Picker("Chế độ cửa sổ", selection: Binding(
                        get: { settings.windowLevel },
                        set: {
                            settings.windowLevel = $0
                            settings.onWindowStyleChanged?()
                        }
                    )) {
                        ForEach(WidgetWindowLevel.allCases) { level in
                            Text(level.label).tag(level)
                        }
                    }
                    .pickerStyle(.radioGroup)

                    Text(settings.windowLevel.description)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                groupCard(title: "Điều khiển & Hệ thống") {
                    Toggle("Khoá vị trí & kích thước (tránh kéo nhầm)", isOn: Binding(
                        get: { settings.isLocked },
                        set: {
                            settings.isLocked = $0
                            settings.onWindowStyleChanged?()
                        }
                    ))

                    Toggle("Khởi động cùng macOS", isOn: Binding(
                        get: { settings.launchAtLogin },
                        set: { settings.setLaunchAtLogin($0) }
                    ))

                    HStack {
                        Button("Đưa widget về giữa trên màn hình") {
                            if let main = NSScreen.main?.visibleFrame {
                                settings.windowX = Double(main.midX - settings.windowWidth / 2)
                                settings.windowY = Double(main.maxY - settings.windowHeight - 28)
                                settings.hasSavedPosition = true
                                settings.onWindowStyleChanged?()
                            }
                        }
                        Spacer()
                        Button("Thoát ứng dụng", role: .destructive) {
                            NSApp.terminate(nil)
                        }
                    }
                    .padding(.top, 4)
                }

                groupCard(title: "Màn hình khoá & Màn hình chờ") {
                    Text("macOS không cho app bên thứ 3 đặt cửa sổ trực tiếp lên màn hình khoá mật khẩu. Bạn có thể dùng 2 cách native dưới đây:")
                        .font(.caption)
                        .foregroundColor(.secondary)

                    Divider()

                    VStack(alignment: .leading, spacing: 6) {
                        Text("1. Dòng chữ trên màn hình khoá")
                            .font(.system(size: 12, weight: .semibold))
                        Text(lockScreen.currentLoginText.isEmpty
                             ? "Chưa bật. Khi bật, macOS sẽ hỏi mật khẩu máy 1 lần để ghi dòng chữ hệ thống."
                             : "Đang hiện: \"\(lockScreen.currentLoginText)\"")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        HStack(spacing: 8) {
                            Button("Cập nhật theo hôm nay") {
                                let text = lockScreen.formatLockScreenMessage(events: syncManager.events(on: Date()))
                                lockScreen.applyLoginWindowText(text)
                            }
                            if !lockScreen.currentLoginText.isEmpty {
                                Button("Gỡ bỏ", role: .destructive) {
                                    lockScreen.clearLoginWindowText()
                                }
                            }
                        }
                        if !lockScreen.loginTextStatus.isEmpty {
                            Text(lockScreen.loginTextStatus)
                                .font(.caption2)
                                .foregroundColor(.accentColor)
                        }
                    }

                    Divider()

                    VStack(alignment: .leading, spacing: 6) {
                        Text("2. Màn hình chờ Lịch Âm Dương (Screen Saver)")
                            .font(.system(size: 12, weight: .semibold))
                        Text(lockScreen.isScreenSaverInstalled
                             ? "Đã cài \"GODA Calendar.saver\". Hiển thị giờ, lịch dương/âm và sự kiện hôm nay khi máy nghỉ."
                             : "Cài gói màn hình chờ chính chủ của GODA Calendar vào ~/Library/Screen Savers/.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        HStack(spacing: 8) {
                            Button(lockScreen.isScreenSaverInstalled ? "Cài lại / Cập nhật" : "Cài đặt Màn hình chờ") {
                                lockScreen.writeScreenSaverSnapshot(events: syncManager.events)
                                lockScreen.installScreenSaver()
                            }
                            if lockScreen.isScreenSaverInstalled {
                                Button("Mở Cài đặt") {
                                    lockScreen.openScreenSaverSettings()
                                }
                                Button("Gỡ", role: .destructive) {
                                    lockScreen.removeScreenSaver()
                                }
                            }
                        }
                        if !lockScreen.saverStatus.isEmpty {
                            Text(lockScreen.saverStatus)
                                .font(.caption2)
                                .foregroundColor(.accentColor)
                        }
                    }
                }

                groupCard(title: "Mẹo sử dụng") {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("• Kéo giữ chuột qua nhiều ngày trên lưới lịch để thêm sự kiện dài ngày (giống Google Calendar).")
                        Text("• Kéo ở thanh tiêu đề, viền ngoài hoặc panel bên phải (hoặc giữ ⌥/⌘ khi kéo) để di chuyển widget.")
                        Text("• Rê chuột ra cạnh hoặc góc widget để kéo đổi kích thước tự do.")
                        Text("• Bấm chuột phải lên widget hoặc icon trên thanh Menu Bar để tuỳ chỉnh nhanh.")
                        Text("• Bấm đúp vào một sự kiện để mở app Lịch hoặc link cuộc họp / GODA OPS.")
                        Text("• Chỉ có thể xoá nhanh sự kiện được tạo từ widget (biểu tượng thùng rác).")
                    }
                    .font(.caption)
                    .foregroundColor(.secondary)
                }
            }
            .padding(.vertical, 4)
        }
    }

    // MARK: - Updates Tab
    private var updatesTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                groupCard(title: "Phiên bản GODA Calendar") {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("GODA Calendar v\(updateManager.currentVersion)")
                                .font(.system(size: 14, weight: .bold))
                            Text(updateManager.statusText)
                                .font(.caption)
                                .foregroundColor(updateManager.hasUpdateAvailable ? Color(nsColor: NSColor(srgbRed: 0.05, green: 0.65, blue: 0.55, alpha: 1)) : .secondary)
                        }
                        Spacer()
                        if updateManager.isChecking || updateManager.isDownloading {
                            ProgressView().controlSize(.small)
                        }
                        Button("Kiểm tra ngay") {
                            updateManager.checkForUpdates(userInitiated: true)
                        }
                        .disabled(updateManager.isChecking || updateManager.isDownloading)
                    }

                    if let newVer = updateManager.availableVersion {
                        Divider()
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Có bản mới: v\(newVer)")
                                .font(.system(size: 12.5, weight: .semibold))
                            if !updateManager.availableReleaseNotes.isEmpty {
                                Text(updateManager.availableReleaseNotes)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .lineLimit(6)
                            }
                            HStack {
                                Button(updateManager.availableZipURL != nil ? "Cập nhật ngay lên v\(newVer)" : "Mở trang tải về") {
                                    updateManager.installAvailableUpdate()
                                }
                                .buttonStyle(.borderedProminent)
                                .disabled(updateManager.isDownloading)

                                Button("Xem chi tiết") {
                                    if let url = updateManager.availableReleaseURL {
                                        NSWorkspace.shared.open(url)
                                    }
                                }
                            }
                        }
                    }
                }

                groupCard(title: "Cập nhật tự động") {
                    Toggle("Tự động kiểm tra bản mới (mỗi 12 giờ)", isOn: $settings.autoCheckUpdates)
                    Toggle("Tự động tải và cài đặt khi có bản mới", isOn: $settings.autoInstallUpdates)
                    Text("Khi tắt tự cài đặt, app sẽ báo nút cập nhật trên widget và Menu Bar để bạn chủ động bấm cài đặt.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                groupCard(title: "Giới thiệu") {
                    Text("GODA Calendar — Lịch Âm Dương & đồng bộ đa lịch cho macOS.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Text("Phát triển bởi Phan Nhật · GODA.MEDIA (www.goda.media)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .padding(.vertical, 4)
        }
    }

    // MARK: - Helpers
    private func colorBinding(_ keyPath: ReferenceWritableKeyPath<SettingsStore, CodableColor>) -> Binding<Color> {
        Binding(
            get: { settings[keyPath: keyPath].color },
            set: {
                settings[keyPath: keyPath] = CodableColor(color: $0)
                settings.selectedPresetId = "custom"
            }
        )
    }

    @ViewBuilder
    private func groupCard<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(.primary)
            content()
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.45), lineWidth: 0.7)
        )
    }

    @ViewBuilder
    private func sliderRow(label: String, value: Binding<Double>, range: ClosedRange<Double>, valueText: String) -> some View {
        HStack {
            Text(label)
                .frame(width: 90, alignment: .leading)
                .font(.system(size: 12))
            Slider(value: value, in: range)
            Text(valueText)
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(.secondary)
                .frame(width: 52, alignment: .trailing)
        }
    }

    @ViewBuilder
    private func colorPickerRow(title: String, binding: Binding<Color>) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 12))
            Spacer()
            ColorPicker("", selection: binding, supportsOpacity: false)
                .labelsHidden()
        }
    }

    @ViewBuilder
    private func sizeButton(_ title: String, w: Double, h: Double) -> some View {
        Button(title) {
            settings.setSizePreset(width: w, height: h)
        }
        .controlSize(.small)
    }
}

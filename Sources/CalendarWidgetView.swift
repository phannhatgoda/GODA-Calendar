import SwiftUI
import AppKit

struct CalendarDayItem: Identifiable {
    let date: Date
    let dayNumber: Int
    let isCurrentMonth: Bool
    let isToday: Bool
    let weekday: Int // 1=Sun, 7=Sat
    let lunar: LunarDate
    let holiday: VietnameseHoliday?
    var id: String {
        let cal = Calendar.current
        let c = cal.dateComponents([.year, .month, .day], from: date)
        return "\(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 0)"
    }
}

struct DayFramePreferenceKey: PreferenceKey {
    static var defaultValue: [Date: CGRect] = [:]
    static func reduce(value: inout [Date: CGRect], nextValue: () -> [Date: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

final class WidgetViewState: ObservableObject {
    @Published var displayedMonth: Date = Calendar.current.startOfDay(for: Date())
    @Published var selectedDate: Date = Calendar.current.startOfDay(for: Date())
    @Published var isHovering: Bool = false
    @Published var showDayPopover: Bool = false
    @Published var showQuickAddSheet: Bool = false
    @Published var todayAnchor: Date = Calendar.current.startOfDay(for: Date())
    @Published var dragSelectionStart: Date? = nil
    @Published var dragSelectionEnd: Date? = nil

    // Non-published cache updated via PreferenceKey so layout updates never trigger redraw loops.
    var dayCellFramesTopLeft: [Date: CGRect] = [:]
    let quickAddForm = QuickAddState()

    func date(atAppKitPoint point: NSPoint, windowHeight: CGFloat) -> Date? {
        let topLeftPoint = CGPoint(x: point.x, y: windowHeight - point.y)
        for (date, frame) in dayCellFramesTopLeft {
            if frame.contains(topLeftPoint) {
                return date
            }
        }
        return nil
    }

    func isDateInDragSelection(_ date: Date) -> Bool {
        guard let s = dragSelectionStart, let e = dragSelectionEnd else { return false }
        let cal = Calendar.current
        let d = cal.startOfDay(for: date)
        let lo = cal.startOfDay(for: min(s, e))
        let hi = cal.startOfDay(for: max(s, e))
        return d >= lo && d <= hi
    }

    func openQuickAdd(startDate: Date, endDate: Date, defaultAllDay: Bool = false) {
        let cal = Calendar.current
        let lo = cal.startOfDay(for: min(startDate, endDate))
        let hi = cal.startOfDay(for: max(startDate, endDate))
        quickAddForm.title = ""
        quickAddForm.startDate = lo
        quickAddForm.endDate = hi
        quickAddForm.isAllDay = defaultAllDay
        quickAddForm.notes = ""
        quickAddForm.errorMessage = nil
        showDayPopover = false
        showQuickAddSheet = true
    }
}

struct CalendarWidgetView: View {
    @ObservedObject var settings: SettingsStore
    @ObservedObject var syncManager: CalendarSyncManager
    @ObservedObject var updateManager: UpdateManager
    @ObservedObject var uiState: WidgetViewState
    let openSettingsAction: () -> Void

    private var calendar: Calendar {
        var cal = Calendar.current
        cal.firstWeekday = settings.startWeekOnMonday ? 2 : 1
        return cal
    }

    private var weekdaySymbols: [String] {
        if settings.startWeekOnMonday {
            return ["T2", "T3", "T4", "T5", "T6", "T7", "CN"]
        } else {
            return ["CN", "T2", "T3", "T4", "T5", "T6", "T7"]
        }
    }

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let showSideAgenda = shouldShowSideAgenda(size: size)
            let showBottomAgenda = shouldShowBottomAgenda(size: size)
            let isCompact = size.width < 305 || size.height < 325
            let cornerRadius = CGFloat(settings.cornerRadius)
            let scale = min(max(settings.fontScale, 0.75), 1.6)

            ZStack(alignment: .bottomTrailing) {
                // Background layer: Native Apple Liquid Glass (macOS 26+) or translucent blur fallback
                let isNativeLiquidGlass: Bool = {
                    if #available(macOS 26.0, *) {
                        return settings.useBlur && settings.blurStyle.isLiquidGlass
                    }
                    return false
                }()

                VisualEffectBackground(
                    style: settings.blurStyle,
                    cornerRadius: cornerRadius,
                    isEnabled: settings.useBlur,
                    tintColor: settings.backgroundColor.nsColor,
                    tintOpacity: settings.backgroundOpacity
                )
                .id(settings.blurStyle.isLiquidGlass ? "liquid-glass" : "visual-effect")

                if !isNativeLiquidGlass {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(settings.backgroundColor.withAlpha(settings.backgroundOpacity))
                }

                if isNativeLiquidGlass && settings.showBorder {
                    // Subtle specular glass rim highlight (Apple Dock-style sheen)
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [
                                    settings.borderColor.withAlpha(0.72),
                                    settings.borderColor.withAlpha(0.18),
                                    settings.borderColor.withAlpha(0.45)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1.15
                        )
                } else if settings.showBorder {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(
                            settings.borderColor.withAlpha(max(0.18, min(0.55, settings.borderColor.alpha * 0.45))),
                            lineWidth: 1
                        )
                }

                // Content
                Group {
                    if showSideAgenda {
                        HStack(spacing: 12) {
                            calendarColumn(
                                size: CGSize(width: size.width * 0.58 - 18, height: size.height - 28),
                                isCompact: false,
                                scale: scale
                            )
                            .frame(width: max(220, size.width * 0.57))

                            Divider()
                                .background(settings.textColor.withAlpha(0.14))
                                .padding(.vertical, 6)

                            agendaPanel(scale: scale, isCompact: false)
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        }
                        .padding(14)
                    } else if showBottomAgenda {
                        VStack(spacing: 10) {
                            calendarColumn(
                                size: CGSize(width: size.width - 26, height: size.height * 0.60 - 16),
                                isCompact: false,
                                scale: scale
                            )
                            .frame(maxHeight: size.height * 0.62)

                            Divider()
                                .background(settings.textColor.withAlpha(0.14))

                            agendaPanel(scale: scale, isCompact: true)
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        }
                        .padding(13)
                    } else {
                        calendarColumn(
                            size: CGSize(width: size.width - (isCompact ? 18 : 26), height: size.height - (isCompact ? 18 : 26)),
                            isCompact: isCompact,
                            scale: scale
                        )
                        .padding(isCompact ? 11 : 14)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                // Subtle resize grip hint on hover
                if uiState.isHovering && !settings.isLocked {
                    ResizeGripView(color: settings.secondaryTextColor.withAlpha(0.55))
                        .frame(width: 14, height: 14)
                        .padding(6)
                        .allowsHitTesting(false)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .coordinateSpace(name: "widgetRoot")
            .onPreferenceChange(DayFramePreferenceKey.self) { frames in
                uiState.dayCellFramesTopLeft = frames
            }
            .onHover { hovering in
                withAnimation(.easeInOut(duration: 0.16)) {
                    uiState.isHovering = hovering
                }
            }
        }
        .sheet(isPresented: $uiState.showQuickAddSheet) {
            QuickAddEventView(
                syncManager: syncManager,
                form: uiState.quickAddForm,
                onDismiss: { uiState.showQuickAddSheet = false }
            )
        }
        .onAppear {
            syncManager.updateVisibleMonth(uiState.displayedMonth)
            scheduleMidnightRefresh()
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            let now = Calendar.current.startOfDay(for: Date())
            uiState.todayAnchor = now
            uiState.selectedDate = now
        }
        .contextMenu {
            Button("Hôm nay") { jumpToToday() }
            Button("Đồng bộ lịch ngay") {
                Task { await syncManager.syncAll(forceICSFetch: true) }
            }
            Button("Thêm sự kiện...") {
                uiState.openQuickAdd(startDate: uiState.selectedDate, endDate: uiState.selectedDate, defaultAllDay: false)
            }
            Divider()
            Button(settings.isLocked ? "Mở khoá widget" : "Khoá vị trí & kích thước") {
                settings.isLocked.toggle()
                settings.onWindowStyleChanged?()
            }
            Button("Cài đặt giao diện & lịch...") { openSettingsAction() }
            Divider()
            Button("Mở ứng dụng Lịch macOS") {
                syncManager.openAppleCalendarApp(on: uiState.selectedDate)
            }
            Divider()
            Button("Thoát GODA Calendar") {
                NSApp.terminate(nil)
            }
        }
    }

    private func shouldShowSideAgenda(size: CGSize) -> Bool {
        switch settings.agendaLayout {
        case .side: return size.width >= 380
        case .hidden, .bottom: return false
        case .auto: return size.width >= 500
        }
    }

    private func shouldShowBottomAgenda(size: CGSize) -> Bool {
        switch settings.agendaLayout {
        case .bottom: return size.height >= 360
        case .hidden, .side: return false
        case .auto: return size.width < 500 && size.height >= 450
        }
    }

    @ViewBuilder
    private func calendarColumn(size: CGSize, isCompact: Bool, scale: Double) -> some View {
        let monthLunar = VietnameseLunar.lunarDate(from: referenceDateForHeader)
        let weeks = buildMonthWeeks(for: uiState.displayedMonth)
        let rowCount = weeks.count
        let headerSize = max(12, min(22, (isCompact ? 13 : 16) * scale * adaptiveScale(size)))
        let lunarHeaderSize = max(9.5, min(14, (isCompact ? 10.5 : 12) * scale * adaptiveScale(size)))
        let weekdayFontSize = max(8.5, min(13, (isCompact ? 9.5 : 11) * scale * adaptiveScale(size)))

        VStack(spacing: isCompact ? 5 : 8) {
            // Header
            HStack(alignment: .center, spacing: 6) {
                HStack(spacing: 6) {
                    Text(monthTitle(for: uiState.displayedMonth))
                        .font(.system(size: headerSize, weight: .bold, design: .rounded))
                        .foregroundColor(settings.accentColor.color)
                        .lineLimit(1)

                    if settings.showLunarDates {
                        Rectangle()
                            .fill(settings.secondaryTextColor.withAlpha(0.35))
                            .frame(width: 1, height: headerSize * 0.88)

                        Text(monthLunar.compactMonthDay)
                            .font(.system(size: lunarHeaderSize, weight: .semibold, design: .rounded))
                            .foregroundColor(settings.lunarColor.color)
                            .lineLimit(1)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture { jumpToToday() }
                .help("Bấm để về hôm nay")

                Spacer(minLength: 4)

                // Hover / Quick navigation toolbar
                let isViewingToday = calendar.isDate(uiState.displayedMonth, equalTo: uiState.todayAnchor, toGranularity: .month) &&
                                     calendar.isDate(uiState.selectedDate, inSameDayAs: uiState.todayAnchor)
                HStack(spacing: isCompact ? 2 : 4) {
                    if !isCompact || !isViewingToday || uiState.isHovering {
                        Button(action: jumpToToday) {
                            Text(isCompact ? "Nay" : "Hôm nay")
                                .font(.system(size: max(9.5, (isCompact ? 9.5 : 10.5) * scale), weight: .semibold, design: .rounded))
                                .foregroundColor(isViewingToday ? settings.textColor.withAlpha(0.75) : settings.accentColor.contrastingTextColor)
                                .padding(.horizontal, isCompact ? 6 : 8)
                                .frame(height: 20)
                                .background(
                                    Capsule()
                                        .fill(isViewingToday ? settings.textColor.withAlpha(0.08) : settings.accentColor.color)
                                )
                        }
                        .buttonStyle(.plain)
                        .help("Về nhanh ngày hôm nay")
                    }
                    headerIconButton(systemName: "chevron.left", help: "Tháng trước") {
                        changeMonth(by: -1)
                    }
                    headerIconButton(systemName: "chevron.right", help: "Tháng sau") {
                        changeMonth(by: 1)
                    }
                    if !isCompact || uiState.isHovering {
                        headerIconButton(systemName: "arrow.triangle.2.circlepath", help: "Đồng bộ lịch") {
                            Task { await syncManager.syncAll(forceICSFetch: true) }
                        }
                        headerIconButton(systemName: "slider.horizontal.3", help: "Cài đặt") {
                            openSettingsAction()
                        }
                    }
                    if let newVer = updateManager.availableVersion {
                        Button {
                            updateManager.promptUpdateAlert()
                        } label: {
                            Image(systemName: "arrow.down.circle.fill")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundColor(settings.accentColor.color)
                        }
                        .buttonStyle(.plain)
                        .help("Có bản mới GODA Calendar v\(newVer) — bấm để cập nhật")
                    }
                }
                .opacity((uiState.isHovering || !isViewingToday) ? 1.0 : (isCompact ? 0.0 : 0.65))
                .animation(.easeInOut(duration: 0.16), value: uiState.isHovering)
                .animation(.easeInOut(duration: 0.16), value: isViewingToday)
            }

            // Optional Can Chi / holiday subtitle when enough room
            if settings.showCanChi && !isCompact {
                let selectedLunar = VietnameseLunar.lunarDate(from: uiState.selectedDate)
                let holiday = settings.showHolidays ? VietnameseLunar.holiday(for: uiState.selectedDate, lunar: selectedLunar) : nil
                HStack(spacing: 5) {
                    Text("Ngày \(selectedLunar.canChiDay) · Tháng \(selectedLunar.canChiMonth) · Năm \(selectedLunar.canChiYear)")
                        .font(.system(size: max(9, 10.5 * scale), weight: .medium))
                        .foregroundColor(settings.secondaryTextColor.color)
                        .lineLimit(1)
                    if let holiday = holiday {
                        Text("· \(holiday.name)")
                            .font(.system(size: max(9, 10.5 * scale), weight: .semibold))
                            .foregroundColor(holiday.isMajor ? settings.accentColor.color : settings.lunarColor.color)
                            .lineLimit(1)
                    }
                    Spacer()
                }
            }

            // Weekday row
            HStack(spacing: 0) {
                if settings.showWeekNumbers {
                    Text("T")
                        .font(.system(size: weekdayFontSize - 1, weight: .semibold, design: .rounded))
                        .foregroundColor(settings.secondaryTextColor.withAlpha(0.65))
                        .frame(width: isCompact ? 15 : 20)
                }
                ForEach(Array(weekdaySymbols.enumerated()), id: \.offset) { idx, symbol in
                    let isWeekendCol = settings.startWeekOnMonday ? (idx >= 5) : (idx == 0 || idx == 6)
                    Text(symbol)
                        .font(.system(size: weekdayFontSize, weight: .bold, design: .rounded))
                        .foregroundColor(
                            (isWeekendCol && settings.showWeekendHighlight)
                                ? settings.secondaryTextColor.color
                                : settings.textColor.color
                        )
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.top, 1)

            // Calendar Grid
            GeometryReader { gridGeo in
                let cellHeight = max(24, (gridGeo.size.height - CGFloat(rowCount - 1) * 2) / CGFloat(rowCount))
                let showPills = settings.showEventPillsWhenLarge && cellHeight >= 46 && gridGeo.size.width >= 310
                VStack(spacing: 2) {
                    ForEach(Array(weeks.enumerated()), id: \.offset) { _, week in
                        HStack(spacing: 2) {
                            if settings.showWeekNumbers, let firstDay = week.first {
                                Text("\(calendar.component(.weekOfYear, from: firstDay.date))")
                                    .font(.system(size: max(8, 9 * scale), weight: .medium, design: .monospaced))
                                    .foregroundColor(settings.secondaryTextColor.withAlpha(0.55))
                                    .frame(width: isCompact ? 15 : 20)
                            }
                            ForEach(week) { item in
                                let dayEvents = syncManager.events(on: item.date)
                                DayCellView(
                                    item: item,
                                    events: dayEvents,
                                    isSelected: calendar.isDate(item.date, inSameDayAs: uiState.selectedDate),
                                    isInDragRange: uiState.isDateInDragSelection(item.date),
                                    isCompact: isCompact,
                                    showEventPills: showPills,
                                    scale: scale,
                                    cellHeight: cellHeight,
                                    settings: settings
                                )
                                .background(
                                    GeometryReader { cellGeo in
                                        Color.clear.preference(
                                            key: DayFramePreferenceKey.self,
                                            value: [calendar.startOfDay(for: item.date): cellGeo.frame(in: .named("widgetRoot"))]
                                        )
                                    }
                                )
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    uiState.selectedDate = item.date
                                    if !item.isCurrentMonth {
                                        uiState.displayedMonth = item.date
                                        syncManager.updateVisibleMonth(item.date)
                                    }
                                    if !shouldShowSideAgenda(size: size) && !shouldShowBottomAgenda(size: size) {
                                        uiState.showDayPopover = true
                                    }
                                }
                                .popover(
                                    isPresented: Binding(
                                        get: { uiState.showDayPopover && calendar.isDate(item.date, inSameDayAs: uiState.selectedDate) && !isWideMode },
                                        set: { if !$0 { uiState.showDayPopover = false } }
                                    ),
                                    arrowEdge: .bottom
                                ) {
                                    DayDetailPopover(
                                        item: item,
                                        events: dayEvents,
                                        syncManager: syncManager,
                                        onAddEvent: {
                                            uiState.openQuickAdd(startDate: item.date, endDate: item.date, defaultAllDay: false)
                                        }
                                    )
                                }
                            }
                        }
                        .frame(height: cellHeight)
                    }
                }
            }
        }
    }

    private var isWideMode: Bool {
        shouldShowSideAgenda(size: CGSize(width: settings.windowWidth, height: settings.windowHeight)) ||
        shouldShowBottomAgenda(size: CGSize(width: settings.windowWidth, height: settings.windowHeight))
    }

    private var referenceDateForHeader: Date {
        if calendar.isDate(uiState.displayedMonth, equalTo: uiState.todayAnchor, toGranularity: .month) {
            return uiState.todayAnchor
        }
        return uiState.selectedDate
    }

    private func adaptiveScale(_ size: CGSize) -> Double {
        let minDim = min(size.width, size.height)
        return min(max(Double(minDim) / 260.0, 0.86), 1.45)
    }

    @ViewBuilder
    private func headerIconButton(systemName: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundColor(settings.textColor.withAlpha(0.8))
                .frame(width: 20, height: 20)
                .background(
                    Circle()
                        .fill(settings.textColor.withAlpha(0.08))
                )
        }
        .buttonStyle(.plain)
        .help(help)
    }

    @ViewBuilder
    private func agendaPanel(scale: Double, isCompact: Bool) -> some View {
        let selectedLunar = VietnameseLunar.lunarDate(from: uiState.selectedDate)
        let holiday = settings.showHolidays ? VietnameseLunar.holiday(for: uiState.selectedDate, lunar: selectedLunar) : nil
        let selectedEvents = syncManager.events(on: uiState.selectedDate)

        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(fullSolarDateTitle(for: uiState.selectedDate))
                        .font(.system(size: max(12, 13.5 * scale), weight: .bold, design: .rounded))
                        .foregroundColor(settings.textColor.color)
                    Text("Âm lịch: \(selectedLunar.fullText) · \(selectedLunar.canChiDay)")
                        .font(.system(size: max(9.5, 10.5 * scale), weight: .medium))
                        .foregroundColor(settings.lunarColor.color)
                    if let holiday = holiday {
                        Text(holiday.name)
                            .font(.system(size: max(9.5, 10.5 * scale), weight: .semibold))
                            .foregroundColor(settings.accentColor.color)
                    }
                }
                Spacer()
                Button {
                    uiState.openQuickAdd(startDate: uiState.selectedDate, endDate: uiState.selectedDate, defaultAllDay: false)
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(settings.accentColor.color)
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(settings.accentColor.withAlpha(0.14)))
                }
                .buttonStyle(.plain)
                .help("Thêm sự kiện nhanh")
            }

            if selectedEvents.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Không có sự kiện")
                        .font(.system(size: max(10.5, 11.5 * scale), weight: .medium))
                        .foregroundColor(settings.secondaryTextColor.color)
                    if !syncManager.hasFullAccess && settings.icsSubscriptions.isEmpty {
                        Button("Kết nối Lịch (Google / iCloud)") {
                            openSettingsAction()
                        }
                        .font(.system(size: 10.5, weight: .semibold))
                        .buttonStyle(.link)
                    }
                }
                .padding(.top, 4)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(selectedEvents) { ev in
                            EventRowView(
                                event: ev,
                                textColor: settings.textColor.color,
                                secondaryColor: settings.secondaryTextColor.color,
                                scale: scale,
                                onDelete: ev.isCreatedByWidget ? {
                                    confirmAndDelete(ev)
                                } : nil
                            )
                            .onTapGesture(count: 2) {
                                if let url = ev.extractedMeetingURL {
                                    NSWorkspace.shared.open(url)
                                } else {
                                    syncManager.openAppleCalendarApp(on: ev.startDate, forceReload: true)
                                }
                            }
                            .contextMenu {
                                Button("Mở sự kiện / Lịch") {
                                    if let url = ev.extractedMeetingURL {
                                        NSWorkspace.shared.open(url)
                                    } else {
                                        syncManager.openAppleCalendarApp(on: ev.startDate, forceReload: true)
                                    }
                                }
                                Divider()
                                if ev.isCreatedByWidget {
                                    Button("Xoá sự kiện này", role: .destructive) {
                                        confirmAndDelete(ev)
                                    }
                                } else {
                                    Text("Chỉ xoá được sự kiện tạo từ widget.\nXoá lịch Google / GODA OPS trên nền tảng gốc.")
                                }
                            }
                        }
                    }
                }
            }

            Spacer(minLength: 0)

            HStack(spacing: 6) {
                if syncManager.isSyncing {
                    ProgressView()
                        .controlSize(.mini)
                }
                Text(syncManager.syncStatusText)
                    .font(.system(size: 9.5))
                    .foregroundColor(settings.secondaryTextColor.withAlpha(0.8))
                    .lineLimit(1)
                Spacer()
                Button("Mở Lịch") {
                    syncManager.openAppleCalendarApp(on: uiState.selectedDate, forceReload: true)
                }
                .font(.system(size: 9.5, weight: .semibold))
                .buttonStyle(.plain)
                .foregroundColor(settings.accentColor.color)
            }
        }
    }

    private func monthTitle(for date: Date) -> String {
        let comps = calendar.dateComponents([.month, .year], from: date)
        let currentYear = calendar.component(.year, from: uiState.todayAnchor)
        let month = comps.month ?? 1
        let year = comps.year ?? currentYear
        if year == currentYear {
            return "THÁNG \(month)"
        }
        return "THÁNG \(month)/\(year)"
    }

    private func fullSolarDateTitle(for date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "vi_VN")
        f.dateFormat = "EEEE, d 'tháng' M"
        return f.string(from: date).capitalized
    }

    private func changeMonth(by delta: Int) {
        if let next = calendar.date(byAdding: .month, value: delta, to: uiState.displayedMonth) {
            uiState.displayedMonth = next
            syncManager.updateVisibleMonth(next)
        }
    }

    private func jumpToToday() {
        let now = Calendar.current.startOfDay(for: Date())
        uiState.todayAnchor = now
        uiState.displayedMonth = now
        uiState.selectedDate = now
        syncManager.updateVisibleMonth(now)
    }

    private func buildMonthWeeks(for monthDate: Date) -> [[CalendarDayItem]] {
        let comps = calendar.dateComponents([.year, .month], from: monthDate)
        guard let firstOfMonth = calendar.date(from: comps),
              let monthRange = calendar.range(of: .day, in: .month, for: firstOfMonth) else {
            return []
        }

        let firstWeekday = calendar.component(.weekday, from: firstOfMonth)
        let leadingDays = (firstWeekday - calendar.firstWeekday + 7) % 7
        let totalCells = leadingDays + monthRange.count
        let rowCount = totalCells > 35 ? 6 : 5
        let cellCount = rowCount * 7

        guard let gridStart = calendar.date(byAdding: .day, value: -leadingDays, to: firstOfMonth) else {
            return []
        }

        var items: [CalendarDayItem] = []
        items.reserveCapacity(cellCount)

        for offset in 0..<cellCount {
            guard let dayDate = calendar.date(byAdding: .day, value: offset, to: gridStart) else { continue }
            let dayNum = calendar.component(.day, from: dayDate)
            let isCurrent = calendar.isDate(dayDate, equalTo: firstOfMonth, toGranularity: .month)
            let isToday = calendar.isDate(dayDate, inSameDayAs: uiState.todayAnchor)
            let wd = calendar.component(.weekday, from: dayDate)
            let lunar = VietnameseLunar.lunarDate(from: dayDate, calendar: calendar)
            let holiday = settings.showHolidays ? VietnameseLunar.holiday(for: dayDate, lunar: lunar, calendar: calendar) : nil
            items.append(
                CalendarDayItem(
                    date: dayDate,
                    dayNumber: dayNum,
                    isCurrentMonth: isCurrent,
                    isToday: isToday,
                    weekday: wd,
                    lunar: lunar,
                    holiday: holiday
                )
            )
        }

        return stride(from: 0, to: items.count, by: 7).map {
            Array(items[$0..<min($0 + 7, items.count)])
        }
    }

    private func confirmAndDelete(_ event: UnifiedCalendarEvent) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Xoá sự kiện này?"
        alert.informativeText = "“\(event.title)” (\(event.timeLabel)) sẽ bị xoá khỏi Lịch macOS và đồng bộ xoá lên Google / iCloud."
        alert.addButton(withTitle: "Xoá")
        alert.addButton(withTitle: "Huỷ")
        if alert.runModal() == .alertFirstButtonReturn {
            if let err = syncManager.deleteWidgetEvent(event) {
                let errAlert = NSAlert()
                errAlert.alertStyle = .informational
                errAlert.messageText = "Không thể xoá sự kiện"
                errAlert.informativeText = err
                errAlert.addButton(withTitle: "Đóng")
                errAlert.runModal()
            }
        }
    }

    private func scheduleMidnightRefresh() {
        let cal = Calendar.current
        let now = Date()
        guard let nextMidnight = cal.nextDate(after: now, matching: DateComponents(hour: 0, minute: 0, second: 5), matchingPolicy: .nextTime) else {
            return
        }
        let delay = nextMidnight.timeIntervalSince(now)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            let today = Calendar.current.startOfDay(for: Date())
            uiState.todayAnchor = today
            scheduleMidnightRefresh()
        }
    }
}

struct DayCellView: View {
    let item: CalendarDayItem
    let events: [UnifiedCalendarEvent]
    let isSelected: Bool
    var isInDragRange: Bool = false
    let isCompact: Bool
    let showEventPills: Bool
    let scale: Double
    let cellHeight: CGFloat
    @ObservedObject var settings: SettingsStore

    var body: some View {
        let isWeekend = (item.weekday == 1 || item.weekday == 7)
        let isSpecialLunar = settings.highlightSpecialLunarDays && item.lunar.isSpecialLunarDay
        let dayFontSize = max(10, min(18, (isCompact ? 11.5 : 13) * scale * (cellHeight > 44 ? 1.08 : 1.0)))
        let lunarFontSize = max(7.5, min(11, (isCompact ? 8 : 9) * scale))

        let todayFG = settings.accentColor.contrastingTextColor
        let numberColor: Color = {
            if item.isToday { return todayFG }
            if !item.isCurrentMonth { return settings.secondaryTextColor.withAlpha(0.32) }
            if let holiday = item.holiday, holiday.isMajor { return settings.accentColor.color }
            if isWeekend && settings.showWeekendHighlight { return settings.secondaryTextColor.color }
            return settings.textColor.color
        }()

        let lunarTextColor: Color = {
            if item.isToday { return todayFG.opacity(0.86) }
            if !item.isCurrentMonth { return settings.secondaryTextColor.withAlpha(0.24) }
            if isSpecialLunar || item.holiday != nil { return settings.lunarColor.color }
            return settings.secondaryTextColor.withAlpha(0.75)
        }()

        VStack(spacing: showEventPills ? 2 : 0.5) {
            HStack(spacing: 2) {
                Text("\(item.dayNumber)")
                    .font(.system(size: dayFontSize, weight: (item.isToday || item.lunar.day == 1) ? .bold : .semibold, design: .rounded))
                    .foregroundColor(numberColor)
                    .monospacedDigit()

                if showEventPills && settings.showLunarDates {
                    Spacer(minLength: 0)
                    Text(item.lunar.shortText)
                        .font(.system(size: lunarFontSize, weight: isSpecialLunar ? .bold : .regular, design: .rounded))
                        .foregroundColor(lunarTextColor)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, showEventPills ? 4 : 0)

            if !showEventPills && settings.showLunarDates {
                Text(item.lunar.shortText)
                    .font(.system(size: lunarFontSize, weight: isSpecialLunar ? .bold : .regular, design: .rounded))
                    .foregroundColor(lunarTextColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }

            if showEventPills && !events.isEmpty {
                let maxPills = cellHeight >= 76 ? 3 : (cellHeight >= 58 ? 2 : 1)
                VStack(alignment: .leading, spacing: 1.5) {
                    ForEach(events.prefix(maxPills)) { ev in
                        Text(ev.title)
                            .font(.system(size: max(8, 8.5 * scale), weight: .medium))
                            .foregroundColor(item.isToday ? todayFG : settings.textColor.color)
                            .lineLimit(1)
                            .padding(.horizontal, 3)
                            .padding(.vertical, 0.5)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(item.isToday ? todayFG.opacity(0.18) : ev.color.withAlpha(0.26))
                            )
                    }
                    if events.count > maxPills {
                        Text("+\(events.count - maxPills)")
                            .font(.system(size: 7.5, weight: .semibold))
                            .foregroundColor(item.isToday ? todayFG.opacity(0.82) : settings.secondaryTextColor.color)
                    }
                }
                .padding(.horizontal, 2)
            } else if showEventPills && events.isEmpty, let holiday = item.holiday, item.isCurrentMonth {
                Text(holiday.name)
                    .font(.system(size: max(7.5, 8 * scale), weight: .medium))
                    .foregroundColor(item.isToday ? todayFG : settings.accentColor.color)
                    .lineLimit(1)
                    .padding(.horizontal, 3)
                    .padding(.vertical, 0.5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 3)
                            .fill(item.isToday ? todayFG.opacity(0.16) : settings.accentColor.withAlpha(0.14))
                    )
                    .padding(.horizontal, 2)
            } else if settings.showEventIndicators && !events.isEmpty {
                HStack(spacing: 2) {
                    ForEach(events.prefix(3)) { ev in
                        Circle()
                            .fill(item.isToday ? todayFG : ev.color.color)
                            .frame(width: 3.5, height: 3.5)
                    }
                }
                .frame(height: 4)
            } else {
                Spacer(minLength: 0)
                    .frame(height: 4)
            }
        }
        .padding(.vertical, isCompact ? 1 : 2)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: showEventPills ? .top : .center)
        .frame(height: cellHeight)
        .clipped()
        .background(
            ZStack {
                if item.isToday {
                    RoundedRectangle(cornerRadius: isCompact ? 8 : 10, style: .continuous)
                        .fill(settings.accentColor.color)
                        .overlay(
                            RoundedRectangle(cornerRadius: isCompact ? 8 : 10, style: .continuous)
                                .strokeBorder(isInDragRange ? settings.textColor.color : Color.clear, lineWidth: 1.5)
                        )
                } else if isInDragRange {
                    RoundedRectangle(cornerRadius: isCompact ? 8 : 10, style: .continuous)
                        .fill(settings.accentColor.withAlpha(0.28))
                        .overlay(
                            RoundedRectangle(cornerRadius: isCompact ? 8 : 10, style: .continuous)
                                .strokeBorder(settings.accentColor.withAlpha(0.75), lineWidth: 1.2)
                        )
                } else if isSelected {
                    RoundedRectangle(cornerRadius: isCompact ? 8 : 10, style: .continuous)
                        .fill(settings.accentColor.withAlpha(0.12))
                        .overlay(
                            RoundedRectangle(cornerRadius: isCompact ? 8 : 10, style: .continuous)
                                .strokeBorder(settings.accentColor.withAlpha(0.42), lineWidth: 1)
                        )
                } else if item.holiday?.isMajor == true && item.isCurrentMonth {
                    RoundedRectangle(cornerRadius: isCompact ? 8 : 10, style: .continuous)
                        .fill(settings.accentColor.withAlpha(0.06))
                }
            }
        )
        .help(tooltipText)
    }

    private var tooltipText: String {
        var parts = ["Âm lịch: \(item.lunar.fullText)", "Can Chi: \(item.lunar.canChiDay)"]
        if let holiday = item.holiday {
            parts.append("Ngày lễ: \(holiday.name)")
        }
        if !events.isEmpty {
            parts.append("\(events.count) sự kiện")
        }
        return parts.joined(separator: " · ")
    }
}

struct EventRowView: View {
    let event: UnifiedCalendarEvent
    let textColor: Color
    let secondaryColor: Color
    let scale: Double
    var onDelete: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .top, spacing: 7) {
            RoundedRectangle(cornerRadius: 2)
                .fill(event.color.color)
                .frame(width: 3.5)
                .padding(.vertical, 2)

            VStack(alignment: .leading, spacing: 1.5) {
                Text(event.title)
                    .font(.system(size: max(10.5, 11.5 * scale), weight: .semibold))
                    .foregroundColor(textColor)
                    .lineLimit(2)

                HStack(spacing: 5) {
                    Text(event.timeLabel)
                        .font(.system(size: max(9, 10 * scale), weight: .medium, design: .rounded))
                        .foregroundColor(secondaryColor)
                    Text("· \(event.calendarDisplayLabel)")
                        .font(.system(size: max(9, 9.5 * scale)))
                        .foregroundColor(secondaryColor.opacity(0.8))
                        .lineLimit(1)
                }

                if let location = event.location, !location.isEmpty {
                    Label(location, systemImage: "mappin.and.ellipse")
                        .font(.system(size: max(9, 9.5 * scale)))
                        .foregroundColor(secondaryColor.opacity(0.85))
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                if let meetingURL = event.extractedMeetingURL {
                    Button {
                        NSWorkspace.shared.open(meetingURL)
                    } label: {
                        Image(systemName: "arrow.up.right.square")
                            .font(.system(size: 11))
                            .foregroundColor(event.color.color)
                    }
                    .buttonStyle(.plain)
                    .help("Mở liên kết")
                }
                if let onDelete = onDelete {
                    Button(action: onDelete) {
                        Image(systemName: "trash")
                            .font(.system(size: 10.5))
                            .foregroundColor(.red.opacity(0.85))
                    }
                    .buttonStyle(.plain)
                    .help("Xoá nhanh sự kiện đã thêm từ widget")
                }
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(event.color.withAlpha(0.14))
        )
    }
}

struct DayDetailPopover: View {
    let item: CalendarDayItem
    let events: [UnifiedCalendarEvent]
    @ObservedObject var syncManager: CalendarSyncManager
    let onAddEvent: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(formattedSolar)
                        .font(.headline)
                    Text("Âm lịch: \(item.lunar.fullText)")
                        .font(.subheadline)
                        .foregroundColor(.orange)
                    Text("Ngày \(item.lunar.canChiDay) · Tháng \(item.lunar.canChiMonth) · Năm \(item.lunar.canChiYear)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    if let holiday = item.holiday {
                        Text("🎉 \(holiday.name)")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.red)
                    }
                }
                Spacer()
                Button(action: onAddEvent) {
                    Image(systemName: "plus.circle.fill")
                        .font(.title3)
                }
                .buttonStyle(.plain)
                .help("Thêm sự kiện vào ngày này")
            }

            Divider()

            if events.isEmpty {
                Text("Không có sự kiện trong ngày này.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(events) { ev in
                            EventRowView(
                                event: ev,
                                textColor: .primary,
                                secondaryColor: .secondary,
                                scale: 1.0,
                                onDelete: ev.isCreatedByWidget ? {
                                    NSApp.activate(ignoringOtherApps: true)
                                    let alert = NSAlert()
                                    alert.alertStyle = .warning
                                    alert.messageText = "Xoá sự kiện này?"
                                    alert.informativeText = "“\(ev.title)” sẽ bị xoá khỏi Lịch macOS và đồng bộ xoá lên Google / iCloud."
                                    alert.addButton(withTitle: "Xoá")
                                    alert.addButton(withTitle: "Huỷ")
                                    if alert.runModal() == .alertFirstButtonReturn {
                                        _ = syncManager.deleteWidgetEvent(ev)
                                    }
                                } : nil
                            )
                        }
                    }
                }
                .frame(maxHeight: 200)
            }

            HStack {
                Button("Mở ứng dụng Lịch") {
                    syncManager.openAppleCalendarApp(on: item.date)
                }
                .font(.caption)
                Spacer()
                Button("Đồng bộ") {
                    Task { await syncManager.syncAll(forceICSFetch: true) }
                }
                .font(.caption)
            }
        }
        .padding(14)
        .frame(width: 280)
    }

    private var formattedSolar: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "vi_VN")
        f.dateFormat = "EEEE, d/M/yyyy"
        return f.string(from: item.date).capitalized
    }
}

final class QuickAddState: ObservableObject {
    @Published var title: String = ""
    @Published var startDate: Date = Calendar.current.startOfDay(for: Date())
    @Published var endDate: Date = Calendar.current.startOfDay(for: Date())
    @Published var isAllDay: Bool = false
    @Published var startTime: Date = Date()
    @Published var durationMinutes: Int = 60
    @Published var selectedCalendarID: String = ""
    @Published var notes: String = ""
    @Published var errorMessage: String?
}

struct QuickAddEventView: View {
    @ObservedObject var syncManager: CalendarSyncManager
    @ObservedObject var form: QuickAddState
    let onDismiss: () -> Void

    var writableCalendars: [LocalCalendarInfo] {
        syncManager.availableCalendars.filter(\.allowsModifications)
    }

    private var daySpanCount: Int {
        let cal = Calendar.current
        let lo = cal.startOfDay(for: min(form.startDate, form.endDate))
        let hi = cal.startOfDay(for: max(form.startDate, form.endDate))
        return (cal.dateComponents([.day], from: lo, to: hi).day ?? 0) + 1
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(daySpanCount > 1 ? "Thêm sự kiện dài ngày (\(daySpanCount) ngày)" : "Thêm sự kiện nhanh")
                    .font(.headline)
                Spacer()
                if daySpanCount > 1 {
                    Text("\(daySpanCount) ngày")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.accentColor.opacity(0.16)))
                        .foregroundColor(.accentColor)
                }
            }

            if !syncManager.hasFullAccess {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Cần cấp quyền truy cập Lịch macOS để tạo sự kiện (sẽ tự đồng bộ sang Google/iCloud nếu đã kết nối).")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Button("Cấp quyền Lịch") {
                        syncManager.requestCalendarAccess()
                    }
                }
            } else {
                TextField("Tên sự kiện", text: $form.title)
                    .textFieldStyle(.roundedBorder)

                HStack(spacing: 12) {
                    DatePicker("Từ ngày", selection: $form.startDate, displayedComponents: .date)
                        .onChange(of: form.startDate) { _, newStart in
                            if form.endDate < newStart {
                                form.endDate = newStart
                            }
                        }
                    DatePicker("Đến ngày", selection: $form.endDate, in: form.startDate..., displayedComponents: .date)
                }

                Toggle("Cả ngày", isOn: $form.isAllDay)

                if !form.isAllDay {
                    HStack {
                        DatePicker("Giờ bắt đầu", selection: $form.startTime, displayedComponents: .hourAndMinute)
                        if daySpanCount == 1 {
                            Picker("Thời lượng", selection: $form.durationMinutes) {
                                Text("30p").tag(30)
                                Text("1 giờ").tag(60)
                                Text("2 giờ").tag(120)
                            }
                            .frame(width: 110)
                        }
                    }
                }

                if !writableCalendars.isEmpty {
                    Picker("Lưu vào lịch", selection: $form.selectedCalendarID) {
                        ForEach(writableCalendars) { cal in
                            Text("\(cal.title) (\(cal.sourceTitle))").tag(cal.id)
                        }
                    }
                }

                TextField("Ghi chú (tuỳ chọn)", text: $form.notes)
                    .textFieldStyle(.roundedBorder)
            }

            if let errorMessage = form.errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundColor(.red)
            }

            HStack {
                Spacer()
                Button("Huỷ") { onDismiss() }
                Button("Lưu sự kiện") {
                    let cal = Calendar.current
                    let comps = cal.dateComponents([.hour, .minute], from: form.startTime)
                    let err = syncManager.createQuickEvent(
                        title: form.title,
                        startDate: form.startDate,
                        endDate: form.endDate,
                        startHour: comps.hour ?? 9,
                        startMinute: comps.minute ?? 0,
                        durationMinutes: form.durationMinutes,
                        isAllDay: form.isAllDay,
                        calendarID: form.selectedCalendarID.isEmpty ? nil : form.selectedCalendarID,
                        notes: form.notes
                    )
                    if let err = err {
                        form.errorMessage = err
                    } else {
                        onDismiss()
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!syncManager.hasFullAccess || form.title.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(16)
        .frame(width: 390)
        .onAppear {
            if form.selectedCalendarID.isEmpty || !writableCalendars.contains(where: { $0.id == form.selectedCalendarID }) {
                form.selectedCalendarID = writableCalendars.first?.id ?? ""
            }
        }
    }
}

struct ResizeGripView: View {
    let color: Color

    var body: some View {
        Canvas { context, size in
            var path = Path()
            let steps: [CGFloat] = [4, 8, 12]
            for s in steps {
                path.move(to: CGPoint(x: size.width - s, y: size.height))
                path.addLine(to: CGPoint(x: size.width, y: size.height - s))
            }
            context.stroke(path, with: .color(color), lineWidth: 1.2)
        }
    }
}

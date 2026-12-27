import Foundation
import EventKit
import AppKit
import Combine

struct LocalCalendarInfo: Identifiable, Equatable {
    let id: String
    let title: String
    let sourceTitle: String
    let color: CodableColor
    let allowsModifications: Bool
}

@MainActor
final class CalendarSyncManager: ObservableObject {
    static let shared = CalendarSyncManager()

    private let eventStore = EKEventStore()
    private let settings = SettingsStore.shared
    private var syncTimer: Timer?
    private var storeObserver: NSObjectProtocol?
    private var activeRangeAnchor: Date = Date()
    private var icsEventsCache: [UUID: [UnifiedCalendarEvent]] = [:]

    @Published var authorizationStatus: EKAuthorizationStatus = EKEventStore.authorizationStatus(for: .event)
    @Published var availableCalendars: [LocalCalendarInfo] = []
    @Published var events: [UnifiedCalendarEvent] = []
    @Published var isSyncing: Bool = false
    @Published var lastSyncedAt: Date?
    @Published var syncStatusText: String = "Chưa đồng bộ"

    var hasFullAccess: Bool {
        if #available(macOS 14.0, *) {
            return authorizationStatus == .fullAccess
        } else {
            return authorizationStatus == .authorized
        }
    }

    private init() {
        refreshAuthorizationState()
        observeEventStoreChanges()
        settings.onSyncSettingsChanged = { [weak self] in
            Task { @MainActor in
                self?.restartTimer()
                await self?.syncAll(forceICSFetch: false)
            }
        }
        restartTimer()
    }

    deinit {
        if let storeObserver = storeObserver {
            NotificationCenter.default.removeObserver(storeObserver)
        }
        syncTimer?.invalidate()
    }

    func updateVisibleMonth(_ monthDate: Date) {
        activeRangeAnchor = monthDate
        Task {
            await syncAll(forceICSFetch: false)
        }
    }

    func refreshAuthorizationState() {
        authorizationStatus = EKEventStore.authorizationStatus(for: .event)
        if hasFullAccess {
            loadLocalCalendars()
        } else {
            availableCalendars = []
        }
    }

    func requestCalendarAccess() {
        Task {
            do {
                let granted: Bool
                if #available(macOS 14.0, *) {
                    granted = try await eventStore.requestFullAccessToEvents()
                } else {
                    granted = try await eventStore.requestAccess(to: .event)
                }
                refreshAuthorizationState()
                if granted {
                    await syncAll(forceICSFetch: true)
                } else {
                    syncStatusText = "Chưa được cấp quyền Lịch"
                }
            } catch {
                syncStatusText = "Không thể xin quyền Lịch"
            }
        }
    }

    func openSystemCalendarSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
            NSWorkspace.shared.open(url)
        }
    }

    func openInternetAccountsSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Internet-Accounts-Settings.extension") {
            NSWorkspace.shared.open(url)
        } else if let fallback = URL(string: "x-apple.systempreferences:com.apple.preferences.internetaccounts") {
            NSWorkspace.shared.open(fallback)
        }
    }

    func openAppleCalendarApp(on date: Date? = nil, forceReload: Bool = false) {
        if let date = date {
            let comps = Calendar.current.dateComponents([.year, .month, .day], from: date)
            let y = comps.year ?? 2026
            let m = comps.month ?? 1
            let d = comps.day ?? 1
            let reloadLine = forceReload ? "reload calendars" : ""
            let script = NSAppleScript(source: """
                tell application "Calendar"
                    activate
                    \(reloadLine)
                    set targetDate to current date
                    set day of targetDate to 1
                    set year of targetDate to \(y)
                    set month of targetDate to \(m)
                    set day of targetDate to \(d)
                    set time of targetDate to 0
                    view calendar at targetDate
                end tell
                """)
            var error: NSDictionary?
            script?.executeAndReturnError(&error)
            if error == nil { return }
        }
        if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") {
            NSWorkspace.shared.openApplication(at: appURL, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    func forceRefreshRemoteSources() {
        guard hasFullAccess else { return }
        eventStore.refreshSourcesIfNecessary()
    }

    func restartTimer() {
        syncTimer?.invalidate()
        syncTimer = nil
        guard settings.syncEnabled else { return }
        let minutes = max(5, settings.autoSyncMinutes)
        syncTimer = Timer.scheduledTimer(withTimeInterval: TimeInterval(minutes * 60), repeats: true) { [weak self] _ in
            Task { @MainActor in
                await self?.syncAll(forceICSFetch: true)
            }
        }
    }

    func syncAll(forceICSFetch: Bool) async {
        guard settings.syncEnabled else {
            events = []
            syncStatusText = "Đồng bộ đang tắt"
            return
        }
        isSyncing = true
        defer { isSyncing = false }

        let cal = Calendar.current
        let anchorStart = cal.date(from: cal.dateComponents([.year, .month], from: activeRangeAnchor)) ?? activeRangeAnchor
        let rangeStart = cal.date(byAdding: .month, value: -1, to: anchorStart) ?? anchorStart
        let rangeEnd = cal.date(byAdding: .month, value: 3, to: anchorStart) ?? anchorStart

        var combined: [UnifiedCalendarEvent] = []

        // 1. Native EventKit (Google, iCloud, Outlook added in macOS Calendar / Internet Accounts)
        if hasFullAccess {
            if forceICSFetch {
                // Ask macOS calaccessd to sync changes with Google / iCloud / Exchange immediately
                eventStore.refreshSourcesIfNecessary()
            }
            loadLocalCalendars()
            let enabledCalendars = eventStore.calendars(for: .event).filter {
                settings.isCalendarEnabled(id: $0.calendarIdentifier)
            }
            if !enabledCalendars.isEmpty {
                let predicate = eventStore.predicateForEvents(withStart: rangeStart, end: rangeEnd, calendars: enabledCalendars)
                let ekEvents = eventStore.events(matching: predicate)
                for ev in ekEvents {
                    let calColor = ev.calendar.cgColor.flatMap { NSColor(cgColor: $0) } ?? NSColor.systemBlue
                    let eventIdentifier = ev.eventIdentifier ?? ""
                    let canDelete = !eventIdentifier.isEmpty &&
                                    ev.calendar.allowsContentModifications &&
                                    settings.createdEventIDs.contains(eventIdentifier)
                    combined.append(
                        UnifiedCalendarEvent(
                            id: "ek-\(eventIdentifier.isEmpty ? UUID().uuidString : eventIdentifier)-\(Int(ev.startDate.timeIntervalSince1970))",
                            title: ev.title ?? "(Không tiêu đề)",
                            startDate: ev.startDate,
                            endDate: ev.endDate,
                            isAllDay: ev.isAllDay,
                            calendarTitle: ev.calendar.title,
                            calendarSource: ev.calendar.source.title,
                            color: CodableColor(nsColor: calColor),
                            location: ev.location,
                            notes: ev.notes,
                            url: ev.url,
                            source: .eventKit(calendarID: ev.calendar.calendarIdentifier, eventID: eventIdentifier),
                            isCreatedByWidget: canDelete
                        )
                    )
                }
            }
        }

        // 2. Direct ICS / Google Calendar secret URL subscriptions
        let subs = settings.icsSubscriptions
        for idx in subs.indices {
            let sub = subs[idx]
            guard sub.isEnabled else {
                icsEventsCache.removeValue(forKey: sub.id)
                continue
            }
            if forceICSFetch || icsEventsCache[sub.id] == nil {
                await fetchICS(subscriptionID: sub.id, rangeStart: rangeStart, rangeEnd: rangeEnd)
            }
            if let cached = icsEventsCache[sub.id] {
                combined.append(contentsOf: cached)
            }
        }

        combined.sort { lhs, rhs in
            if lhs.isAllDay != rhs.isAllDay { return lhs.isAllDay }
            return lhs.startDate < rhs.startDate
        }
        events = combined
        lastSyncedAt = Date()
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        syncStatusText = "Đồng bộ lúc \(formatter.string(from: Date())) · \(combined.count) sự kiện"
        LockScreenManager.shared.writeScreenSaverSnapshot(events: combined, date: Date())
    }

    func addICSSubscription(name: String, urlString: String, color: CodableColor) async -> String? {
        guard let normalized = ICSParser.normalizeURL(urlString) else {
            return "Link không hợp lệ. Hãy dùng link bắt đầu bằng https:// hoặc webcal:// (định dạng .ics)."
        }
        let sub = ICSSubscription(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Lịch ngoài" : name.trimmingCharacters(in: .whitespacesAndNewlines),
            urlString: normalized.absoluteString,
            color: color,
            isEnabled: true
        )
        settings.icsSubscriptions.append(sub)
        settings.save()
        await syncAll(forceICSFetch: true)
        return nil
    }

    func removeICSSubscription(id: UUID) {
        settings.icsSubscriptions.removeAll { $0.id == id }
        icsEventsCache.removeValue(forKey: id)
        settings.save()
        Task {
            await syncAll(forceICSFetch: false)
        }
    }

    func createQuickEvent(
        title: String,
        startDate: Date,
        endDate: Date,
        startHour: Int,
        startMinute: Int,
        durationMinutes: Int,
        isAllDay: Bool,
        calendarID: String?,
        notes: String?
    ) -> String? {
        guard hasFullAccess else {
            return "Chưa có quyền ghi vào Lịch macOS."
        }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "Vui lòng nhập tên sự kiện." }

        let targetCalendar: EKCalendar?
        if let calendarID = calendarID, let found = eventStore.calendar(withIdentifier: calendarID), found.allowsContentModifications {
            targetCalendar = found
        } else {
            targetCalendar = eventStore.defaultCalendarForNewEvents
        }
        guard let calendarToUse = targetCalendar else {
            return "Không tìm thấy lịch có thể ghi."
        }

        let event = EKEvent(eventStore: eventStore)
        event.title = trimmed
        event.calendar = calendarToUse
        event.notes = notes?.isEmpty == true ? nil : notes
        event.timeZone = Calendar.current.timeZone

        let cal = Calendar.current
        let normalizedStart = cal.startOfDay(for: min(startDate, endDate))
        let normalizedEnd = cal.startOfDay(for: max(startDate, endDate))

        if isAllDay {
            event.isAllDay = true
            event.startDate = normalizedStart
            // EventKit / iCal end date for all-day events is exclusive midnight after the last day.
            event.endDate = cal.date(byAdding: .day, value: 1, to: normalizedEnd) ?? normalizedEnd
        } else if normalizedStart == normalizedEnd {
            var comps = cal.dateComponents([.year, .month, .day], from: normalizedStart)
            comps.hour = startHour
            comps.minute = startMinute
            let start = cal.date(from: comps) ?? startDate
            event.isAllDay = false
            event.startDate = start
            event.endDate = cal.date(byAdding: .minute, value: max(15, durationMinutes), to: start) ?? start
        } else {
            var sComps = cal.dateComponents([.year, .month, .day], from: normalizedStart)
            sComps.hour = startHour
            sComps.minute = startMinute
            let start = cal.date(from: sComps) ?? startDate
            var eComps = cal.dateComponents([.year, .month, .day], from: normalizedEnd)
            eComps.hour = startHour
            eComps.minute = startMinute
            let baseEnd = cal.date(from: eComps) ?? endDate
            let end = max(baseEnd, cal.date(byAdding: .minute, value: max(15, durationMinutes), to: start) ?? baseEnd)
            event.isAllDay = false
            event.startDate = start
            event.endDate = end
        }

        do {
            try eventStore.save(event, span: .thisEvent, commit: true)
            if let savedID = event.eventIdentifier, !savedID.isEmpty {
                settings.createdEventIDs.insert(savedID)
                settings.save()
            }
            eventStore.refreshSourcesIfNecessary()
            // Re-read EventKit immediately using cached ICS so the UI updates instantaneously.
            Task {
                await syncAll(forceICSFetch: false)
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                eventStore.refreshSourcesIfNecessary()
            }
            return nil
        } catch {
            return "Lỗi lưu sự kiện: \(error.localizedDescription)"
        }
    }

    func deleteWidgetEvent(_ event: UnifiedCalendarEvent) -> String? {
        guard hasFullAccess else {
            return "Chưa có quyền truy cập Lịch macOS."
        }
        guard event.isCreatedByWidget,
              case .eventKit(_, let eventID) = event.source,
              !eventID.isEmpty,
              settings.createdEventIDs.contains(eventID) else {
            return "Chỉ có thể xoá sự kiện được tạo từ widget. Vui lòng xoá sự kiện từ Google / GODA OPS trên nền tảng gốc."
        }
        guard let ekEvent = eventStore.event(withIdentifier: eventID) else {
            settings.createdEventIDs.remove(eventID)
            settings.save()
            events.removeAll { item in
                if case .eventKit(_, let id) = item.source { return id == eventID }
                return false
            }
            Task { await syncAll(forceICSFetch: false) }
            return "Sự kiện không còn tồn tại trong Lịch macOS."
        }
        guard ekEvent.calendar.allowsContentModifications else {
            return "Lịch này chỉ cho phép xem, không thể xoá."
        }
        do {
            // Remove from EventKit and immediately drop from UI (optimistic update, 0ms latency)
            try eventStore.remove(ekEvent, span: .thisEvent, commit: true)
            settings.createdEventIDs.remove(eventID)
            settings.save()
            events.removeAll { item in
                if case .eventKit(_, let id) = item.source { return id == eventID }
                return false
            }

            // Force macOS calaccessd to push the deletion to Google / iCloud immediately,
            // without waiting on external ICS network fetches.
            eventStore.refreshSourcesIfNecessary()
            Task {
                await syncAll(forceICSFetch: false)
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                eventStore.refreshSourcesIfNecessary()
            }
            return nil
        } catch {
            return "Không thể xoá sự kiện: \(error.localizedDescription)"
        }
    }

    func events(on day: Date) -> [UnifiedCalendarEvent] {
        let cal = Calendar.current
        return events.filter { $0.occurs(on: day, calendar: cal) }
    }

    private func loadLocalCalendars() {
        let list = eventStore.calendars(for: .event).map { cal -> LocalCalendarInfo in
            let nsColor = cal.cgColor.flatMap { NSColor(cgColor: $0) } ?? NSColor.systemBlue
            return LocalCalendarInfo(
                id: cal.calendarIdentifier,
                title: cal.title,
                sourceTitle: cal.source.title,
                color: CodableColor(nsColor: nsColor),
                allowsModifications: cal.allowsContentModifications
            )
        }
        availableCalendars = list.sorted {
            if $0.sourceTitle != $1.sourceTitle {
                return $0.sourceTitle.localizedCaseInsensitiveCompare($1.sourceTitle) == .orderedAscending
            }
            return $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
        }
    }

    private func observeEventStoreChanges() {
        storeObserver = NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged,
            object: eventStore,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                await self?.syncAll(forceICSFetch: false)
            }
        }
    }

    private func fetchICS(subscriptionID: UUID, rangeStart: Date, rangeEnd: Date) async {
        guard let idx = settings.icsSubscriptions.firstIndex(where: { $0.id == subscriptionID }) else { return }
        let sub = settings.icsSubscriptions[idx]
        guard let url = ICSParser.normalizeURL(sub.urlString) else {
            settings.icsSubscriptions[idx].lastError = "URL không hợp lệ"
            return
        }

        do {
            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
            request.setValue("GODACalendar/1.0", forHTTPHeaderField: "User-Agent")
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                throw URLError(.badServerResponse)
            }
            guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
                throw URLError(.cannotDecodeContentData)
            }
            let parsed = ICSParser.parse(
                icsString: text,
                subscription: sub,
                rangeStart: rangeStart,
                rangeEnd: rangeEnd
            )
            icsEventsCache[sub.id] = parsed
            if let refreshIdx = settings.icsSubscriptions.firstIndex(where: { $0.id == subscriptionID }) {
                settings.icsSubscriptions[refreshIdx].lastUpdated = Date()
                settings.icsSubscriptions[refreshIdx].lastError = nil
            }
        } catch {
            if let refreshIdx = settings.icsSubscriptions.firstIndex(where: { $0.id == subscriptionID }) {
                settings.icsSubscriptions[refreshIdx].lastError = "Lỗi tải: \(error.localizedDescription)"
            }
        }
    }
}

import Foundation
import SwiftUI

enum EventSourceKind: Equatable {
    case eventKit(calendarID: String, eventID: String)
    case ics(subscriptionID: UUID)
}

struct UnifiedCalendarEvent: Identifiable, Equatable {
    let id: String
    let title: String
    let startDate: Date
    let endDate: Date
    let isAllDay: Bool
    let calendarTitle: String
    var calendarSource: String? = nil
    let color: CodableColor
    let location: String?
    let notes: String?
    let url: URL?
    let source: EventSourceKind
    var isCreatedByWidget: Bool = false

    func occurs(on day: Date, calendar: Calendar = .current) -> Bool {
        let dayStart = calendar.startOfDay(for: day)
        guard let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) else { return false }
        if isAllDay {
            // For all-day events, endDate is typically exclusive midnight of the day after
            let adjustedEnd = max(endDate, calendar.date(byAdding: .second, value: 1, to: startDate) ?? endDate)
            return startDate < dayEnd && adjustedEnd > dayStart
        }
        return startDate < dayEnd && endDate > dayStart
    }

    var timeLabel: String {
        if isAllDay {
            let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: startDate), to: Calendar.current.startOfDay(for: endDate)).day ?? 1
            if days > 1 {
                return "Cả ngày · \(days) ngày"
            }
            return "Cả ngày"
        }
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        let cal = Calendar.current
        if !cal.isDate(startDate, inSameDayAs: endDate) {
            let df = DateFormatter()
            df.dateFormat = "dd/MM HH:mm"
            return "\(df.string(from: startDate)) – \(df.string(from: endDate))"
        }
        return "\(formatter.string(from: startDate)) – \(formatter.string(from: endDate))"
    }

    var startTimeCompact: String {
        if isAllDay { return "●" }
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: startDate)
    }

    var calendarDisplayLabel: String {
        if let src = calendarSource, !src.isEmpty, src != calendarTitle {
            return "\(calendarTitle) (\(src))"
        }
        return calendarTitle
    }

    var extractedMeetingURL: URL? {
        if let url = url { return url }
        guard let notes = notes, !notes.isEmpty else { return nil }
        let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        let range = NSRange(notes.startIndex..<notes.endIndex, in: notes)
        return detector?.matches(in: notes, options: [], range: range).first?.url
    }
}

enum ICSParser {
    struct RawEvent {
        var uid: String = UUID().uuidString
        var summary: String = "(Không tiêu đề)"
        var location: String?
        var description: String?
        var urlString: String?
        var dtStartRaw: String?
        var dtStartParams: [String: String] = [:]
        var dtEndRaw: String?
        var dtEndParams: [String: String] = [:]
        var rrule: String?
        var exdates: Set<Date> = []
        var recurrenceId: Date?
    }

    static func normalizeURL(_ raw: String) -> URL? {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.lowercased().hasPrefix("webcal://") {
            trimmed = "https://" + trimmed.dropFirst("webcal://".count)
        } else if trimmed.lowercased().hasPrefix("webcals://") {
            trimmed = "https://" + trimmed.dropFirst("webcals://".count)
        }
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return nil
        }
        return url
    }

    static func parse(
        icsString: String,
        subscription: ICSSubscription,
        rangeStart: Date,
        rangeEnd: Date,
        calendar: Calendar = .current
    ) -> [UnifiedCalendarEvent] {
        let unfolded = unfoldLines(icsString)
        var rawEvents: [RawEvent] = []
        var current: RawEvent?

        for line in unfolded {
            let trimmed = line.trimmingCharacters(in: .newlines)
            if trimmed == "BEGIN:VEVENT" {
                current = RawEvent()
                continue
            }
            if trimmed == "END:VEVENT" {
                if let event = current {
                    rawEvents.append(event)
                }
                current = nil
                continue
            }
            guard var event = current else { continue }
            guard let colonIndex = trimmed.firstIndex(of: ":") else { continue }

            let headerPart = String(trimmed[..<colonIndex])
            let valuePart = String(trimmed[trimmed.index(after: colonIndex)...])
            let headerComponents = headerPart.split(separator: ";").map(String.init)
            guard let propName = headerComponents.first?.uppercased() else { continue }

            var params: [String: String] = [:]
            for part in headerComponents.dropFirst() {
                if let eq = part.firstIndex(of: "=") {
                    let k = String(part[..<eq]).uppercased()
                    let v = String(part[part.index(after: eq)...]).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
                    params[k] = v
                }
            }

            switch propName {
            case "UID":
                event.uid = unescape(valuePart)
            case "SUMMARY":
                event.summary = unescape(valuePart)
            case "LOCATION":
                let v = unescape(valuePart)
                event.location = v.isEmpty ? nil : v
            case "DESCRIPTION":
                let v = unescape(valuePart)
                event.description = v.isEmpty ? nil : v
            case "URL":
                event.urlString = unescape(valuePart)
            case "DTSTART":
                event.dtStartRaw = valuePart
                event.dtStartParams = params
            case "DTEND":
                event.dtEndRaw = valuePart
                event.dtEndParams = params
            case "RRULE":
                event.rrule = valuePart
            case "EXDATE":
                for token in valuePart.split(separator: ",") {
                    if let parsed = parseDate(raw: String(token), params: params, calendar: calendar) {
                        event.exdates.insert(calendar.startOfDay(for: parsed.date))
                    }
                }
            case "RECURRENCE-ID":
                if let parsed = parseDate(raw: valuePart, params: params, calendar: calendar) {
                    event.recurrenceId = calendar.startOfDay(for: parsed.date)
                }
            default:
                break
            }
            current = event
        }

        // Track overridden recurring occurrences by UID + day
        var overriddenKeys: Set<String> = []
        for raw in rawEvents {
            if let recId = raw.recurrenceId {
                overriddenKeys.insert("\(raw.uid)|\(Int(recId.timeIntervalSince1970))")
            }
        }

        var results: [UnifiedCalendarEvent] = []
        for raw in rawEvents {
            guard let startRaw = raw.dtStartRaw,
                  let startInfo = parseDate(raw: startRaw, params: raw.dtStartParams, calendar: calendar) else {
                continue
            }
            let endDate: Date
            if let endRaw = raw.dtEndRaw,
               let endInfo = parseDate(raw: endRaw, params: raw.dtEndParams, calendar: calendar) {
                endDate = endInfo.date
            } else if startInfo.isAllDay {
                endDate = calendar.date(byAdding: .day, value: 1, to: startInfo.date) ?? startInfo.date
            } else {
                endDate = calendar.date(byAdding: .hour, value: 1, to: startInfo.date) ?? startInfo.date
            }
            let duration = max(startInfo.isAllDay ? 86400 : 60, endDate.timeIntervalSince(startInfo.date))

            let occurrences: [Date]
            if let rrule = raw.rrule, !rrule.isEmpty, raw.recurrenceId == nil {
                occurrences = expandRRule(
                    rrule: rrule,
                    start: startInfo.date,
                    isAllDay: startInfo.isAllDay,
                    rangeStart: rangeStart,
                    rangeEnd: rangeEnd,
                    calendar: calendar
                )
            } else {
                occurrences = [startInfo.date]
            }

            for occStart in occurrences {
                let occDay = calendar.startOfDay(for: occStart)
                if raw.exdates.contains(occDay) { continue }
                if raw.recurrenceId == nil && overriddenKeys.contains("\(raw.uid)|\(Int(occDay.timeIntervalSince1970))") {
                    continue
                }
                let occEnd = occStart.addingTimeInterval(duration)
                guard occStart < rangeEnd && occEnd > rangeStart else { continue }

                let eventID = "ics-\(subscription.id.uuidString)-\(raw.uid)-\(Int(occStart.timeIntervalSince1970))"
                results.append(
                    UnifiedCalendarEvent(
                        id: eventID,
                        title: raw.summary.isEmpty ? "(Không tiêu đề)" : raw.summary,
                        startDate: occStart,
                        endDate: occEnd,
                        isAllDay: startInfo.isAllDay,
                        calendarTitle: subscription.name,
                        calendarSource: "ICS",
                        color: subscription.color,
                        location: raw.location,
                        notes: raw.description,
                        url: raw.urlString.flatMap { URL(string: $0) },
                        source: .ics(subscriptionID: subscription.id)
                    )
                )
            }
        }

        return results
    }

    private static func unfoldLines(_ text: String) -> [String] {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        let rawLines = normalized.components(separatedBy: "\n")
        var result: [String] = []
        for line in rawLines {
            if let first = line.first, first == " " || first == "\t", !result.isEmpty {
                result[result.count - 1].append(contentsOf: line.dropFirst())
            } else if !line.isEmpty {
                result.append(line)
            }
        }
        return result
    }

    private static func unescape(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\n", with: "\n")
            .replacingOccurrences(of: "\\N", with: "\n")
            .replacingOccurrences(of: "\\,", with: ",")
            .replacingOccurrences(of: "\\;", with: ";")
            .replacingOccurrences(of: "\\\\", with: "\\")
    }

    private static func parseDate(raw: String, params: [String: String], calendar: Calendar) -> (date: Date, isAllDay: Bool)? {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let isDateOnly = params["VALUE"]?.uppercased() == "DATE" || (value.count == 8 && value.allSatisfy(\.isNumber))

        if isDateOnly {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.timeZone = calendar.timeZone
            f.dateFormat = "yyyyMMdd"
            guard let date = f.date(from: String(value.prefix(8))) else { return nil }
            return (date, true)
        }

        let tz: TimeZone
        if value.hasSuffix("Z") {
            tz = TimeZone(secondsFromGMT: 0)!
        } else if let tzid = params["TZID"], let resolved = resolveTimeZone(tzid) {
            tz = resolved
        } else {
            tz = calendar.timeZone
        }

        let cleaned = value.hasSuffix("Z") ? String(value.dropLast()) : value
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = tz
        f.dateFormat = cleaned.count >= 15 ? "yyyyMMdd'T'HHmmss" : "yyyyMMdd'T'HHmm"
        guard let date = f.date(from: cleaned) else { return nil }
        return (date, false)
    }

    private static func resolveTimeZone(_ tzid: String) -> TimeZone? {
        if let tz = TimeZone(identifier: tzid) { return tz }
        // Handle common Windows/Google aliases
        switch tzid {
        case "SE Asia Standard Time", "Indochina Time":
            return TimeZone(identifier: "Asia/Ho_Chi_Minh")
        case "UTC", "GMT", "Etc/UTC":
            return TimeZone(secondsFromGMT: 0)
        default:
            return nil
        }
    }

    private static func expandRRule(
        rrule: String,
        start: Date,
        isAllDay: Bool,
        rangeStart: Date,
        rangeEnd: Date,
        calendar: Calendar
    ) -> [Date] {
        var rules: [String: String] = [:]
        for part in rrule.split(separator: ";") {
            let kv = part.split(separator: "=", maxSplits: 1)
            if kv.count == 2 {
                rules[String(kv[0]).uppercased()] = String(kv[1]).uppercased()
            }
        }
        guard let freq = rules["FREQ"] else { return [start] }
        let interval = max(1, Int(rules["INTERVAL"] ?? "1") ?? 1)
        let maxCount = Int(rules["COUNT"] ?? "")
        let untilDate: Date? = rules["UNTIL"].flatMap { parseDate(raw: $0, params: [:], calendar: calendar)?.date }
        let byDayCodes = rules["BYDAY"]?.split(separator: ",").map(String.init) ?? []
        let weekdayMap: [String: Int] = ["SU": 1, "MO": 2, "TU": 3, "WE": 4, "TH": 5, "FR": 6, "SA": 7]
        let byWeekdays = byDayCodes.compactMap { code -> Int? in
            let suffix = String(code.suffix(2))
            return weekdayMap[suffix]
        }

        let limitEnd = min(rangeEnd, untilDate ?? rangeEnd)
        var results: [Date] = []
        var totalGenerated = 0
        let hardLimit = 1000
        let startComps = calendar.dateComponents([.hour, .minute, .second], from: start)

        var cursor = start
        var safetyIterations = 0

        while cursor <= limitEnd && safetyIterations < 2000 {
            safetyIterations += 1
            if let maxCount = maxCount, totalGenerated >= maxCount { break }
            if results.count >= hardLimit { break }

            switch freq {
            case "DAILY":
                if cursor >= rangeStart && (untilDate == nil || cursor <= untilDate!) {
                    results.append(cursor)
                }
                totalGenerated += 1
                guard let next = calendar.date(byAdding: .day, value: interval, to: cursor) else { return results }
                cursor = next

            case "WEEKLY":
                if byWeekdays.isEmpty {
                    if cursor >= rangeStart && (untilDate == nil || cursor <= untilDate!) {
                        results.append(cursor)
                    }
                    totalGenerated += 1
                } else {
                    var weekCal = calendar
                    weekCal.firstWeekday = 2
                    let weekStart = weekCal.dateInterval(of: .weekOfYear, for: cursor)?.start ?? cursor
                    for offset in 0..<7 {
                        guard let candidateDay = calendar.date(byAdding: .day, value: offset, to: weekStart) else { continue }
                        let wd = calendar.component(.weekday, from: candidateDay)
                        guard byWeekdays.contains(wd) else { continue }
                        var comps = calendar.dateComponents([.year, .month, .day], from: candidateDay)
                        comps.hour = isAllDay ? 0 : startComps.hour
                        comps.minute = isAllDay ? 0 : startComps.minute
                        comps.second = isAllDay ? 0 : startComps.second
                        guard let candidate = calendar.date(from: comps) else { continue }
                        if candidate < start { continue }
                        if let until = untilDate, candidate > until { continue }
                        if let maxCount = maxCount, totalGenerated >= maxCount { break }
                        totalGenerated += 1
                        if candidate >= rangeStart && candidate <= limitEnd {
                            results.append(candidate)
                        }
                    }
                }
                guard let next = calendar.date(byAdding: .weekOfYear, value: interval, to: cursor) else { return results }
                cursor = next

            case "MONTHLY":
                if cursor >= rangeStart && (untilDate == nil || cursor <= untilDate!) {
                    results.append(cursor)
                }
                totalGenerated += 1
                guard let next = calendar.date(byAdding: .month, value: interval, to: cursor) else { return results }
                cursor = next

            case "YEARLY":
                if cursor >= rangeStart && (untilDate == nil || cursor <= untilDate!) {
                    results.append(cursor)
                }
                totalGenerated += 1
                guard let next = calendar.date(byAdding: .year, value: interval, to: cursor) else { return results }
                cursor = next

            default:
                return [start]
            }
        }

        return results
    }
}

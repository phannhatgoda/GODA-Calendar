import Foundation
import AppKit

struct ScreenSaverEventItem: Codable {
    let title: String
    let timeText: String
    let isAllDay: Bool
    let colorHex: String
}

struct ScreenSaverSnapshot: Codable {
    let updatedAt: String
    let dateKey: String
    let events: [ScreenSaverEventItem]
}

@MainActor
final class LockScreenManager: ObservableObject {
    static let shared = LockScreenManager()

    static let saverBundleName = "GODA Calendar.saver"

    @Published var loginTextStatus: String = ""
    @Published var currentLoginText: String = ""
    @Published var isScreenSaverInstalled: Bool = false
    @Published var saverStatus: String = ""

    private init() {
        refreshStatus()
    }

    static var snapshotURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = base.appendingPathComponent("GODA Calendar", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("screensaver-events.json")
    }

    static var installedSaverURL: URL {
        let base = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first!
        let dir = base.appendingPathComponent("Screen Savers", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent(saverBundleName)
    }

    static var bundledSaverURL: URL? {
        Bundle.main.resourceURL?.appendingPathComponent(saverBundleName)
    }

    func refreshStatus() {
        currentLoginText = readCurrentLoginText()
        isScreenSaverInstalled = FileManager.default.fileExists(atPath: Self.installedSaverURL.path)
    }

    func readCurrentLoginText() -> String {
        let prefs = UserDefaults(suiteName: "/Library/Preferences/com.apple.loginwindow")
        return prefs?.string(forKey: "LoginwindowText")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    func formatLockScreenMessage(for date: Date = Date(), events: [UnifiedCalendarEvent]) -> String {
        let cal = Calendar.current
        let wd: String
        switch cal.component(.weekday, from: date) {
        case 1: wd = "CN"
        case 2: wd = "T2"
        case 3: wd = "T3"
        case 4: wd = "T4"
        case 5: wd = "T5"
        case 6: wd = "T6"
        case 7: wd = "T7"
        default: wd = ""
        }
        let d = cal.component(.day, from: date)
        let m = cal.component(.month, from: date)
        let y = cal.component(.year, from: date)
        let lunar = VietnameseLunar.lunarDate(from: date, calendar: cal)
        var parts = [
            "\(wd), \(String(format: "%02d/%02d/%04d", d, m, y))",
            "\(lunar.compactMonthDay) ÂL (\(lunar.canChiDay))",
        ]
        if let holiday = VietnameseLunar.holiday(for: date, lunar: lunar, calendar: cal), !holiday.name.isEmpty {
            parts.append(holiday.name)
        }
        if !events.isEmpty {
            parts.append("\(events.count) sự kiện")
        }
        return parts.joined(separator: " · ")
    }

    func writeScreenSaverSnapshot(events: [UnifiedCalendarEvent], date: Date = Date()) {
        let cal = Calendar.current
        let timeFmt = DateFormatter()
        timeFmt.dateFormat = "HH:mm"
        let dateKeyFmt = DateFormatter()
        dateKeyFmt.dateFormat = "yyyy-MM-dd"
        let isoFmt = ISO8601DateFormatter()

        let todayEvents = events
            .filter { $0.occurs(on: date, calendar: cal) }
            .sorted {
                if $0.isAllDay != $1.isAllDay { return $0.isAllDay }
                return $0.startDate < $1.startDate
            }
            .prefix(8)
            .map { ev -> ScreenSaverEventItem in
                let t = ev.isAllDay ? "Cả ngày" : timeFmt.string(from: ev.startDate)
                let hex = String(format: "#%02X%02X%02X",
                                 Int(round(ev.color.red * 255)),
                                 Int(round(ev.color.green * 255)),
                                 Int(round(ev.color.blue * 255)))
                return ScreenSaverEventItem(title: ev.title, timeText: t, isAllDay: ev.isAllDay, colorHex: hex)
            }

        let snap = ScreenSaverSnapshot(
            updatedAt: isoFmt.string(from: Date()),
            dateKey: dateKeyFmt.string(from: date),
            events: Array(todayEvents)
        )
        if let data = try? JSONEncoder().encode(snap) {
            try? data.write(to: Self.snapshotURL, options: .atomic)
        }
    }

    func applyLoginWindowText(_ text: String) {
        let escaped = text
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let shellCmd = "/usr/bin/defaults write /Library/Preferences/com.apple.loginwindow LoginwindowText \"\(escaped)\""
        let asEscaped = shellCmd
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let scriptSource = "do shell script \"\(asEscaped)\" with administrator privileges"

        var error: NSDictionary?
        if let script = NSAppleScript(source: scriptSource) {
            script.executeAndReturnError(&error)
            if let error = error {
                let num = error[NSAppleScript.errorNumber] as? Int
                if num == -128 {
                    loginTextStatus = "Đã huỷ nhập mật khẩu."
                } else {
                    loginTextStatus = "Không thể đặt dòng chữ: \(error[NSAppleScript.errorMessage] ?? "Lỗi không xác định")"
                }
                return
            }
            refreshStatus()
            loginTextStatus = "Đã cập nhật dòng chữ màn hình khoá!"
        }
    }

    func clearLoginWindowText() {
        let shellCmd = "/usr/bin/defaults delete /Library/Preferences/com.apple.loginwindow LoginwindowText || true"
        let asEscaped = shellCmd
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let scriptSource = "do shell script \"\(asEscaped)\" with administrator privileges"

        var error: NSDictionary?
        if let script = NSAppleScript(source: scriptSource) {
            script.executeAndReturnError(&error)
            if let error = error {
                let num = error[NSAppleScript.errorNumber] as? Int
                if num == -128 {
                    loginTextStatus = "Đã huỷ thao tác."
                } else {
                    loginTextStatus = "Không thể xoá: \(error[NSAppleScript.errorMessage] ?? "Lỗi không xác định")"
                }
                return
            }
            refreshStatus()
            loginTextStatus = "Đã gỡ dòng chữ màn hình khoá."
        }
    }

    func installScreenSaver() {
        guard let src = Self.bundledSaverURL, FileManager.default.fileExists(atPath: src.path) else {
            saverStatus = "Không tìm thấy gói GODA Calendar.saver trong ứng dụng."
            return
        }
        let dst = Self.installedSaverURL
        do {
            if FileManager.default.fileExists(atPath: dst.path) {
                try FileManager.default.removeItem(at: dst)
            }
            try FileManager.default.copyItem(at: src, to: dst)
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
            p.arguments = ["-dr", "com.apple.quarantine", dst.path]
            try? p.run()
            p.waitUntilExit()

            refreshStatus()
            saverStatus = "Đã cài Màn hình chờ! Chọn \"GODA Calendar\" trong Cài đặt vừa mở."
            openScreenSaverSettings()
        } catch {
            saverStatus = "Lỗi cài Màn hình chờ: \(error.localizedDescription)"
        }
    }

    func removeScreenSaver() {
        let dst = Self.installedSaverURL
        do {
            if FileManager.default.fileExists(atPath: dst.path) {
                try FileManager.default.removeItem(at: dst)
            }
            refreshStatus()
            saverStatus = "Đã gỡ Màn hình chờ GODA Calendar."
        } catch {
            saverStatus = "Không thể gỡ: \(error.localizedDescription)"
        }
    }

    func openScreenSaverSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.ScreenSaver-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }
}

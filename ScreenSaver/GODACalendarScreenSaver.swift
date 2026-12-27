import AppKit
import ScreenSaver

private struct SaverEventItem: Codable {
    let title: String
    let timeText: String
    let isAllDay: Bool
    let colorHex: String
}

private struct SaverSnapshot: Codable {
    let updatedAt: String
    let dateKey: String
    let events: [SaverEventItem]
}

@objc(GODACalendarScreenSaverView)
public final class GODACalendarScreenSaverView: ScreenSaverView {
    private var driftOffset: NSPoint = .zero
    private var lastDriftMinute: Int = -1
    private var cachedEvents: [SaverEventItem] = []
    private var lastEventsLoad: Date = .distantPast

    public override init?(frame: NSRect, isPreview: Bool) {
        super.init(frame: frame, isPreview: isPreview)
        animationTimeInterval = 1.0
        loadSnapshotIfNeeded(force: true)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        animationTimeInterval = 1.0
        loadSnapshotIfNeeded(force: true)
    }

    public override func animateOneFrame() {
        let now = Date()
        let cal = Calendar.current
        let minute = cal.component(.minute, from: now)
        if minute != lastDriftMinute {
            lastDriftMinute = minute
            // Gentle pixel shift every minute to prevent burn-in
            driftOffset = NSPoint(
                x: CGFloat.random(in: -18...18),
                y: CGFloat.random(in: -12...12)
            )
            loadSnapshotIfNeeded(force: false)
        }
        needsDisplay = true
    }

    private func loadSnapshotIfNeeded(force: Bool) {
        if !force && Date().timeIntervalSince(lastEventsLoad) < 60 { return }
        lastEventsLoad = Date()
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let url = base
            .appendingPathComponent("GODA Calendar", isDirectory: true)
            .appendingPathComponent("screensaver-events.json")
        guard let data = try? Data(contentsOf: url),
              let snap = try? JSONDecoder().decode(SaverSnapshot.self, from: data) else {
            cachedEvents = []
            return
        }
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy-MM-dd"
        if snap.dateKey == fmt.string(from: Date()) {
            cachedEvents = snap.events
        } else {
            cachedEvents = []
        }
    }

    private func nsColor(hex: String, alpha: CGFloat = 1.0) -> NSColor {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r = CGFloat((int >> 16) & 0xFF) / 255.0
        let g = CGFloat((int >> 8) & 0xFF) / 255.0
        let b = CGFloat(int & 0xFF) / 255.0
        return NSColor(srgbRed: r, green: g, blue: b, alpha: alpha)
    }

    public override func draw(_ rect: NSRect) {
        let now = Date()
        let cal = Calendar.current
        let scale = max(0.35, min(1.2, rect.width / 1440.0))

        // Background gradient (GODA Navy)
        let bg = NSGradient(colors: [
            nsColor(hex: "#091326"),
            nsColor(hex: "#152A51"),
            nsColor(hex: "#0C1933"),
        ])
        bg?.draw(in: rect, angle: -45)

        let center = NSPoint(
            x: rect.midX + (isPreview ? 0 : driftOffset.x * scale),
            y: rect.midY + (isPreview ? 0 : driftOffset.y * scale)
        )

        // Subtle glass panel
        let panelW = min(rect.width * 0.72, 760 * scale)
        let panelH = cachedEvents.isEmpty ? 320 * scale : min(rect.height * 0.72, 510 * scale)
        let panelRect = NSRect(x: center.x - panelW / 2, y: center.y - panelH / 2, width: panelW, height: panelH)
        let panelPath = NSBezierPath(roundedRect: panelRect, xRadius: 28 * scale, yRadius: 28 * scale)
        nsColor(hex: "#FFFFFF", alpha: 0.06).setFill()
        panelPath.fill()
        nsColor(hex: "#FFFFFF", alpha: 0.14).setStroke()
        panelPath.lineWidth = max(1, 1.2 * scale)
        panelPath.stroke()

        // Time HH:mm
        let timeFmt = DateFormatter()
        timeFmt.dateFormat = "HH:mm"
        let timeStr = timeFmt.string(from: now) as NSString
        let timeAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 112 * scale, weight: .bold),
            .foregroundColor: NSColor.white,
        ]
        let timeSize = timeStr.size(withAttributes: timeAttrs)
        var cursorY = panelRect.maxY - 40 * scale - timeSize.height
        timeStr.draw(at: NSPoint(x: center.x - timeSize.width / 2, y: cursorY), withAttributes: timeAttrs)

        // Solar date line
        let wdNames = ["", "Chủ Nhật", "Thứ Hai", "Thứ Ba", "Thứ Tư", "Thứ Năm", "Thứ Sáu", "Thứ Bảy"]
        let wd = wdNames[cal.component(.weekday, from: now)]
        let d = cal.component(.day, from: now)
        let m = cal.component(.month, from: now)
        let y = cal.component(.year, from: now)
        let solarStr = "\(wd), \(String(format: "%02d/%02d/%04d", d, m, y))" as NSString
        let solarAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 28 * scale, weight: .semibold),
            .foregroundColor: nsColor(hex: "#E5EEFA"),
        ]
        let solarSize = solarStr.size(withAttributes: solarAttrs)
        cursorY -= 14 * scale + solarSize.height
        solarStr.draw(at: NSPoint(x: center.x - solarSize.width / 2, y: cursorY), withAttributes: solarAttrs)

        // Lunar date line
        let lunar = VietnameseLunar.lunarDate(from: now, calendar: cal)
        var lunarText = "\(lunar.fullText) · Ngày \(lunar.canChiDay) · Tháng \(lunar.canChiMonth) · Năm \(lunar.canChiYear)"
        if let holiday = VietnameseLunar.holiday(for: now, lunar: lunar, calendar: cal) {
            lunarText += "  •  \(holiday.name)"
        }
        let lunarStr = lunarText as NSString
        let lunarAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 18 * scale, weight: .medium),
            .foregroundColor: nsColor(hex: "#5FF5DA"),
        ]
        let lunarSize = lunarStr.size(withAttributes: lunarAttrs)
        cursorY -= 10 * scale + lunarSize.height
        lunarStr.draw(at: NSPoint(x: center.x - lunarSize.width / 2, y: cursorY), withAttributes: lunarAttrs)

        // Today events list
        if !cachedEvents.isEmpty {
            cursorY -= 26 * scale
            let divider = NSBezierPath()
            divider.move(to: NSPoint(x: panelRect.minX + 48 * scale, y: cursorY))
            divider.line(to: NSPoint(x: panelRect.maxX - 48 * scale, y: cursorY))
            nsColor(hex: "#FFFFFF", alpha: 0.14).setStroke()
            divider.lineWidth = 1
            divider.stroke()

            let maxRows = isPreview ? 3 : min(6, cachedEvents.count)
            let rowH = 29 * scale
            let leftX = panelRect.minX + 54 * scale
            let rightX = panelRect.maxX - 54 * scale

            for i in 0..<maxRows {
                let ev = cachedEvents[i]
                cursorY -= rowH
                if cursorY < panelRect.minY + 18 * scale { break }

                let dotRect = NSRect(x: leftX, y: cursorY + 7 * scale, width: 8 * scale, height: 8 * scale)
                nsColor(hex: ev.colorHex, alpha: 0.95).setFill()
                NSBezierPath(ovalIn: dotRect).fill()

                let timeAttrsEv: [NSAttributedString.Key: Any] = [
                    .font: NSFont.monospacedDigitSystemFont(ofSize: 15 * scale, weight: .medium),
                    .foregroundColor: nsColor(hex: "#9BB4D6"),
                ]
                let tStr = ev.timeText as NSString
                tStr.draw(at: NSPoint(x: leftX + 18 * scale, y: cursorY + 2 * scale), withAttributes: timeAttrsEv)

                let titleAttrsEv: [NSAttributedString.Key: Any] = [
                    .font: NSFont.systemFont(ofSize: 16 * scale, weight: .medium),
                    .foregroundColor: NSColor.white.withAlphaComponent(0.92),
                ]
                let titleX = leftX + 104 * scale
                let maxW = max(60, rightX - titleX)
                let pStyle = NSMutableParagraphStyle()
                pStyle.lineBreakMode = .byTruncatingTail
                var tAttrs = titleAttrsEv
                tAttrs[.paragraphStyle] = pStyle
                (ev.title as NSString).draw(
                    in: NSRect(x: titleX, y: cursorY + 1 * scale, width: maxW, height: 22 * scale),
                    withAttributes: tAttrs
                )
            }
        }
    }
}

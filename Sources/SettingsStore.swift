import Foundation
import SwiftUI
import AppKit
import Combine
import ServiceManagement

struct CodableColor: Codable, Equatable {
    var red: Double
    var green: Double
    var blue: Double
    var alpha: Double

    init(red: Double, green: Double, blue: Double, alpha: Double = 1.0) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    init(hex: String, alpha: Double = 1.0) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)
        if cleaned.count == 6 {
            self.red = Double((value >> 16) & 0xFF) / 255.0
            self.green = Double((value >> 8) & 0xFF) / 255.0
            self.blue = Double(value & 0xFF) / 255.0
            self.alpha = alpha
        } else {
            self.red = 1.0
            self.green = 1.0
            self.blue = 1.0
            self.alpha = alpha
        }
    }

    init(nsColor: NSColor) {
        let rgb = nsColor.usingColorSpace(.sRGB) ?? nsColor
        self.red = Double(rgb.redComponent)
        self.green = Double(rgb.greenComponent)
        self.blue = Double(rgb.blueComponent)
        self.alpha = Double(rgb.alphaComponent)
    }

    init(color: Color) {
        self.init(nsColor: NSColor(color))
    }

    var nsColor: NSColor {
        NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
    }

    var color: Color {
        Color(nsColor: nsColor)
    }

    /// Relative luminance (0 = black, 1 = white) for accessible foreground contrast.
    var luminance: Double {
        0.2126 * red + 0.7152 * green + 0.0722 * blue
    }

    var contrastingTextColor: Color {
        luminance > 0.56 ? Color(nsColor: NSColor(srgbRed: 0.06, green: 0.12, blue: 0.24, alpha: 1.0)) : .white
    }

    func withAlpha(_ newAlpha: Double) -> Color {
        Color(nsColor: NSColor(srgbRed: red, green: green, blue: blue, alpha: newAlpha))
    }
}

enum WidgetWindowLevel: String, CaseIterable, Codable, Identifiable {
    case desktop
    case normal
    case floating

    var id: String { rawValue }

    var label: String {
        switch self {
        case .desktop: return "Ghim trên Desktop"
        case .normal: return "Cửa sổ bình thường"
        case .floating: return "Luôn nổi trên cùng"
        }
    }

    var description: String {
        switch self {
        case .desktop: return "Nằm ngay dưới các ứng dụng khác, giống widget macOS mặc định."
        case .normal: return "Hoạt động như cửa sổ bình thường khi chuyển ứng dụng."
        case .floating: return "Luôn hiển thị phía trên các cửa sổ làm việc."
        }
    }
}

enum GlassMaterialStyle: String, CaseIterable, Codable, Identifiable {
    case liquidGlassClear
    case liquidGlassRegular
    case hudWindow
    case popover
    case menu
    case sidebar
    case ultraLight
    case dark

    var id: String { rawValue }

    var isLiquidGlass: Bool {
        self == .liquidGlassClear || self == .liquidGlassRegular
    }

    var label: String {
        switch self {
        case .liquidGlassClear: return "Gương kính trong (Apple Liquid)"
        case .liquidGlassRegular: return "Gương kính mờ (Apple Liquid)"
        case .hudWindow: return "Kính tối sâu"
        case .popover: return "Kính mờ cân bằng"
        case .menu: return "Kính sáng mịn"
        case .sidebar: return "Kính Sidebar"
        case .ultraLight: return "Sương sáng"
        case .dark: return "Kính đen"
        }
    }

    var nsMaterial: NSVisualEffectView.Material {
        switch self {
        case .liquidGlassClear: return .underWindowBackground
        case .liquidGlassRegular: return .popover
        case .hudWindow: return .hudWindow
        case .popover: return .popover
        case .menu: return .menu
        case .sidebar: return .sidebar
        case .ultraLight: return .underWindowBackground
        case .dark: return .titlebar
        }
    }

    var forcedAppearance: NSAppearance? {
        switch self {
        case .hudWindow, .dark:
            return NSAppearance(named: .darkAqua)
        case .ultraLight, .menu, .liquidGlassClear:
            return NSAppearance(named: .aqua)
        case .popover, .sidebar, .liquidGlassRegular:
            return nil
        }
    }
}

enum AgendaLayoutMode: String, CaseIterable, Codable, Identifiable {
    case auto
    case hidden
    case side
    case bottom

    var id: String { rawValue }

    var label: String {
        switch self {
        case .auto: return "Tự động theo kích thước"
        case .hidden: return "Chỉ hiện lịch tháng"
        case .side: return "Danh sách bên phải"
        case .bottom: return "Danh sách bên dưới"
        }
    }
}

struct ICSSubscription: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var name: String
    var urlString: String
    var color: CodableColor
    var isEnabled: Bool = true
    var lastUpdated: Date?
    var lastError: String?
}

struct ThemePreset: Identifiable, Equatable {
    let id: String
    let name: String
    let backgroundColor: CodableColor
    let textColor: CodableColor
    let secondaryTextColor: CodableColor
    let accentColor: CodableColor
    let lunarColor: CodableColor
    let borderColor: CodableColor
    let backgroundOpacity: Double
    let useBlur: Bool
    let blurStyle: GlassMaterialStyle
    let showBorder: Bool
    let showShadow: Bool

    static let presets: [ThemePreset] = [
        ThemePreset(
            id: "apple-liquid-light",
            name: "Gương kính sáng",
            backgroundColor: CodableColor(hex: "#FFFFFF"),
            textColor: CodableColor(hex: "#102238"),
            secondaryTextColor: CodableColor(hex: "#3E5A78"),
            accentColor: CodableColor(hex: "#1C3D73"),
            lunarColor: CodableColor(hex: "#0D9488"),
            borderColor: CodableColor(hex: "#FFFFFF"),
            backgroundOpacity: 0.08,
            useBlur: true,
            blurStyle: .liquidGlassClear,
            showBorder: true,
            showShadow: true
        ),
        ThemePreset(
            id: "apple-liquid-dark",
            name: "Gương kính tối",
            backgroundColor: CodableColor(hex: "#152A51"),
            textColor: CodableColor(hex: "#FFFFFF"),
            secondaryTextColor: CodableColor(hex: "#C5D8F0"),
            accentColor: CodableColor(hex: "#3BF0CD"),
            lunarColor: CodableColor(hex: "#7CE9FF"),
            borderColor: CodableColor(hex: "#FFFFFF"),
            backgroundOpacity: 0.22,
            useBlur: true,
            blurStyle: .liquidGlassRegular,
            showBorder: true,
            showShadow: true
        ),
        ThemePreset(
            id: "goda-navy",
            name: "GODA Navy",
            backgroundColor: CodableColor(hex: "#152A51"),
            textColor: CodableColor(hex: "#F4F8FF"),
            secondaryTextColor: CodableColor(hex: "#9BB4D6"),
            accentColor: CodableColor(hex: "#3BF0CD"),
            lunarColor: CodableColor(hex: "#6CE5FF"),
            borderColor: CodableColor(hex: "#2A92C2"),
            backgroundOpacity: 0.88,
            useBlur: true,
            blurStyle: .hudWindow,
            showBorder: true,
            showShadow: true
        ),
        ThemePreset(
            id: "goda-glass",
            name: "GODA Glass",
            backgroundColor: CodableColor(hex: "#152A51"),
            textColor: CodableColor(hex: "#FFFFFF"),
            secondaryTextColor: CodableColor(hex: "#B9CEE8"),
            accentColor: CodableColor(hex: "#3BF0CD"),
            lunarColor: CodableColor(hex: "#7CE9FF"),
            borderColor: CodableColor(hex: "#3BF0CD"),
            backgroundOpacity: 0.48,
            useBlur: true,
            blurStyle: .hudWindow,
            showBorder: true,
            showShadow: true
        ),
        ThemePreset(
            id: "goda-light",
            name: "GODA Sáng",
            backgroundColor: CodableColor(hex: "#F4F8FC"),
            textColor: CodableColor(hex: "#152A51"),
            secondaryTextColor: CodableColor(hex: "#4E6A94"),
            accentColor: CodableColor(hex: "#1C3D73"),
            lunarColor: CodableColor(hex: "#0D9488"),
            borderColor: CodableColor(hex: "#2A92C2"),
            backgroundOpacity: 0.86,
            useBlur: true,
            blurStyle: .menu,
            showBorder: true,
            showShadow: true
        ),
        ThemePreset(
            id: "apple-light",
            name: "Trắng tối giản",
            backgroundColor: CodableColor(hex: "#FFFFFF"),
            textColor: CodableColor(hex: "#1C1C1E"),
            secondaryTextColor: CodableColor(hex: "#6E6E73"),
            accentColor: CodableColor(hex: "#FF3B30"),
            lunarColor: CodableColor(hex: "#D45113"),
            borderColor: CodableColor(hex: "#FFFFFF"),
            backgroundOpacity: 0.94,
            useBlur: true,
            blurStyle: .ultraLight,
            showBorder: true,
            showShadow: true
        ),
        ThemePreset(
            id: "doraemon",
            name: "Xanh Dora",
            backgroundColor: CodableColor(hex: "#E6F6FF"),
            textColor: CodableColor(hex: "#0F2940"),
            secondaryTextColor: CodableColor(hex: "#3E6280"),
            accentColor: CodableColor(hex: "#E63946"),
            lunarColor: CodableColor(hex: "#B45309"),
            borderColor: CodableColor(hex: "#FFD43B"),
            backgroundOpacity: 0.78,
            useBlur: true,
            blurStyle: .ultraLight,
            showBorder: true,
            showShadow: true
        ),
        ThemePreset(
            id: "butter-yellow",
            name: "Vàng bơ",
            backgroundColor: CodableColor(hex: "#FFF8DC"),
            textColor: CodableColor(hex: "#2F2612"),
            secondaryTextColor: CodableColor(hex: "#73633A"),
            accentColor: CodableColor(hex: "#DC2626"),
            lunarColor: CodableColor(hex: "#B45309"),
            borderColor: CodableColor(hex: "#F59E0B"),
            backgroundOpacity: 0.85,
            useBlur: true,
            blurStyle: .ultraLight,
            showBorder: true,
            showShadow: true
        ),
        ThemePreset(
            id: "sakura",
            name: "Hồng đào",
            backgroundColor: CodableColor(hex: "#FFF0F4"),
            textColor: CodableColor(hex: "#3D1827"),
            secondaryTextColor: CodableColor(hex: "#864C62"),
            accentColor: CodableColor(hex: "#E11D48"),
            lunarColor: CodableColor(hex: "#B45309"),
            borderColor: CodableColor(hex: "#F9A8D4"),
            backgroundOpacity: 0.80,
            useBlur: true,
            blurStyle: .ultraLight,
            showBorder: true,
            showShadow: true
        ),
        ThemePreset(
            id: "transparent",
            name: "Trong suốt hẳn",
            backgroundColor: CodableColor(hex: "#000000"),
            textColor: CodableColor(hex: "#F4F8FF"),
            secondaryTextColor: CodableColor(hex: "#B9CEE8"),
            accentColor: CodableColor(hex: "#3BF0CD"),
            lunarColor: CodableColor(hex: "#6CE5FF"),
            borderColor: CodableColor(hex: "#FFFFFF"),
            backgroundOpacity: 0.0,
            useBlur: false,
            blurStyle: .hudWindow,
            showBorder: false,
            showShadow: false
        )
    ]
}

@MainActor
final class SettingsStore: ObservableObject {
    static let shared = SettingsStore()

    private let defaults = UserDefaults.standard
    private let key = "GODACalendar.Settings.v1"
    private let legacyDomain = "com.godamedia.lunarcalendarwidget"
    private let legacyKey = "LunarCalendarWidget.Settings.v1"
    private var cancellables = Set<AnyCancellable>()
    private var isLoading = false

    // Geometry
    @Published var windowX: Double = 600
    @Published var windowY: Double = 520
    @Published var hasSavedPosition: Bool = false
    @Published var windowWidth: Double = 300
    @Published var windowHeight: Double = 325

    // Appearance (GODA brand identity default: Navy #152A51, Cobalt #1C3D73, Ocean #2A92C2, Mint #3BF0CD)
    @Published var selectedPresetId: String = "goda-navy"
    @Published var backgroundColor: CodableColor = CodableColor(hex: "#152A51")
    @Published var textColor: CodableColor = CodableColor(hex: "#F4F8FF")
    @Published var secondaryTextColor: CodableColor = CodableColor(hex: "#9BB4D6")
    @Published var accentColor: CodableColor = CodableColor(hex: "#3BF0CD")
    @Published var lunarColor: CodableColor = CodableColor(hex: "#6CE5FF")
    @Published var borderColor: CodableColor = CodableColor(hex: "#2A92C2")
    @Published var backgroundOpacity: Double = 0.88
    @Published var cornerRadius: Double = 24
    @Published var useBlur: Bool = true
    @Published var blurStyle: GlassMaterialStyle = .hudWindow
    @Published var showBorder: Bool = true
    @Published var showShadow: Bool = true
    @Published var fontScale: Double = 1.0

    // Display options
    @Published var showLunarDates: Bool = true
    @Published var showCanChi: Bool = true
    @Published var showHolidays: Bool = true
    @Published var highlightSpecialLunarDays: Bool = true
    @Published var showWeekNumbers: Bool = false
    @Published var startWeekOnMonday: Bool = true
    @Published var showEventIndicators: Bool = true
    @Published var showEventPillsWhenLarge: Bool = true
    @Published var agendaLayout: AgendaLayoutMode = .auto
    @Published var showWeekendHighlight: Bool = true

    // Window behavior
    @Published var windowLevel: WidgetWindowLevel = .desktop
    @Published var isLocked: Bool = false
    @Published var isWidgetVisible: Bool = true
    @Published var launchAtLogin: Bool = false

    // Sync settings
    @Published var syncEnabled: Bool = true
    @Published var autoSyncMinutes: Int = 15
    @Published var disabledEventKitCalendarIDs: Set<String> = []
    @Published var icsSubscriptions: [ICSSubscription] = []
    /// Only EventKit events created directly via this widget can be deleted from the widget.
    @Published var createdEventIDs: Set<String> = []

    // Auto-update settings (GitHub Releases)
    @Published var githubRepo: String = Bundle.main.infoDictionary?["GODAGitHubRepo"] as? String ?? "phannhatgoda/GODA-Calendar"
    @Published var autoCheckUpdates: Bool = true
    @Published var autoInstallUpdates: Bool = false

    var onWindowStyleChanged: (() -> Void)?
    var onFrameRequested: ((CGSize) -> Void)?
    var onSyncSettingsChanged: (() -> Void)?

    private struct Snapshot: Codable {
        var windowX: Double
        var windowY: Double
        var hasSavedPosition: Bool
        var windowWidth: Double
        var windowHeight: Double
        var selectedPresetId: String
        var backgroundColor: CodableColor
        var textColor: CodableColor
        var secondaryTextColor: CodableColor
        var accentColor: CodableColor
        var lunarColor: CodableColor
        var borderColor: CodableColor
        var backgroundOpacity: Double
        var cornerRadius: Double
        var useBlur: Bool
        var blurStyle: GlassMaterialStyle
        var showBorder: Bool
        var showShadow: Bool
        var fontScale: Double
        var showLunarDates: Bool
        var showCanChi: Bool
        var showHolidays: Bool
        var highlightSpecialLunarDays: Bool
        var showWeekNumbers: Bool
        var startWeekOnMonday: Bool
        var showEventIndicators: Bool
        var showEventPillsWhenLarge: Bool
        var agendaLayout: AgendaLayoutMode
        var showWeekendHighlight: Bool
        var windowLevel: WidgetWindowLevel
        var isLocked: Bool
        var isWidgetVisible: Bool
        var syncEnabled: Bool
        var autoSyncMinutes: Int
        var disabledEventKitCalendarIDs: [String]
        var icsSubscriptions: [ICSSubscription]
        var createdEventIDs: [String]?
        var githubRepo: String?
        var autoCheckUpdates: Bool?
        var autoInstallUpdates: Bool?
    }

    private init() {
        load()
        refreshLaunchAtLoginState()
        setupAutoSave()
    }

    func applyPreset(_ preset: ThemePreset) {
        selectedPresetId = preset.id
        backgroundColor = preset.backgroundColor
        textColor = preset.textColor
        secondaryTextColor = preset.secondaryTextColor
        accentColor = preset.accentColor
        lunarColor = preset.lunarColor
        borderColor = preset.borderColor
        backgroundOpacity = preset.backgroundOpacity
        useBlur = preset.useBlur
        blurStyle = preset.blurStyle
        showBorder = preset.showBorder
        showShadow = preset.showShadow
        save()
        onWindowStyleChanged?()
    }

    func setSizePreset(width: Double, height: Double) {
        windowWidth = max(210, width)
        windowHeight = max(230, height)
        onFrameRequested?(CGSize(width: windowWidth, height: windowHeight))
        save()
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            refreshLaunchAtLoginState()
        } catch {
            launchAtLogin = false
        }
    }

    func refreshLaunchAtLoginState() {
        launchAtLogin = (SMAppService.mainApp.status == .enabled)
    }

    func isCalendarEnabled(id: String) -> Bool {
        !disabledEventKitCalendarIDs.contains(id)
    }

    func setCalendarEnabled(id: String, enabled: Bool) {
        if enabled {
            disabledEventKitCalendarIDs.remove(id)
        } else {
            disabledEventKitCalendarIDs.insert(id)
        }
        save()
        onSyncSettingsChanged?()
    }

    func save() {
        guard !isLoading else { return }
        let snap = Snapshot(
            windowX: windowX,
            windowY: windowY,
            hasSavedPosition: hasSavedPosition,
            windowWidth: windowWidth,
            windowHeight: windowHeight,
            selectedPresetId: selectedPresetId,
            backgroundColor: backgroundColor,
            textColor: textColor,
            secondaryTextColor: secondaryTextColor,
            accentColor: accentColor,
            lunarColor: lunarColor,
            borderColor: borderColor,
            backgroundOpacity: backgroundOpacity,
            cornerRadius: cornerRadius,
            useBlur: useBlur,
            blurStyle: blurStyle,
            showBorder: showBorder,
            showShadow: showShadow,
            fontScale: fontScale,
            showLunarDates: showLunarDates,
            showCanChi: showCanChi,
            showHolidays: showHolidays,
            highlightSpecialLunarDays: highlightSpecialLunarDays,
            showWeekNumbers: showWeekNumbers,
            startWeekOnMonday: startWeekOnMonday,
            showEventIndicators: showEventIndicators,
            showEventPillsWhenLarge: showEventPillsWhenLarge,
            agendaLayout: agendaLayout,
            showWeekendHighlight: showWeekendHighlight,
            windowLevel: windowLevel,
            isLocked: isLocked,
            isWidgetVisible: isWidgetVisible,
            syncEnabled: syncEnabled,
            autoSyncMinutes: autoSyncMinutes,
            disabledEventKitCalendarIDs: Array(disabledEventKitCalendarIDs),
            icsSubscriptions: icsSubscriptions,
            createdEventIDs: Array(createdEventIDs),
            githubRepo: githubRepo,
            autoCheckUpdates: autoCheckUpdates,
            autoInstallUpdates: autoInstallUpdates
        )
        if let data = try? JSONEncoder().encode(snap) {
            defaults.set(data, forKey: key)
        }
    }

    private func load() {
        var migratingFromLegacy = false
        var rawData = defaults.data(forKey: key)
        if rawData == nil,
           let legacyDefaults = UserDefaults(suiteName: legacyDomain),
           let legacyData = legacyDefaults.data(forKey: legacyKey) {
            rawData = legacyData
            migratingFromLegacy = true
        }
        guard let data = rawData,
              let snap = try? JSONDecoder().decode(Snapshot.self, from: data) else {
            return
        }
        isLoading = true
        defer {
            isLoading = false
            if migratingFromLegacy {
                save()
            }
        }

        windowX = snap.windowX
        windowY = snap.windowY
        hasSavedPosition = snap.hasSavedPosition
        windowWidth = max(210, snap.windowWidth)
        windowHeight = max(230, snap.windowHeight)
        if !migratingFromLegacy {
            selectedPresetId = snap.selectedPresetId
            backgroundColor = snap.backgroundColor
            textColor = snap.textColor
            secondaryTextColor = snap.secondaryTextColor
            accentColor = snap.accentColor
            lunarColor = snap.lunarColor
            borderColor = snap.borderColor
            backgroundOpacity = snap.backgroundOpacity
            cornerRadius = snap.cornerRadius
            useBlur = snap.useBlur
            blurStyle = snap.blurStyle
            showBorder = snap.showBorder
            showShadow = snap.showShadow
        }
        fontScale = snap.fontScale
        showLunarDates = snap.showLunarDates
        showCanChi = snap.showCanChi
        showHolidays = snap.showHolidays
        highlightSpecialLunarDays = snap.highlightSpecialLunarDays
        showWeekNumbers = snap.showWeekNumbers
        startWeekOnMonday = snap.startWeekOnMonday
        showEventIndicators = snap.showEventIndicators
        showEventPillsWhenLarge = snap.showEventPillsWhenLarge
        agendaLayout = snap.agendaLayout
        showWeekendHighlight = snap.showWeekendHighlight
        windowLevel = snap.windowLevel
        isLocked = snap.isLocked
        isWidgetVisible = snap.isWidgetVisible
        syncEnabled = snap.syncEnabled
        autoSyncMinutes = snap.autoSyncMinutes
        disabledEventKitCalendarIDs = Set(snap.disabledEventKitCalendarIDs)
        icsSubscriptions = snap.icsSubscriptions
        createdEventIDs = Set(snap.createdEventIDs ?? [])
        if let repo = snap.githubRepo, !repo.trimmingCharacters(in: .whitespaces).isEmpty {
            githubRepo = repo
        }
        autoCheckUpdates = snap.autoCheckUpdates ?? true
        autoInstallUpdates = snap.autoInstallUpdates ?? false
    }

    private func setupAutoSave() {
        objectWillChange
            .debounce(for: .milliseconds(150), scheduler: RunLoop.main)
            .sink { [weak self] _ in
                self?.save()
            }
            .store(in: &cancellables)
    }
}

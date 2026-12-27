import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    private let settings = SettingsStore.shared
    private let syncManager = CalendarSyncManager.shared
    private let updateManager = UpdateManager.shared
    private let widgetUIState = WidgetViewState()
    private let settingsFormState = SettingsFormState()
    private var widgetWindow: WidgetWindow!
    private var settingsWindow: NSWindow?
    private var statusItem: NSStatusItem!
    private var visibilityMenuItem: NSMenuItem?
    private var todayMenuItem: NSMenuItem?
    private var lockMenuItem: NSMenuItem?
    private var updateMenuItem: NSMenuItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        setupMainMenu()
        setupWidgetWindow()
        setupStatusBarItem()

        settings.onWindowStyleChanged = { [weak self] in
            self?.refreshWindowStyleAndPosition()
        }
        settings.onFrameRequested = { [weak self] size in
            self?.widgetWindow.applyRequestedSize(size)
        }

        if settings.isWidgetVisible {
            widgetWindow.orderFrontRegardless()
        }

        // Request calendar access politely on first launch if undecided
        if syncManager.authorizationStatus == .notDetermined {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
                self?.syncManager.requestCalendarAccess()
            }
        } else if syncManager.hasFullAccess {
            Task { await syncManager.syncAll(forceICSFetch: true) }
        }

        // Silent background update check against GitHub Releases
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) { [weak self] in
            self?.updateManager.checkSilentlyIfDue()
        }
    }

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        // App menu
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Cài đặt...", action: #selector(openSettings), keyEquivalent: ",")
        appMenu.addItem(withTitle: "Kiểm tra cập nhật...", action: #selector(checkUpdates), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Thoát GODA Calendar", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        // Edit menu (enables Cmd+V / Cmd+C / Cmd+X / Cmd+A / Cmd+Z in all TextFields)
        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "Sửa")
        editMenu.addItem(withTitle: "Hoàn tác", action: Selector(("undo:")), keyEquivalent: "z")
        let redoItem = NSMenuItem(title: "Làm lại", action: Selector(("redo:")), keyEquivalent: "z")
        redoItem.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(redoItem)
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cắt", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Sao chép", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Dán", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Xoá", action: #selector(NSText.delete(_:)), keyEquivalent: "")
        editMenu.addItem(withTitle: "Chọn tất cả", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        // Window menu (Cmd+W to close Settings window)
        let windowMenuItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Cửa sổ")
        windowMenu.addItem(withTitle: "Đóng cửa sổ", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenuItem.submenu = windowMenu
        mainMenu.addItem(windowMenuItem)

        NSApp.mainMenu = mainMenu
    }

    private func setupWidgetWindow() {
        let rootView = CalendarWidgetView(
            settings: settings,
            syncManager: syncManager,
            updateManager: updateManager,
            uiState: widgetUIState,
            openSettingsAction: { [weak self] in
                self?.openSettings()
            }
        )
        let hostingView = DraggableHostingView(rootView: rootView)
        hostingView.canMoveWindow = { [weak self] in
            !(self?.settings.isLocked ?? true)
        }
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor

        widgetWindow = WidgetWindow(settings: settings, uiState: widgetUIState, contentView: hostingView)
        widgetWindow.delegate = self
    }

    private func refreshWindowStyleAndPosition() {
        widgetWindow.applyBehaviorAndAppearance()
        if settings.hasSavedPosition {
            let targetOrigin = NSPoint(x: settings.windowX, y: settings.windowY)
            if abs(widgetWindow.frame.origin.x - targetOrigin.x) > 1 ||
               abs(widgetWindow.frame.origin.y - targetOrigin.y) > 1 {
                widgetWindow.setFrameOrigin(targetOrigin)
            }
        }
        updateMenuStates()
    }

    private func formatTodayMenuTitle(_ date: Date = Date()) -> String {
        let cal = Calendar.current
        let weekday = cal.component(.weekday, from: date)
        let weekdayLabel: String
        switch weekday {
        case 1: weekdayLabel = "CN"
        case 2: weekdayLabel = "T2"
        case 3: weekdayLabel = "T3"
        case 4: weekdayLabel = "T4"
        case 5: weekdayLabel = "T5"
        case 6: weekdayLabel = "T6"
        case 7: weekdayLabel = "T7"
        default: weekdayLabel = ""
        }
        let day = cal.component(.day, from: date)
        let month = cal.component(.month, from: date)
        let year = cal.component(.year, from: date)
        let dateStr = String(format: "%02d/%02d/%04d", day, month, year)
        return "Hôm nay, \(weekdayLabel), \(dateStr)"
    }

    private func makeMenuBarCalendarIcon(day: Int) -> NSImage {
        let size = NSSize(width: 22, height: 18)
        let image = NSImage(size: size, flipped: false) { rect in
            NSColor.black.set()

            // Outer rounded calendar frame (slightly inset to keep stroke crisp on 2x Retina)
            let frameRect = NSRect(x: 1.0, y: 1.0, width: rect.width - 2.0, height: rect.height - 2.5)
            let radius: CGFloat = 3.5
            let framePath = NSBezierPath(roundedRect: frameRect, xRadius: radius, yRadius: radius)
            framePath.lineWidth = 1.6
            framePath.stroke()

            // Solid top header band (clipped to the rounded outer frame)
            NSGraphicsContext.saveGraphicsState()
            framePath.addClip()
            let headerHeight: CGFloat = 4.5
            let headerRect = NSRect(
                x: frameRect.minX,
                y: frameRect.maxY - headerHeight,
                width: frameRect.width,
                height: headerHeight
            )
            NSColor.black.setFill()
            NSBezierPath(rect: headerRect).fill()
            NSGraphicsContext.restoreGraphicsState()

            // Day number centered cleanly in the body below the header
            let text = "\(day)" as NSString
            let fontSize: CGFloat = day >= 10 ? 9.8 : 10.6
            let font = NSFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .bold)
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: NSColor.black,
            ]
            let textSize = text.size(withAttributes: attrs)
            let bodyRect = NSRect(
                x: frameRect.minX,
                y: frameRect.minY,
                width: frameRect.width,
                height: frameRect.height - headerHeight
            )
            let drawOrigin = NSPoint(
                x: bodyRect.midX - textSize.width / 2.0,
                y: bodyRect.midY - textSize.height / 2.0 - 0.1
            )
            text.draw(at: drawOrigin, withAttributes: attrs)

            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "GODA Calendar — ngày \(day)"
        return image
    }

    private func refreshDayIndicators() {
        let now = Date()
        let day = Calendar.current.component(.day, from: now)
        let title = formatTodayMenuTitle(now)
        if let button = statusItem?.button {
            button.image = makeMenuBarCalendarIcon(day: day)
            button.title = ""
            button.toolTip = "GODA Calendar — \(title)"
        }
        todayMenuItem?.title = title
        LockScreenManager.shared.writeScreenSaverSnapshot(events: syncManager.events, date: now)
    }

    private func setupStatusBarItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        let menu = NSMenu()
        menu.delegate = self
        let todayItem = NSMenuItem(title: formatTodayMenuTitle(), action: #selector(jumpToToday), keyEquivalent: "t")
        todayItem.target = self
        menu.addItem(todayItem)
        todayMenuItem = todayItem

        let toggleItem = NSMenuItem(title: "Ẩn widget", action: #selector(toggleWidgetVisibility), keyEquivalent: "h")
        toggleItem.target = self
        menu.addItem(toggleItem)
        visibilityMenuItem = toggleItem

        let lockItem = NSMenuItem(title: "Khoá vị trí & kích thước", action: #selector(toggleLock), keyEquivalent: "l")
        lockItem.target = self
        menu.addItem(lockItem)
        lockMenuItem = lockItem

        menu.addItem(.separator())

        let syncItem = NSMenuItem(title: "Đồng bộ lịch ngay", action: #selector(syncNow), keyEquivalent: "r")
        syncItem.target = self
        menu.addItem(syncItem)

        let settingsItem = NSMenuItem(title: "Cài đặt...", action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        let resetPosItem = NSMenuItem(title: "Đưa widget về giữa trên", action: #selector(resetPosition), keyEquivalent: "")
        resetPosItem.target = self
        menu.addItem(resetPosItem)

        menu.addItem(.separator())

        let openCalendarItem = NSMenuItem(title: "Mở ứng dụng Lịch macOS", action: #selector(openCalendarApp), keyEquivalent: "")
        openCalendarItem.target = self
        menu.addItem(openCalendarItem)

        menu.addItem(.separator())

        let updateItem = NSMenuItem(title: "Kiểm tra cập nhật...", action: #selector(checkUpdates), keyEquivalent: "")
        updateItem.target = self
        menu.addItem(updateItem)
        updateMenuItem = updateItem

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Thoát GODA Calendar", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
        refreshDayIndicators()
        updateMenuStates()

        // Update menu bar icon & "Hôm nay, ..." label when day changes or Mac wakes up
        NotificationCenter.default.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.refreshDayIndicators()
            }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.refreshDayIndicators()
            }
        }
    }

    private func updateMenuStates() {
        todayMenuItem?.title = formatTodayMenuTitle()
        visibilityMenuItem?.title = settings.isWidgetVisible ? "Ẩn widget" : "Hiện widget"
        lockMenuItem?.state = settings.isLocked ? .on : .off
        if let ver = updateManager.availableVersion {
            updateMenuItem?.title = "Cập nhật GODA Calendar v\(ver)..."
        } else {
            updateMenuItem?.title = "Kiểm tra cập nhật..."
        }
    }

    @objc func checkUpdates() {
        if updateManager.hasUpdateAvailable {
            updateManager.promptUpdateAlert()
        } else {
            updateManager.checkForUpdates(userInitiated: true)
        }
    }

    @objc func jumpToToday() {
        let now = Calendar.current.startOfDay(for: Date())
        widgetUIState.todayAnchor = now
        widgetUIState.displayedMonth = now
        widgetUIState.selectedDate = now
        syncManager.updateVisibleMonth(now)
        if !settings.isWidgetVisible {
            settings.isWidgetVisible = true
            widgetWindow.orderFrontRegardless()
            updateMenuStates()
        }
    }

    @objc func toggleWidgetVisibility() {
        settings.isWidgetVisible.toggle()
        if settings.isWidgetVisible {
            widgetWindow.orderFrontRegardless()
        } else {
            widgetWindow.orderOut(nil)
        }
        updateMenuStates()
    }

    @objc func toggleLock() {
        settings.isLocked.toggle()
        widgetWindow.applyBehaviorAndAppearance()
        updateMenuStates()
    }

    @objc func syncNow() {
        Task {
            await syncManager.syncAll(forceICSFetch: true)
        }
    }

    @objc func openSettings() {
        if let existing = settingsWindow {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let view = SettingsView(
            settings: settings,
            syncManager: syncManager,
            updateManager: updateManager,
            form: settingsFormState
        )
        let hosting = NSHostingController(rootView: view)
        let win = NSWindow(contentViewController: hosting)
        win.title = "Cài đặt GODA Calendar"
        win.styleMask = [.titled, .closable, .miniaturizable]
        win.isReleasedWhenClosed = false
        win.center()
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow = win
    }

    @objc func resetPosition() {
        if let main = NSScreen.main?.visibleFrame {
            settings.windowX = Double(main.midX - widgetWindow.frame.width / 2)
            settings.windowY = Double(main.maxY - widgetWindow.frame.height - 28)
            settings.hasSavedPosition = true
            widgetWindow.setFrameOrigin(NSPoint(x: settings.windowX, y: settings.windowY))
            widgetWindow.orderFrontRegardless()
            settings.isWidgetVisible = true
            settings.save()
            updateMenuStates()
        }
    }

    @objc func openCalendarApp() {
        syncManager.openAppleCalendarApp()
    }

    @objc func quitApp() {
        settings.save()
        NSApp.terminate(nil)
    }

    // MARK: - NSMenuDelegate
    func menuWillOpen(_ menu: NSMenu) {
        refreshDayIndicators()
        updateMenuStates()
    }

    // MARK: - NSWindowDelegate
    func windowDidMove(_ notification: Notification) {
        widgetWindow.persistCurrentFrame()
    }

    func windowDidResize(_ notification: Notification) {
        widgetWindow.persistCurrentFrame()
    }

    func windowDidEndLiveResize(_ notification: Notification) {
        widgetWindow.persistCurrentFrame()
    }
}

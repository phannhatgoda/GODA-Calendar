import AppKit
import SwiftUI

final class DraggableHostingView<Content: View>: NSHostingView<Content> {
    var canMoveWindow: () -> Bool = { true }

    override var mouseDownCanMoveWindow: Bool {
        canMoveWindow()
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }
}

final class DraggableVisualEffectView: NSVisualEffectView {
    override var mouseDownCanMoveWindow: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }
}

final class WidgetWindow: NSWindow {
    private let settings: SettingsStore
    private let uiState: WidgetViewState
    private var isApplyingFrame = false

    // Manual drag tracking so dragging works smoothly from anywhere outside the day grid
    // (or with Option/Command held anywhere), while dragging across day cells selects a
    // multi-day event range just like Google Calendar.
    private var trackingPotentialDrag = false
    private var didStartWindowDrag = false
    private var trackingDateRangeSelection = false
    private var didDragDateRange = false
    private var rangeAnchorDate: Date?
    private var isResizingEdge = false
    private var dragStartMouseScreen: NSPoint = .zero
    private var dragStartWindowOrigin: NSPoint = .zero
    private let resizeEdgeInset: CGFloat = 9.0
    private let dragThreshold: CGFloat = 4.5

    init(settings: SettingsStore, uiState: WidgetViewState, contentView: NSView) {
        self.settings = settings
        self.uiState = uiState
        let initialSize = NSSize(width: settings.windowWidth, height: settings.windowHeight)
        let screenFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let origin: NSPoint
        if settings.hasSavedPosition {
            origin = NSPoint(x: settings.windowX, y: settings.windowY)
        } else {
            // Default near top-center like the user's screenshot
            origin = NSPoint(
                x: screenFrame.midX - initialSize.width / 2,
                y: screenFrame.maxY - initialSize.height - 28
            )
        }
        let rect = NSRect(origin: origin, size: initialSize)

        super.init(
            contentRect: rect,
            styleMask: settings.isLocked ? [.borderless] : [.borderless, .resizable],
            backing: .buffered,
            defer: false
        )

        self.isOpaque = false
        self.backgroundColor = .clear
        self.minSize = NSSize(width: 210, height: 225)
        self.maxSize = NSSize(width: 1400, height: 1100)
        self.hasShadow = settings.showShadow
        self.isReleasedWhenClosed = false
        self.titleVisibility = .hidden
        self.titlebarAppearsTransparent = true
        self.isMovableByWindowBackground = !settings.isLocked
        self.acceptsMouseMovedEvents = true
        self.contentView = contentView
        self.contentView?.wantsLayer = true
        self.contentView?.layer?.backgroundColor = NSColor.clear.cgColor

        applyBehaviorAndAppearance()
        clampToVisibleScreensIfNeeded()
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            if attachedSheet == nil {
                let loc = event.locationInWindow
                let inResizeEdge = !settings.isLocked && (
                    loc.x <= resizeEdgeInset ||
                    loc.x >= frame.width - resizeEdgeInset ||
                    loc.y <= resizeEdgeInset ||
                    loc.y >= frame.height - resizeEdgeInset
                )
                let holdingMoveModifier = event.modifierFlags.contains(.option) || event.modifierFlags.contains(.command)
                let hitDayDate = holdingMoveModifier ? nil : uiState.date(atAppKitPoint: loc, windowHeight: frame.height)

                if inResizeEdge {
                    isResizingEdge = true
                    trackingPotentialDrag = false
                    didStartWindowDrag = false
                    trackingDateRangeSelection = false
                    didDragDateRange = false
                    rangeAnchorDate = nil
                } else if let dayDate = hitDayDate {
                    isResizingEdge = false
                    trackingPotentialDrag = false
                    didStartWindowDrag = false
                    trackingDateRangeSelection = true
                    didDragDateRange = false
                    rangeAnchorDate = dayDate
                    dragStartMouseScreen = NSEvent.mouseLocation
                } else if !settings.isLocked {
                    isResizingEdge = false
                    trackingDateRangeSelection = false
                    didDragDateRange = false
                    rangeAnchorDate = nil
                    trackingPotentialDrag = true
                    didStartWindowDrag = false
                    dragStartMouseScreen = NSEvent.mouseLocation
                    dragStartWindowOrigin = frame.origin
                } else {
                    isResizingEdge = false
                    trackingPotentialDrag = false
                    didStartWindowDrag = false
                    trackingDateRangeSelection = false
                    didDragDateRange = false
                    rangeAnchorDate = nil
                }
            } else {
                isResizingEdge = false
                trackingPotentialDrag = false
                didStartWindowDrag = false
                trackingDateRangeSelection = false
                didDragDateRange = false
                rangeAnchorDate = nil
            }
            super.sendEvent(event)

        case .leftMouseDragged:
            if trackingDateRangeSelection, let anchor = rangeAnchorDate {
                let currentMouse = NSEvent.mouseLocation
                let dist = hypot(currentMouse.x - dragStartMouseScreen.x, currentMouse.y - dragStartMouseScreen.y)
                let hovered = uiState.date(atAppKitPoint: event.locationInWindow, windowHeight: frame.height)
                if !didDragDateRange && (dist >= dragThreshold || (hovered != nil && hovered != anchor)) {
                    didDragDateRange = true
                    uiState.dragSelectionStart = anchor
                    uiState.dragSelectionEnd = hovered ?? anchor
                } else if didDragDateRange, let hovered = hovered {
                    if uiState.dragSelectionEnd != hovered {
                        uiState.dragSelectionEnd = hovered
                    }
                }
                if didDragDateRange {
                    return
                }
            } else if trackingPotentialDrag && !isResizingEdge && !settings.isLocked {
                let currentMouse = NSEvent.mouseLocation
                let dx = currentMouse.x - dragStartMouseScreen.x
                let dy = currentMouse.y - dragStartMouseScreen.y
                if !didStartWindowDrag && hypot(dx, dy) >= dragThreshold {
                    didStartWindowDrag = true
                }
                if didStartWindowDrag {
                    let newOrigin = NSPoint(
                        x: dragStartWindowOrigin.x + dx,
                        y: dragStartWindowOrigin.y + dy
                    )
                    setFrameOrigin(newOrigin)
                    return
                }
            }
            super.sendEvent(event)

        case .leftMouseUp:
            let wasDraggingWindow = didStartWindowDrag
            let wasDraggingRange = didDragDateRange
            let start = uiState.dragSelectionStart ?? rangeAnchorDate
            let end = uiState.dragSelectionEnd ?? rangeAnchorDate

            trackingPotentialDrag = false
            didStartWindowDrag = false
            trackingDateRangeSelection = false
            didDragDateRange = false
            rangeAnchorDate = nil
            isResizingEdge = false

            if wasDraggingRange {
                uiState.dragSelectionStart = nil
                uiState.dragSelectionEnd = nil
                if let s = start, let e = end {
                    let lo = min(s, e)
                    let hi = max(s, e)
                    uiState.selectedDate = lo
                    if !Calendar.current.isDate(lo, inSameDayAs: hi) {
                        uiState.openQuickAdd(startDate: lo, endDate: hi, defaultAllDay: true)
                    }
                }
                return
            }
            if wasDraggingWindow {
                persistCurrentFrame()
                return
            }
            super.sendEvent(event)

        default:
            super.sendEvent(event)
        }
    }

    func applyBehaviorAndAppearance() {
        isMovableByWindowBackground = !settings.isLocked
        hasShadow = settings.showShadow

        var mask: NSWindow.StyleMask = [.borderless]
        if !settings.isLocked {
            mask.insert(.resizable)
        }
        if styleMask != mask {
            let currentFrame = frame
            styleMask = mask
            setFrame(currentFrame, display: false)
        }

        switch settings.windowLevel {
        case .desktop:
            let desktopLevel = Int(CGWindowLevelForKey(.desktopIconWindow)) + 1
            level = NSWindow.Level(rawValue: desktopLevel)
            collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        case .normal:
            level = .normal
            collectionBehavior = [.moveToActiveSpace, .managed]
        case .floating:
            level = .floating
            collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        }

        if settings.useBlur {
            appearance = settings.blurStyle.forcedAppearance
        } else {
            appearance = nil
        }

        invalidateShadow()
    }

    func applyRequestedSize(_ size: CGSize) {
        let clampedW = min(max(size.width, minSize.width), maxSize.width)
        let clampedH = min(max(size.height, minSize.height), maxSize.height)
        // Anchor top-left corner while resizing
        let topY = frame.maxY
        let newOrigin = NSPoint(x: frame.minX, y: topY - clampedH)
        let newFrame = NSRect(origin: newOrigin, size: NSSize(width: clampedW, height: clampedH))
        isApplyingFrame = true
        setFrame(newFrame, display: true, animate: true)
        isApplyingFrame = false
        clampToVisibleScreensIfNeeded()
        persistCurrentFrame()
    }

    func persistCurrentFrame() {
        guard !isApplyingFrame else { return }
        settings.windowX = Double(frame.origin.x)
        settings.windowY = Double(frame.origin.y)
        settings.windowWidth = Double(frame.size.width)
        settings.windowHeight = Double(frame.size.height)
        settings.hasSavedPosition = true
        settings.save()
    }

    func clampToVisibleScreensIfNeeded() {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return }
        let intersectsAny = screens.contains { $0.visibleFrame.intersects(frame.insetBy(dx: 20, dy: 20)) }
        if !intersectsAny, let main = NSScreen.main?.visibleFrame {
            let newX = main.midX - frame.width / 2
            let newY = main.maxY - frame.height - 28
            setFrameOrigin(NSPoint(x: newX, y: newY))
        }
    }
}

@available(macOS 26.0, *)
final class DraggableGlassEffectView: NSGlassEffectView {
    override var mouseDownCanMoveWindow: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }
}

struct VisualEffectBackground: NSViewRepresentable {
    var style: GlassMaterialStyle
    var cornerRadius: CGFloat
    var isEnabled: Bool
    var tintColor: NSColor?
    var tintOpacity: Double

    func makeNSView(context: Context) -> NSView {
        if #available(macOS 26.0, *), style.isLiquidGlass {
            let glass = DraggableGlassEffectView()
            glass.cornerRadius = cornerRadius
            glass.style = (style == .liquidGlassClear) ? .clear : .regular
            glass.tintColor = resolvedTint
            glass.appearance = style.forcedAppearance
            glass.isHidden = !isEnabled
            if #available(macOS 27.0, *) {
                glass.effectIsInteractive = false
            }
            return glass
        }

        let view = DraggableVisualEffectView()
        view.state = .active
        view.blendingMode = .behindWindow
        view.material = style.nsMaterial
        view.wantsLayer = true
        view.layer?.cornerRadius = cornerRadius
        view.layer?.masksToBounds = true
        if #available(macOS 10.15, *) {
            view.layer?.cornerCurve = .continuous
        }
        view.appearance = style.forcedAppearance
        view.isHidden = !isEnabled
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        if #available(macOS 26.0, *), let glass = nsView as? DraggableGlassEffectView {
            glass.cornerRadius = cornerRadius
            glass.style = (style == .liquidGlassClear) ? .clear : .regular
            glass.tintColor = resolvedTint
            glass.appearance = style.forcedAppearance
            glass.isHidden = !isEnabled
            return
        }
        if let vfx = nsView as? NSVisualEffectView {
            vfx.material = style.nsMaterial
            vfx.blendingMode = .behindWindow
            vfx.state = .active
            vfx.appearance = style.forcedAppearance
            vfx.layer?.cornerRadius = cornerRadius
            vfx.layer?.masksToBounds = true
            vfx.isHidden = !isEnabled
        }
    }

    private var resolvedTint: NSColor? {
        guard tintOpacity > 0.02, let color = tintColor else { return nil }
        return color.withAlphaComponent(CGFloat(min(max(tintOpacity, 0), 1)))
    }
}

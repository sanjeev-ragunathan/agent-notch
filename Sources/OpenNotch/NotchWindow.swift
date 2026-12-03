import AppKit
import SwiftUI

/// Borderless, transparent panel pinned to the top of the screen around the notch.
/// Clicks pass through everywhere except the island itself.
final class NotchPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Which displays show the notch. By default only the main one: the built-in display with
/// the notch, or (on Macs without one, or with the lid closed) the display with the menu bar.
/// Settings can switch any connected display on or off; those choices are kept per display.
@MainActor
enum Displays {
    static var main: NSScreen? {
        NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.screens.first
    }

    static func isMain(_ s: NSScreen) -> Bool { main?.stableKey == s.stableKey }

    static func isOn(_ s: NSScreen, _ settings: AppSettings) -> Bool {
        if let choice = settings.displayChoices[s.stableKey] { return choice }
        guard isMain(s) else { return false }
        return s.safeAreaInsets.top > 0 || settings.externalDisplays
    }

    static func shown(_ settings: AppSettings) -> [NSScreen] { NSScreen.screens.filter { isOn($0, settings) } }
}

/// One bar on each display that's switched on. The panel opens on one display at a time.
@MainActor
final class NotchWindowController {
    private let store: SessionStore
    private let settings: AppSettings
    private var windows: [NotchScreenWindow] = []

    init(store: SessionStore, settings: AppSettings) {
        self.store = store
        self.settings = settings
        store.pickDisplay = { [weak self] in self?.displayToOpen() }
    }

    /// Brings the bars in line with Settings and the connected displays. A bar whose display,
    /// edge and look haven't changed is left alone, so changing a setting doesn't make every
    /// bar vanish and come back. `rebuild` starts them all fresh (Reset position).
    func show(rebuild: Bool = false) {
        var next: [NotchScreenWindow] = []
        for screen in Displays.shown(settings) {
            let sig = NotchScreenWindow.signature(screen, settings)
            if !rebuild, let w = windows.first(where: { $0.display == screen.stableKey }), w.signature == sig {
                next.append(w)
                continue
            }
            let w = NotchScreenWindow(screen: screen, store: store, settings: settings)
            w.show()
            next.append(w)
        }
        for w in windows where !next.contains(where: { $0 === w }) { w.close() }
        windows = next
        // The display the panel was open on is gone: close it.
        if store.isOpen, let d = store.openDisplay, !windows.contains(where: { $0.display == d }) {
            store.setOpen(false)
        }
    }

    /// Stay visible while switching Spaces: move the bars in place, no rebuild.
    func applySpaces() { windows.forEach { $0.applySpaces() } }

    /// The menu or the shortcut opens the panel on the display the mouse is on, else the main one.
    private func displayToOpen() -> String? {
        let keys = windows.map(\.display)
        let mouse = NSEvent.mouseLocation
        if let s = NSScreen.screens.first(where: { $0.frame.contains(mouse) }), keys.contains(s.stableKey) { return s.stableKey }
        if let m = Displays.main?.stableKey, keys.contains(m) { return m }
        return keys.first
    }
}

/// The bar and panel on one display.
@MainActor
final class NotchScreenWindow {
    private let store: SessionStore
    private let settings: AppSettings
    private var panel: NotchPanel?
    private var placement: Placement?
    private var islandRect: CGRect = .zero // in the panel's SwiftUI (top-left) coordinates
    private var monitors: [Any] = []
    private var hoverWork: DispatchWorkItem?
    private let size = NSSize(width: 820, height: 720)

    private let screen: NSScreen
    let display: String

    /// What the bar was built from; a different signature needs a new window.
    let signature: String

    /// Everything that changes where the bar sits or how it's shaped on this display.
    static func signature(_ screen: NSScreen, _ settings: AppSettings) -> String {
        let notched = screen.safeAreaInsets.top > 0
        return [screen.stableKey, "\(screen.frame)", "\(screen.visibleFrame)", "\(screen.safeAreaInsets.top)",
                settings.position.rawValue, notched ? "notch" : settings.noNotchStyle.rawValue].joined(separator: "|")
    }

    init(screen: NSScreen, store: SessionStore, settings: AppSettings) {
        self.screen = screen
        self.display = screen.stableKey
        self.signature = Self.signature(screen, settings)
        self.store = store
        self.settings = settings
    }

    /// Open on this display.
    private var openHere: Bool { store.isOpen && store.openDisplay == display }

    func close() {
        monitors.forEach { NSEvent.removeMonitor($0) }
        monitors = []
        hoverWork?.cancel()
        if let p = panel {
            NotchSpace.shared.detach(p)
            p.orderOut(nil)
        }
        panel = nil
    }

    func applySpaces() {
        guard let p = panel else { return }
        if settings.stayOnSpaces { NotchSpace.shared.attach(p) } else { NotchSpace.shared.detach(p) }
    }

    func show() {
        close()
        let edge = settings.position
        let geo = NotchGeometry.of(screen, noNotch: settings.noNotchStyle, edge: edge)
        // The window runs the whole length of the edge, so the bar can be dragged anywhere on it.
        // Bottom sits on the screen's very bottom edge, like the notch on the top edge (it shows
        // above the Dock if the Dock is there). The sides stay clear of a side Dock (visibleFrame).
        let vis = screen.visibleFrame
        let frame: NSRect
        switch edge {
        case .top: frame = NSRect(x: screen.frame.minX, y: screen.frame.maxY - self.size.height, width: screen.frame.width, height: self.size.height)
        case .bottom: frame = NSRect(x: screen.frame.minX, y: screen.frame.minY, width: screen.frame.width, height: self.size.height)
        case .left: frame = NSRect(x: vis.minX, y: vis.minY, width: self.size.width, height: vis.height)
        case .right: frame = NSRect(x: vis.maxX - self.size.width, y: vis.minY, width: self.size.width, height: vis.height)
        }
        let size = frame.size

        // On a notched top edge the default spot is around the camera; away from it the bar
        // stands on its own, shaped like the one drawn on Macs without a notch.
        var notchCenter: CGFloat?
        var freeGeo = geo
        if edge == .top, geo.hasNotch, screen.safeAreaInsets.top > 0 {
            if let l = screen.auxiliaryTopLeftArea {
                // auxiliary areas are relative to the screen; the panel frame is global
                let isGlobal = screen.frame.contains(CGPoint(x: l.midX, y: l.midY))
                notchCenter = (isGlobal ? l.maxX - screen.frame.minX : l.maxX) + geo.notchWidth / 2
            } else {
                notchCenter = screen.frame.width / 2
            }
            freeGeo = NotchGeometry(hasNotch: true, notchWidth: NotchGeometry.edgeGap, barHeight: geo.barHeight, topOffset: 0, edge: .top)
        }
        let display = self.display
        let placement = Placement(notchGeo: notchCenter != nil ? geo : nil, notchCenter: notchCenter, freeGeo: freeGeo,
                                  length: edge.vertical ? size.height : size.width,
                                  saved: settings.savedPlacement(edge, display: display))
        placement.onDragEnd = { [weak self] value in
            self?.settings.savePlacement(value, edge: edge, display: display)
        }
        self.placement = placement

        let p = NotchPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        p.isMovable = false
        p.hidesOnDeactivate = false
        p.ignoresMouseEvents = true
        p.acceptsMouseMovedEvents = true

        let root = VStack(spacing: 0) {
            IslandView(store: store, settings: settings, placement: placement, display: display, onRect: { [weak self] rect in
                guard let self else { return }
                self.islandRect = rect
                if !self.openHere { placement.barLength = edge.vertical ? rect.height : rect.width }
            })
            Spacer(minLength: 0)
        }
        .frame(width: size.width, height: size.height, alignment: .top)

        let host = FirstClickHostingView(rootView: root)
        host.frame = NSRect(origin: .zero, size: size)
        p.contentView = host
        p.orderFrontRegardless()
        if settings.stayOnSpaces { NotchSpace.shared.attach(p) }
        panel = p
        installMonitors()
    }

    private func screenRect() -> CGRect {
        guard let p = panel else { return .zero }
        let r = islandRect
        return CGRect(x: p.frame.minX + r.minX, y: p.frame.maxY - r.maxY, width: r.width, height: r.height)
            .insetBy(dx: -12, dy: -2)
    }

    private func installMonitors() {
        monitors.forEach { NSEvent.removeMonitor($0) }
        monitors = []
        let moved: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        if let g = NSEvent.addGlobalMonitorForEvents(matching: moved, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.mouseMoved() }
        }) { monitors.append(g) }
        if let l = NSEvent.addLocalMonitorForEvents(matching: moved, handler: { [weak self] e in
            MainActor.assumeIsolated { self?.mouseMoved() }
            return e
        }) { monitors.append(l) }
        if let c = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.clickedElsewhere() }
        }) { monitors.append(c) }
    }

    private func mouseMoved() {
        guard let p = panel else { return }
        if placement?.dragging == true { hoverWork?.cancel(); return } // a drag in progress keeps the mouse
        let inside = screenRect().contains(NSEvent.mouseLocation)
        if p.ignoresMouseEvents == inside { p.ignoresMouseEvents = !inside }
        guard settings.openOn == .hover else { return }
        hoverWork?.cancel()
        let open = inside
        guard open != openHere else { return }
        // Leaving this bar only closes the panel if it's open here.
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                guard self.screenRect().contains(NSEvent.mouseLocation) == open, open != self.openHere else { return }
                self.store.setOpen(open, on: self.display)
            }
        }
        hoverWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (open ? 0.15 : 0.4), execute: work)
    }

    private func clickedElsewhere() {
        if openHere && !screenRect().contains(NSEvent.mouseLocation) { store.setOpen(false) }
    }
}

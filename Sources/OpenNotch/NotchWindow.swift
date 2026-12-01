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

@MainActor
final class NotchWindowController {
    private let store: SessionStore
    private let settings: AppSettings
    private var panel: NotchPanel?
    private var islandRect: CGRect = .zero // in the panel's SwiftUI (top-left) coordinates
    private var monitors: [Any] = []
    private var hoverWork: DispatchWorkItem?
    private let size = NSSize(width: 820, height: 720)

    init(store: SessionStore, settings: AppSettings) {
        self.store = store
        self.settings = settings
    }

    private func targetScreen() -> NSScreen? {
        if let notched = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) { return notched }
        return settings.externalDisplays ? (NSScreen.main ?? NSScreen.screens.first) : nil
    }

    func show() {
        if let old = panel { NotchSpace.shared.detach(old) }
        panel?.orderOut(nil)
        panel = nil
        guard let screen = targetScreen() else { return }
        let edge = settings.position
        let geo = NotchGeometry.of(screen, noNotch: settings.noNotchStyle, edge: edge)
        let centerX: CGFloat = {
            if geo.hasNotch, let l = screen.auxiliaryTopLeftArea {
                // auxiliary areas are relative to the screen; the panel frame is global
                let isGlobal = screen.frame.contains(CGPoint(x: l.midX, y: l.midY))
                let x = isGlobal ? l.maxX : screen.frame.minX + l.maxX
                return x + geo.notchWidth / 2
            }
            return screen.frame.midX
        }()
        // Bottom sits on the screen's very bottom edge, like the notch on the top edge (it shows
        // above the Dock if the Dock is there). The sides stay clear of a side Dock (visibleFrame).
        let vis = screen.visibleFrame
        let size = NSSize(width: self.size.width, height: edge.vertical ? min(self.size.height, vis.height) : self.size.height)
        let frame: NSRect
        switch edge {
        case .top: frame = NSRect(x: centerX - size.width / 2, y: screen.frame.maxY - size.height, width: size.width, height: size.height)
        case .bottom: frame = NSRect(x: screen.frame.midX - size.width / 2, y: screen.frame.minY, width: size.width, height: size.height)
        case .left: frame = NSRect(x: vis.minX, y: vis.midY - size.height / 2, width: size.width, height: size.height)
        case .right: frame = NSRect(x: vis.maxX - size.width, y: vis.midY - size.height / 2, width: size.width, height: size.height)
        }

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
            IslandView(store: store, settings: settings, geo: geo, onRect: { [weak self] rect in self?.islandRect = rect })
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
        let inside = screenRect().contains(NSEvent.mouseLocation)
        if p.ignoresMouseEvents == inside { p.ignoresMouseEvents = !inside }
        guard settings.openOn == .hover else { return }
        hoverWork?.cancel()
        let open = inside
        guard open != store.isOpen else { return }
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.screenRect().contains(NSEvent.mouseLocation) == open { self.store.setOpen(open) }
            }
        }
        hoverWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (open ? 0.15 : 0.4), execute: work)
    }

    private func clickedElsewhere() {
        if store.isOpen && !screenRect().contains(NSEvent.mouseLocation) { store.setOpen(false) }
    }
}

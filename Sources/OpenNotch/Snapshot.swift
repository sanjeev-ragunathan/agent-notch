import SwiftUI
import AppKit

/// `OpenNotch --snapshot <folder>` renders the bar and panel with demo data to PNGs.
/// Used for the README and for checking the design without screen-recording permission.
@MainActor
enum Snapshot {
    static func run(to dir: URL) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        Bit.snapshotMode = true
        let store = SessionStore()
        store.injectDemo()
        let settings = AppSettings.shared
        let geo = NotchGeometry(hasNotch: true, notchWidth: 186, barHeight: 32, topOffset: 0)
        // Background photo: docs/goldengate.jpg (CC BY 2.5, credited in docs/CREDITS.md).
        let photo = NSImage(contentsOf: dir.deletingLastPathComponent().appendingPathComponent("goldengate.jpg"))
        @ViewBuilder func wallpaper() -> some View {
            if let photo {
                GeometryReader { g in
                    let scale = max(g.size.width / photo.size.width, 1)
                    Image(nsImage: photo).resizable().interpolation(.high)
                        .frame(width: photo.size.width * scale, height: photo.size.height * scale)
                        .frame(width: g.size.width, height: g.size.height, alignment: .top)
                        .clipped()
                }
            } else {
                LinearGradient(colors: [Color(hex: 0x4E7A1A), Color(hex: 0x2B4A0E)], startPoint: .top, endPoint: .bottom)
            }
        }

        func shot(_ name: String, width: CGFloat = 760, height: CGFloat, geo: NotchGeometry = geo, menuBar: Bool = false, setup: () -> Void) {
            setup()
            let view = ZStack(alignment: .top) {
                wallpaper()
                if !geo.hasNotch || menuBar { // the menu bar of a Mac without a notch
                    Color.black.opacity(0.35).frame(height: 24).frame(maxHeight: .infinity, alignment: .top)
                }
                IslandView(store: store, settings: settings, geo: geo, snapshot: true)
            }
            .frame(width: width, height: height)
            let r = ImageRenderer(content: view)
            r.scale = 2
            guard let img = r.cgImage else { return }
            let rep = NSBitmapImageRep(cgImage: img)
            try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("\(name).png"))
            print("› \(name).png")
        }

        let saved = (settings.layout, settings.attnMode, settings.left, settings.right)
        shot("bar-closed", height: 80) { store.setOpen(false); store.noteSessionId = nil }
        shot("bar-note", height: 90) { store.setOpen(false); store.noteSessionId = "demo-3" }
        shot("panel-stack", height: 520) { settings.layout = .stack; store.focusId = nil; store.setOpen(true) }
        shot("panel-focus", height: 560) { settings.layout = .stack; store.focusId = "demo-3"; store.setOpen(true) }
        shot("panel-compact", height: 420) { settings.layout = .compact; store.setOpen(true) }
        // Macs without a notch (e.g. MacBook Air M1): a drawn notch (default) or a pill below the menu bar.
        let drawn = NotchGeometry(hasNotch: true, notchWidth: NotchGeometry.drawnNotchWidth, barHeight: 24, topOffset: 0)
        shot("bar-nonotch", height: 80, geo: drawn, menuBar: true) { store.setOpen(false); store.noteSessionId = nil }
        shot("note-nonotch", height: 90, geo: drawn, menuBar: true) { store.setOpen(false); store.noteSessionId = "demo-3" }
        let pill = NotchGeometry(hasNotch: false, notchWidth: 6, barHeight: 30, topOffset: 30)
        // Other edges (Settings → General → Position).
        let bottom = NotchGeometry(hasNotch: true, notchWidth: NotchGeometry.edgeGap, barHeight: 32, topOffset: 0, edge: .bottom)
        shot("edge-bottom", height: 90, geo: bottom) { store.setOpen(false); store.noteSessionId = "demo-3" }
        let left = NotchGeometry(hasNotch: true, notchWidth: NotchGeometry.sideGap, barHeight: 32, topOffset: 0, edge: .left)
        shot("edge-left", width: 520, height: 320, geo: left) { store.setOpen(false); store.noteSessionId = nil }
        shot("edge-left-note", width: 520, height: 320, geo: left) { store.setOpen(false); store.noteSessionId = "demo-3" }
        shot("edge-left-panel", width: 760, height: 640, geo: left) { settings.layout = .stack; store.focusId = nil; store.setOpen(true) }
        let right = NotchGeometry(hasNotch: true, notchWidth: NotchGeometry.sideGap, barHeight: 32, topOffset: 0, edge: .right)
        shot("edge-right", width: 520, height: 320, geo: right) { store.setOpen(false); store.noteSessionId = nil }
        shot("bar-pill", height: 90, geo: pill) { store.setOpen(false); store.noteSessionId = nil }
        shot("panel-pill", height: 560, geo: pill) { settings.layout = .stack; store.focusId = nil; store.setOpen(true) }

        // README banner: title on the left, the real panel on the right.
        settings.layout = .stack; store.focusId = nil; store.setOpen(true)
        let banner = ZStack(alignment: .topLeading) {
            wallpaper()
            LinearGradient(colors: [Color.black.opacity(0.85), Color.black.opacity(0.6), Color.black.opacity(0.1)],
                           startPoint: .leading, endPoint: .trailing)
            HStack(alignment: .top, spacing: 0) {
                VStack(alignment: .leading, spacing: 18) {
                    MascotView(state: .working, size: 92)
                    Text("OpenNotch").font(.system(size: 64, weight: .semibold, design: .serif)).foregroundStyle(.white)
                    Text("Everything Claude Code is doing on your Mac,\nlive around the MacBook notch.")
                        .font(.system(size: 24)).foregroundStyle(Color(hex: 0xE8DDD2)).lineSpacing(4)
                    HStack(spacing: 10) {
                        ForEach(["Free & open source", "macOS 15+", "Nothing leaves your Mac"], id: \.self) { t in
                            Text(t).font(.system(size: 15, weight: .medium)).foregroundStyle(Color(hex: 0xF2C1A6))
                                .padding(.horizontal, 12).padding(.vertical, 6)
                                .background(Capsule().strokeBorder(Color(hex: 0xD97757, opacity: 0.6)))
                        }
                    }
                }
                .padding(.leading, 72).padding(.top, 120)
                Spacer(minLength: 0)
            }
            IslandView(store: store, settings: settings, geo: geo, snapshot: true)
                .frame(width: 600, height: 640)
                .offset(x: 700, y: 0)
        }
        .frame(width: 1280, height: 640)
        .environment(\.colorScheme, .dark)
        let r = ImageRenderer(content: banner)
        r.scale = 2
        if let img = r.cgImage {
            try? NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])?
                .write(to: dir.appendingPathComponent("banner.png"))
            print("› banner.png")
        }
        (settings.layout, settings.attnMode, settings.left, settings.right) = saved
        settingsShots(store: store, settings: settings, dir: dir)
    }

    /// The real Settings window, one PNG per pane (drawn offscreen from the actual views).
    static func settingsShots(store: SessionStore, settings: AppSettings, dir: URL) {
        _ = NSApplication.shared
        BarPreview.backdrop = NSImage(contentsOf: dir.deletingLastPathComponent().appendingPathComponent("goldengate.jpg"))
        NSApp.appearance = NSAppearance(named: .darkAqua)
        for (pane, name) in [(SettingsView.Pane.bar, "settings-bar"), (.panel, "settings-panel"), (.general, "settings-general")] {
            let ui = SettingsUI()
            ui.pane = pane
            let size = NSSize(width: 820, height: 640)
            let w = NSWindow(contentRect: NSRect(origin: NSPoint(x: -4000, y: -4000), size: size),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                             backing: .buffered, defer: false)
            w.title = "Settings"
            w.titlebarAppearsTransparent = true
            w.appearance = NSAppearance(named: .darkAqua)
            w.contentView = NSHostingView(rootView: SettingsView(store: store, settings: settings, ui: ui))
            w.orderFrontRegardless()
            for _ in 0..<6 { RunLoop.main.run(until: Date().addingTimeInterval(0.15)) }
            guard let view = w.contentView?.superview ?? w.contentView,
                  let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("\(name).png"))
            w.orderOut(nil)
            print("› \(name).png")
        }
    }
}

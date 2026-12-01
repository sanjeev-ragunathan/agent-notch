import SwiftUI
import AppKit

/// `AgentNotch --snapshot <folder>` renders the bar and panel with demo data to PNGs.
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

        func shot(_ name: String, width: CGFloat = 760, height: CGFloat, geo: NotchGeometry = geo, setup: () -> Void) {
            setup()
            let view = ZStack(alignment: .top) {
                LinearGradient(colors: [Color(hex: 0x4E7A1A), Color(hex: 0x2B4A0E)], startPoint: .top, endPoint: .bottom)
                if !geo.hasNotch { // the menu bar of a Mac without a notch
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
        // Macs without a notch (e.g. MacBook Air M1): a pill just below the menu bar.
        let pill = NotchGeometry(hasNotch: false, notchWidth: 6, barHeight: 30, topOffset: 30)
        shot("bar-pill", height: 90, geo: pill) { store.setOpen(false); store.noteSessionId = nil }
        shot("panel-pill", height: 560, geo: pill) { settings.layout = .stack; store.focusId = nil; store.setOpen(true) }

        // README banner: title on the left, the real panel on the right.
        settings.layout = .stack; store.focusId = nil; store.setOpen(true)
        let banner = ZStack(alignment: .topLeading) {
            LinearGradient(colors: [Color(hex: 0x1A1712), Color(hex: 0x2A1E16), Color(hex: 0x14110E)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(colors: [Color(hex: 0xD97757, opacity: 0.35), .clear], center: .init(x: 0.78, y: 0.1),
                           startRadius: 10, endRadius: 520)
            HStack(alignment: .top, spacing: 0) {
                VStack(alignment: .leading, spacing: 18) {
                    MascotView(state: .working, size: 92)
                    Text("Agent Notch").font(.system(size: 64, weight: .semibold, design: .serif)).foregroundStyle(.white)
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
    }
}

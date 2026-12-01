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

        func shot(_ name: String, width: CGFloat = 760, height: CGFloat, setup: () -> Void) {
            setup()
            let view = ZStack(alignment: .top) {
                LinearGradient(colors: [Color(hex: 0x4E7A1A), Color(hex: 0x2B4A0E)], startPoint: .top, endPoint: .bottom)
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
        (settings.layout, settings.attnMode, settings.left, settings.right) = saved
    }
}

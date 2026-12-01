import AppKit
import ServiceManagement

// Command-line modes used by setup.sh / uninstall.sh. They only touch ~/.claude/settings.json
// (after backing it up) and never start the UI.
let args = CommandLine.arguments
func runCLI(_ f: () throws -> String) -> Never {
    do { print(try f()); exit(0) } catch { FileHandle.standardError.write(Data("Agent Notch: \(error.localizedDescription)\n".utf8)); exit(1) }
}
if args.contains("--install-hooks") { runCLI(Installer.install) }
if args.contains("--uninstall-hooks") { runCLI(Installer.uninstall) }
if args.contains("--hooks-status") { runCLI { Installer.isInstalled() ? "installed" : "not installed" } }
if args.contains("--version") { runCLI { "Agent Notch 0.1.3" } }
if args.contains("--totals") {
    // Prints the all-time total the app shows, next to Claude Code's own saved total.
    MainActor.assumeIsolated {
        let store = SessionStore()
        store.start()
        let deadline = Date().addingTimeInterval(120)
        while store.scanning && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.25)) }
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        let sc = StatsCache.read()
        let f = NumberFormatter(); f.numberStyle = .decimal
        func n(_ x: Int) -> String { f.string(from: NSNumber(value: x)) ?? "\(x)" }
        print("Claude Code saved total: \(n(sc?.total.total ?? 0)) (saved \(sc?.savedAt.map { Fmt.since($0) + " ago" } ?? "never"))")
        print("Agent Notch all-time:    \(n(store.allTime.total))  → bar shows \(Fmt.tokens(store.allTime.total))")
        print("Added since Claude Code saved: \(n(store.allTime.total - (sc?.total.total ?? 0)))")
    }
    exit(0)
}
if args.contains("--check-update") || args.contains("--self-update") {
    // For testing the updater from a terminal.
    MainActor.assumeIsolated {
        Task {
            await Updater.shared.check(userInitiated: true)
            print(Updater.shared.status)
            if args.contains("--self-update"), Updater.shared.available != nil { await Updater.shared.install(); print(Updater.shared.status) }
            exit(0)
        }
        RunLoop.main.run(until: Date().addingTimeInterval(180))
    }
    exit(1)
}
if args.contains("--toggle") {
    DistributedNotificationCenter.default().postNotificationName(Notification.Name("dev.agentnotch.toggle"), object: nil, deliverImmediately: true)
    exit(0)
}
if args.contains("--geometry") {
    runCLI {
        NSScreen.screens.map { s in
            "\(s.localizedName): frame \(s.frame) safeTop \(s.safeAreaInsets.top) auxLeft \(String(describing: s.auxiliaryTopLeftArea)) auxRight \(String(describing: s.auxiliaryTopRightArea)) scale \(s.backingScaleFactor)"
        }.joined(separator: "\n") + "\nstay-on-Spaces available: \(MainActor.assumeIsolated { NotchSpace.shared.available })"
    }
}
if args.contains("--unregister-login") { runCLI { try SMAppService.mainApp.unregister(); return "Login item removed." } }

if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
    MainActor.assumeIsolated { Snapshot.run(to: URL(fileURLWithPath: args[i + 1])) }
    exit(0)
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate(demo: args.contains("--demo"))
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
}

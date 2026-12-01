import AppKit
import SwiftUI
import Combine

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let store = SessionStore()
    let settings = AppSettings.shared
    private var notch: NotchWindowController!
    private var statusItem: NSStatusItem!
    private var settingsWindow: NSWindow?
    private var hotKey: HotKey?
    private var cancellables = Set<AnyCancellable>()
    private var lastMood: MascotState?
    private let demo: Bool

    init(demo: Bool) {
        self.demo = demo
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Paths.ensureAppDirs()
        try? String(getpid()).write(to: Paths.pidFile, atomically: true, encoding: .utf8)
        if demo { store.injectDemo() }
        store.start()

        notch = NotchWindowController(store: store, settings: settings)
        notch.show()
        setUpStatusItem()
        hotKey = HotKey { [weak self] in self?.store.toggleOpen() }
        // `AgentNotch --toggle` (or any script posting this notification) opens/closes the panel.
        DistributedNotificationCenter.default().addObserver(forName: Notification.Name("dev.agentnotch.toggle"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.store.toggleOpen() }
        }

        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.notch.show() }
        }
        settings.$stayOnSpaces.dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async { self?.notch.show() }
        }.store(in: &cancellables)
        settings.$externalDisplays.dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async { self?.notch.show() }
        }.store(in: &cancellables)
        store.objectWillChange
            .throttle(for: .seconds(1), scheduler: RunLoop.main, latest: true)
            .sink { [weak self] _ in self?.refreshStatusIcon() }
            .store(in: &cancellables)
    }

    func applicationWillTerminate(_ notification: Notification) {
        try? FileManager.default.removeItem(at: Paths.pidFile)
        store.stop()
    }

    // MARK: Menu bar item

    private func setUpStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = Bit.menuBarImage(state: .idle)
        statusItem.button?.toolTip = "Agent Notch"
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        refreshStatusIcon()
    }

    private func refreshStatusIcon() {
        let mood = store.mood == .done ? .waiting : store.mood
        guard mood != lastMood else { return }
        lastMood = mood
        statusItem?.button?.image = Bit.menuBarImage(state: mood)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let w = store.working.count, a = store.waiting.count
        let summary = NSMenuItem(title: w + a == 0 ? "All quiet" : "\(w) running · \(a) waiting for you", action: nil, keyEquivalent: "")
        summary.isEnabled = false
        menu.addItem(summary)
        menu.addItem(.separator())
        let show = NSMenuItem(title: store.isOpen ? "Hide Panel" : "Show Panel", action: #selector(togglePanel), keyEquivalent: "n")
        show.keyEquivalentModifierMask = [.command, .option]
        show.target = self
        menu.addItem(show)
        let prefs = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        prefs.target = self
        menu.addItem(prefs)
        let login = NSMenuItem(title: "Launch at Login", action: #selector(toggleLogin), keyEquivalent: "")
        login.state = settings.launchAtLogin ? .on : .off
        login.target = self
        menu.addItem(login)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit Agent Notch", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
    }

    @objc private func togglePanel() { store.toggleOpen() }
    @objc private func toggleLogin() { settings.launchAtLogin.toggle() }
    @objc private func quit() { NSApp.terminate(nil) }

    @objc private func openSettings() {
        if settingsWindow == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 560),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                             backing: .buffered, defer: false)
            w.title = "Agent Notch Settings"
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: SettingsView(store: store, settings: settings, ui: SettingsUI()))
            w.center()
            settingsWindow = w
        }
        NSApp.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}

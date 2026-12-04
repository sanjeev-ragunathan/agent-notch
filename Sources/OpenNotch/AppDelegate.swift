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
        Installer.installHelpers()
        Installer.migrateLegacy()
        store.start()
        Updater.shared.start()

        notch = NotchWindowController(store: store, settings: settings)
        notch.show()
        setUpStatusItem()
        hotKey = HotKey { [weak self] in self?.store.toggleOpen() }
        // `OpenNotch --toggle` (or any script posting this notification) opens/closes the panel.
        DistributedNotificationCenter.default().addObserver(forName: Notification.Name("dev.opennotch.toggle"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.store.toggleOpen() }
        }

        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.notch.show() }
        }
        settings.$checkUpdates.dropFirst().sink { _ in
            DispatchQueue.main.async { Updater.shared.start() }
        }.store(in: &cancellables)
        settings.$stayOnSpaces.dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async { self?.notch.show(rebuild: true) } // a fresh window: moving one in place leaves it blinking on Space switches
        }.store(in: &cancellables)
        settings.$position.dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async { self?.notch.show() }
        }.store(in: &cancellables)
        settings.$placementResets.dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async { self?.notch.show(rebuild: true) }
        }.store(in: &cancellables)
        settings.$noNotchStyle.dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async { self?.notch.show() }
        }.store(in: &cancellables)
        settings.$externalDisplays.dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async { self?.notch.show() }
        }.store(in: &cancellables)
        settings.$displayChoices.dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async { self?.notch.show() }
        }.store(in: &cancellables)
        store.objectWillChange
            .throttle(for: .seconds(1), scheduler: RunLoop.main, latest: true)
            .sink { [weak self] _ in self?.refreshStatusIcon() }
            .store(in: &cancellables)
        if !demo { DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.offerToConnect() } }
    }

    /// First launch from a download: ask once before touching ~/.claude/settings.json.
    private func offerToConnect() {
        let key = "askedToConnect"
        guard !UserDefaults.standard.bool(forKey: key), !Installer.isInstalled() else { return }
        UserDefaults.standard.set(true, forKey: key)
        let alert = NSAlert()
        alert.messageText = "Connect OpenNotch to Claude Code?"
        alert.informativeText = """
        OpenNotch adds a few hooks and a status line to ~/.claude/settings.json so it knows the moment a session starts working, finishes, or needs you, and can show your 5-hour and weekly usage.

        Your file is backed up first and your own settings are kept. You can remove everything later from Settings → General.
        """
        alert.addButton(withTitle: "Connect")
        alert.addButton(withTitle: "Not Now")
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn {
            do { _ = try Installer.install() } catch {
                let err = NSAlert(error: error)
                err.runModal()
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        try? FileManager.default.removeItem(at: Paths.pidFile)
        store.stop()
    }

    // MARK: Menu bar item

    private func setUpStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = Bit.menuBarImage(state: .idle)
        statusItem.button?.toolTip = "OpenNotch"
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
        if let rel = Updater.shared.available {
            let up = NSMenuItem(title: "Update to \(rel.version)…", action: #selector(installUpdate), keyEquivalent: "")
            up.target = self
            menu.addItem(up)
            menu.addItem(.separator())
        }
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
        let quit = NSMenuItem(title: "Quit OpenNotch", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
    }

    @objc private func togglePanel() { store.toggleOpen() }
    @objc private func installUpdate() { Task { await Updater.shared.install() } }
    @objc private func toggleLogin() { settings.launchAtLogin.toggle() }
    @objc private func quit() { NSApp.terminate(nil) }

    @objc private func openSettings() {
        if settingsWindow == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 560),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                             backing: .buffered, defer: false)
            w.title = "OpenNotch Settings"
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: SettingsView(store: store, settings: settings, ui: SettingsUI()))
            w.center()
            settingsWindow = w
        }
        NSApp.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}

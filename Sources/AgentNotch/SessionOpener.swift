import AppKit

/// Jumps to wherever a session is running.
/// - iTerm2: the exact session (by ITERM_SESSION_ID).
/// - Terminal: the exact tab (by tty).
/// - VS Code / Cursor and friends: the window for that folder.
/// - Claude desktop app: that exact session (via Desktop's own claude:// link), else the app.
/// - Other terminals: brings the app to the front.
enum SessionOpener {
    static let claudeDesktop = "com.anthropic.claudefordesktop"
    private static let termBundles: [String: String] = [
        "iTerm.app": "com.googlecode.iterm2", "Apple_Terminal": "com.apple.Terminal", "ghostty": "com.mitchellh.ghostty",
        "WarpTerminal": "dev.warp.Warp-Stable", "vscode": "com.microsoft.VSCode", "WezTerm": "com.github.wez.wezterm",
        "Hyper": "co.zeit.hyper", "tmux": "com.apple.Terminal",
    ]
    private static let editorHints = ["vscode", "VSCode", "cursor", "Cursor", "windsurf", "Windsurf", "todesktop"]

    static func bundleId(for s: Session) -> String? {
        if s.entrypoint == "claude-desktop" { return claudeDesktop }
        if let b = s.host.bundleId { return b }
        if let t = s.host.termProgram, let b = termBundles[t] { return b }
        if s.entrypoint == "claude-vscode" { return "com.microsoft.VSCode" }
        return nil
    }

    static func appName(for s: Session) -> String? {
        guard let b = bundleId(for: s), let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: b) else { return nil }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }

    @MainActor
    static func open(_ s: Session) {
        guard let b = bundleId(for: s) else {
            if !s.cwd.isEmpty { NSWorkspace.shared.open(URL(fileURLWithPath: s.cwd)) }
            return
        }
        if b == claudeDesktop, let e = DesktopSessions.entry(forCli: s.id, fresh: true), !e.archived,
           let url = DesktopSessions.deepLink(e), NSWorkspace.shared.open(url) {
            return
        }
        if b == "com.googlecode.iterm2", let raw = s.host.itermSessionId, let uuid = raw.split(separator: ":").last {
            if run(itermScript(String(uuid))) { return }
        }
        if b == "com.apple.Terminal", let tty = s.host.tty, !tty.isEmpty, tty != "?", tty != "??" {
            let dev = tty.hasPrefix("/dev/") ? tty : "/dev/\(tty)"
            if run(terminalScript(dev)) { return }
        }
        if s.entrypoint == "claude-vscode" || editorHints.contains(where: { b.contains($0) }),
           !s.cwd.isEmpty, let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: b) {
            let cfg = NSWorkspace.OpenConfiguration()
            cfg.activates = true
            NSWorkspace.shared.open([URL(fileURLWithPath: s.cwd)], withApplicationAt: app, configuration: cfg)
            return
        }
        activate(b)
    }

    @MainActor
    private static func activate(_ bundle: String) {
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first {
            app.activate()
        } else if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    @MainActor
    private static func run(_ source: String) -> Bool {
        var err: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&err)
        return err == nil && result != nil
    }

    private static func itermScript(_ uuid: String) -> String {
        """
        tell application id "com.googlecode.iterm2"
          repeat with w in windows
            repeat with t in tabs of w
              repeat with s in sessions of t
                if unique id of s is "\(uuid)" then
                  select w
                  tell t to select
                  tell s to select
                  activate
                  return true
                end if
              end repeat
            end repeat
          end repeat
          activate
        end tell
        return true
        """
    }

    private static func terminalScript(_ tty: String) -> String {
        """
        tell application id "com.apple.Terminal"
          repeat with w in windows
            repeat with t in tabs of w
              if tty of t is "\(tty)" then
                set selected of t to true
                set index of w to 1
                activate
                return true
              end if
            end repeat
          end repeat
          activate
        end tell
        return true
        """
    }
}

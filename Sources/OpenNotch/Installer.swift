import Foundation

/// Adds and removes OpenNotch's hooks and status line in ~/.claude/settings.json.
/// Always backs the file up first, merges (never overwrites other settings or hooks),
/// and only ever removes entries it added itself.
enum Installer {
    static let events = ["SessionStart", "UserPromptSubmit", "PreToolUse", "PermissionRequest", "Notification",
                         "Stop", "SubagentStart", "SubagentStop", "SessionEnd"]
    static let marker = "opennotch-hook"
    static let statusMarker = "opennotch-statusline"
    /// Seconds between status line runs while a terminal session sits idle, so the 5-hour and
    /// weekly numbers keep up between replies (Claude Code's documented `refreshInterval`).
    static let statusRefresh = 60
    /// Entries written before the rename (Agent Notch, up to 0.1.3). Treated as ours.
    static let legacyMarkers = ["agent-notch-hook"]
    static let legacyStatusMarker = "agent-notch-statusline"

    /// Tests point this at a copy via OPENNOTCH_CLAUDE_SETTINGS.
    static var settingsURL: URL {
        if let p = ProcessInfo.processInfo.environment["OPENNOTCH_CLAUDE_SETTINGS"], !p.isEmpty { return URL(fileURLWithPath: p) }
        return Paths.claudeSettings
    }

    enum Failure: LocalizedError {
        case unreadable(String)
        var errorDescription: String? {
            switch self { case .unreadable(let m): return m }
        }
    }

    static func read() throws -> [String: Any] {
        let url = settingsURL
        guard FileManager.default.fileExists(atPath: url.path) else { return [:] }
        let data = try Data(contentsOf: url)
        if data.isEmpty { return [:] }
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw Failure.unreadable("\(url.path) is not a JSON object, so it was left untouched.")
        }
        return obj
    }

    @discardableResult
    static func backup() throws -> URL? {
        let url = settingsURL
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        try FileManager.default.createDirectory(at: Paths.backups, withIntermediateDirectories: true)
        let f = DateFormatter()
        f.dateFormat = "yyyyMMdd-HHmmss-SSS"
        let stamp = f.string(from: Date())
        var dest = Paths.backups.appendingPathComponent("settings-\(stamp).json")
        var n = 2
        while FileManager.default.fileExists(atPath: dest.path) {
            dest = Paths.backups.appendingPathComponent("settings-\(stamp)-\(n).json")
            n += 1
        }
        try FileManager.default.copyItem(at: url, to: dest)
        return dest
    }

    static func write(_ obj: [String: Any]) throws {
        let data = try JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try FileManager.default.createDirectory(at: settingsURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: settingsURL, options: .atomic)
    }

    static func isOurs(_ group: Any) -> Bool {
        guard let g = group as? [String: Any], let hooks = g["hooks"] as? [[String: Any]] else { return false }
        return hooks.contains { h in
            guard let c = h["command"] as? String else { return false }
            return c.contains(marker) || legacyMarkers.contains(where: c.contains)
        }
    }

    static func isLegacy(_ group: Any) -> Bool {
        guard let g = group as? [String: Any], let hooks = g["hooks"] as? [[String: Any]] else { return false }
        return hooks.contains { h in (h["command"] as? String).map { c in legacyMarkers.contains(where: c.contains) } ?? false }
    }

    /// After the rename: if settings.json still points at the old Agent Notch scripts, switch those
    /// entries to OpenNotch's (backed up first). Only touches entries the old app added.
    @discardableResult
    static func migrateLegacy() -> Bool {
        guard var s = try? read() else { return false }
        let hooks = s["hooks"] as? [String: Any] ?? [:]
        let legacyHooks = hooks.values.contains { ($0 as? [Any])?.contains(where: isLegacy) == true }
        let legacyStatus = ((s["statusLine"] as? [String: Any])?["command"] as? String)?.contains(legacyStatusMarker) == true
        guard legacyHooks || legacyStatus else { return false }
        do {
            try backup()
            var next = hooks
            for (ev, val) in hooks {
                guard var groups = val as? [Any] else { continue }
                groups.removeAll(where: isLegacy)
                next[ev] = groups.isEmpty ? nil : groups
            }
            s["hooks"] = next.isEmpty ? nil : next
            if legacyStatus, var sl = s["statusLine"] as? [String: Any] {
                sl["command"] = quoted(Paths.statusLineScript.path)   // the user's own line, if any, is kept in statusline-original
                s["statusLine"] = sl
            }
            try write(s)
            if legacyHooks { _ = try install() }
            return true
        } catch { return false }
    }

    static func isInstalled() -> Bool {
        guard let s = try? read(), let hooks = s["hooks"] as? [String: Any] else { return false }
        return events.allSatisfy { ev in (hooks[ev] as? [Any])?.contains(where: isOurs) == true }
    }

    static func quoted(_ path: String) -> String { "\"\(path)\"" }

    /// Gives our status line a `refreshInterval` if it has none, and notes that we added it
    /// (so uninstall takes it off again, leaving the user's own status line as it was).
    private static func addRefreshInterval(_ s: inout [String: Any]) {
        guard var sl = s["statusLine"] as? [String: Any],
              (sl["command"] as? String)?.contains(statusMarker) == true,
              sl["refreshInterval"] == nil else { return }
        sl["refreshInterval"] = statusRefresh
        s["statusLine"] = sl
        try? FileManager.default.createDirectory(at: Paths.appDir, withIntermediateDirectories: true)
        try? Data().write(to: Paths.statusRefreshOurs)
    }

    /// Installs from before the refresh interval existed: add it on launch (backed up first).
    static func upgradeStatusLine() {
        guard var s = try? read() else { return }
        let before = s["statusLine"] as? [String: Any]
        addRefreshInterval(&s)
        guard (s["statusLine"] as? [String: Any])?["refreshInterval"] != nil, before?["refreshInterval"] == nil else { return }
        _ = try? backup()
        try? write(s)
    }

    /// Copies the two helper scripts bundled inside the app to ~/.opennotch/bin, so the
    /// downloaded app works without running setup.sh. Refreshed on every launch.
    static func installHelpers() {
        Paths.ensureAppDirs()
        for (name, dest) in [("opennotch-hook", Paths.hookScript), ("opennotch-statusline", Paths.statusLineScript)] {
            guard let src = Bundle.main.resourceURL?.appendingPathComponent(name),
                  FileManager.default.fileExists(atPath: src.path) else { continue }
            try? FileManager.default.removeItem(at: dest)
            try? FileManager.default.copyItem(at: src, to: dest)
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dest.path)
        }
    }

    /// Returns a short report of what changed.
    static func install() throws -> String {
        installHelpers()
        var s = try read()
        let backupURL = try backup()
        var hooks = s["hooks"] as? [String: Any] ?? [:]
        var added: [String] = []
        for ev in events {
            var groups = hooks[ev] as? [Any] ?? []
            if groups.contains(where: isOurs) { continue }
            groups.append([
                "hooks": [[
                    "type": "command",
                    "command": quoted(Paths.hookScript.path),
                    "async": true,
                    "timeout": 10,
                ] as [String: Any]],
            ] as [String: Any])
            hooks[ev] = groups
            added.append(ev)
        }
        s["hooks"] = hooks

        var statusNote = "status line already set up"
        let current = s["statusLine"] as? [String: Any]
        let currentCmd = current?["command"] as? String
        if currentCmd?.contains(statusMarker) != true {
            if let currentCmd, !currentCmd.isEmpty {
                // Keep the user's own status line working: ours saves the data, then runs theirs.
                try FileManager.default.createDirectory(at: Paths.appDir, withIntermediateDirectories: true)
                try currentCmd.write(to: Paths.statusLineOriginal, atomically: true, encoding: .utf8)
                statusNote = "status line wrapped (your own status line still shows)"
            } else {
                statusNote = "status line added (it prints nothing; it only saves limits for the app)"
            }
            var sl = current ?? [:]
            sl["type"] = "command"
            sl["command"] = quoted(Paths.statusLineScript.path)
            s["statusLine"] = sl
        }
        addRefreshInterval(&s)
        try write(s)
        var lines = [added.isEmpty ? "Hooks were already installed." : "Added hooks: \(added.joined(separator: ", "))."]
        lines.append("Claude Code \(statusNote).")
        if let backupURL { lines.append("Backup: \(backupURL.path)") }
        return lines.joined(separator: "\n")
    }

    static func uninstall() throws -> String {
        var s = try read()
        let backupURL = try backup()
        var removed = 0
        if var hooks = s["hooks"] as? [String: Any] {
            for (ev, val) in hooks {
                guard var groups = val as? [Any] else { continue }
                let before = groups.count
                groups.removeAll(where: isOurs)
                removed += before - groups.count
                hooks[ev] = groups.isEmpty ? nil : groups
            }
            s["hooks"] = hooks.isEmpty ? nil : hooks
        }
        var statusNote = "No status line changes."
        if let sl = s["statusLine"] as? [String: Any], (sl["command"] as? String)?.contains(statusMarker) == true {
            if let orig = try? String(contentsOf: Paths.statusLineOriginal, encoding: .utf8), !orig.isEmpty {
                var restored = sl
                if FileManager.default.fileExists(atPath: Paths.statusRefreshOurs.path) { restored["refreshInterval"] = nil }
                restored["command"] = orig
                s["statusLine"] = restored
                statusNote = "Your original status line is restored."
            } else {
                s["statusLine"] = nil
                statusNote = "Removed the OpenNotch status line."
            }
            try? FileManager.default.removeItem(at: Paths.statusLineOriginal)
            try? FileManager.default.removeItem(at: Paths.statusRefreshOurs)
        }
        try write(s)
        var lines = ["Removed \(removed) OpenNotch hook entr\(removed == 1 ? "y" : "ies").", statusNote]
        if let backupURL { lines.append("Backup: \(backupURL.path)") }
        return lines.joined(separator: "\n")
    }
}

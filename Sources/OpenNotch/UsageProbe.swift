import Foundation

/// Fresh 5-hour and weekly numbers from Claude Code's own `/usage` command, run quietly in the
/// background a few seconds after any Claude Code session replies (terminal, desktop app or
/// editor). It sends no prompt and uses no tokens, and Claude Code itself reuses numbers it
/// fetched in the last minute, so asking more often wouldn't help.
///
/// `/usage` in print mode and its structured `usage_report` aren't documented, so this is
/// best effort: if Claude Code isn't found, the run fails, or the output changes, the other
/// sources still work (the status line snapshot, and Claude Code's own usage cache, which the
/// same run refreshes).
@MainActor
final class UsageProbe {
    static let shared = UsageProbe()

    /// Called on the main thread after a run saved new numbers.
    var onSaved: (() -> Void)?

    /// Claude Code reuses usage it fetched within about a minute.
    private let minGap: TimeInterval = 60
    private var lastRun = Date.distantPast
    private var pause = Date.distantPast
    private var pending: DispatchWorkItem?
    private var running = false

    /// Ask for fresh numbers. Asks close together turn into one run, at most once a minute,
    /// and a late ask still gets its own run once the minute is up.
    func request(after delay: TimeInterval = 3) {
        guard pending == nil else { return }
        let wait = max(delay, lastRun.addingTimeInterval(minGap).timeIntervalSinceNow, pause.timeIntervalSinceNow, 0)
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pending = nil
            self.run()
        }
        pending = item
        DispatchQueue.main.asyncAfter(deadline: .now() + wait, execute: item)
    }

    private func run() {
        guard !running else { return }
        running = true
        lastRun = Date()
        Task.detached(priority: .utility) {
            let outcome = Self.probe()
            await MainActor.run {
                self.running = false
                switch outcome {
                case .saved: self.onSaved?()
                case .noLimits, .noClaude: self.pause = Date().addingTimeInterval(3600) // API key plan, or not installed
                case .failed: self.pause = Date().addingTimeInterval(300)
                }
            }
        }
    }

    enum Outcome { case saved, noLimits, noClaude, failed }

    // MARK: - Running /usage (off the main thread)

    nonisolated static func probe() -> Outcome {
        guard let claude = ClaudeBinary.find() else { return .noClaude }
        let p = Process()
        p.executableURL = claude
        p.arguments = ["-p", "/usage",
                       "--output-format", "stream-json", "--verbose",
                       "--no-session-persistence",                 // nothing added to your history
                       "--settings", #"{"disableAllHooks":true}"#]  // no hook events, so no stray session
        p.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        p.standardInput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        let out = Pipe()
        p.standardOutput = out
        do { try p.run() } catch { return .failed }
        OwnProcesses.add(p.processIdentifier)
        defer { OwnProcesses.remove(p.processIdentifier) }

        // Never hang: give up after 30 s.
        let killer = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 30, execute: killer)
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        killer.cancel()
        guard p.terminationStatus == 0 else { return .failed }
        guard let found = parse(data) else { return .noLimits }
        return save(found) ? .saved : .failed
    }

    struct Found { var fiveHour: (Double, Date?)?; var weekly: (Double, Date?)? }

    /// Finds `usage_report.rate_limits.limits` in the stream: kind "session" is the 5-hour
    /// window, "weekly_all" the weekly one (all models).
    nonisolated static func parse(_ data: Data) -> Found? {
        guard let text = String(data: data, encoding: .utf8) else { return nil }
        for line in text.split(separator: "\n") where line.contains("\"usage_report\"") {
            guard let j = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                  let report = j["usage_report"] as? [String: Any],
                  let rl = report["rate_limits"] as? [String: Any],
                  let limits = rl["limits"] as? [[String: Any]] else { continue }
            var f = Found()
            for l in limits {
                guard let pct = (l["percent"] as? NSNumber)?.doubleValue else { continue }
                let reset = (l["resets_at"] as? String).flatMap(isoDate)
                switch l["kind"] as? String {
                case "session": f.fiveHour = (pct, reset)
                case "weekly_all": f.weekly = (pct, reset)
                default: break
                }
            }
            return (f.fiveHour == nil && f.weekly == nil) ? nil : f
        }
        return nil
    }

    /// "2026-12-03T00:29:59.806316+00:00": ISO8601DateFormatter only takes up to milliseconds.
    nonisolated static func isoDate(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime]
        if let d = f.date(from: s) { return d }
        guard let dot = s.firstIndex(of: "."),
              let tz = s[dot...].firstIndex(where: { $0 == "+" || $0 == "-" || $0 == "Z" }) else { return nil }
        return f.date(from: String(s[..<dot]) + String(s[tz...]))
    }

    /// Saved in the same shape as the status line's `rate_limits`, so Limits reads both alike.
    nonisolated static func save(_ f: Found) -> Bool {
        func win(_ w: (Double, Date?)?) -> [String: Any]? {
            guard let w else { return nil }
            var d: [String: Any] = ["used_percentage": w.0]
            if let r = w.1 { d["resets_at"] = Int(r.timeIntervalSince1970) }
            return d
        }
        var rl: [String: Any] = [:]
        rl["five_hour"] = win(f.fiveHour)
        rl["seven_day"] = win(f.weekly)
        let obj: [String: Any] = ["rate_limits": rl, "fetched_at": Date().timeIntervalSince1970]
        guard let data = try? JSONSerialization.data(withJSONObject: obj) else { return false }
        return (try? data.write(to: Paths.usageSnapshot, options: .atomic)) != nil
    }
}

/// Where the `claude` command lives. Apps opened from Finder don't get your shell's PATH,
/// so look in the usual install spots first, then ask a login shell once.
enum ClaudeBinary {
    nonisolated(unsafe) private static var cached: URL?
    private static let lock = NSLock()

    static func find() -> URL? {
        lock.lock(); defer { lock.unlock() }
        let fm = FileManager.default
        if let c = cached, fm.isExecutableFile(atPath: c.path) { return c }
        let home = fm.homeDirectoryForCurrentUser.path
        let spots = ["\(home)/.local/bin/claude", "\(home)/.claude/local/claude",
                     "/opt/homebrew/bin/claude", "/usr/local/bin/claude"]
        if let hit = spots.first(where: fm.isExecutableFile(atPath:)) {
            cached = URL(fileURLWithPath: hit); return cached
        }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = ["-lc", "command -v claude"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let path = String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        p.waitUntilExit()
        guard path.hasPrefix("/"), fm.isExecutableFile(atPath: path) else { return nil }
        cached = URL(fileURLWithPath: path)
        return cached
    }
}

/// Claude Code processes OpenNotch started itself. They briefly list themselves in
/// ~/.claude/sessions, and must not show up as sessions in the panel.
enum OwnProcesses {
    nonisolated(unsafe) private static var pids = Set<Int32>()
    private static let lock = NSLock()
    static func add(_ pid: Int32) { lock.lock(); pids.insert(pid); lock.unlock() }
    static func remove(_ pid: Int32) { lock.lock(); pids.remove(pid); lock.unlock() }
    static func contains(_ pid: Int32) -> Bool { lock.lock(); defer { lock.unlock() }; return pids.contains(pid) }
}

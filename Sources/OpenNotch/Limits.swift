import Foundation

/// 5-hour and weekly plan usage.
/// 1. Status line snapshot (documented `rate_limits` object), saved by our status line script.
///    Only terminal sessions run status lines.
/// 2. Claude Code's `/usage`, run in the background after any session replies (UsageProbe).
/// 3. Fallback: Claude Code's own cache in ~/.claude.json (undocumented, read-only).
/// Whichever is newer wins; each value says where it came from.
struct LimitWindow: Equatable {
    var usedPercent: Double
    var resetsAt: Date?
    /// The saved number is from before the window reset: a new window has started at 0%.
    var hasReset = false
    var used: Int { max(0, min(100, Int(usedPercent.rounded()))) }
    var leftPercent: Int { 100 - used }

    /// "resets 5:30 PM", "resets Thu 10:00 AM", or "new window started".
    var resetText: String {
        if hasReset { return "new window started" }
        guard let r = resetsAt else { return "" }
        let f = DateFormatter()
        f.dateFormat = Calendar.current.isDateInToday(r) ? "h:mm a" : (r.timeIntervalSinceNow < 6 * 86400 ? "EEE h:mm a" : "MMM d")
        return "resets \(f.string(from: r))"
    }
}

struct Limits: Equatable {
    var fiveHour: LimitWindow?
    var weekly: LimitWindow?
    var source: String = "none"   // "status line" | "Claude Code /usage" | "Claude Code cache" | "none"
    var asOf: Date?

    static func read() -> Limits {
        let a = fromSnapshot(Paths.statusLineSnapshot, source: "status line")
        let b = fromSnapshot(Paths.usageSnapshot, source: "Claude Code /usage")
        let c = fromClaudeCache()
        let pick = [a, b, c].compactMap { $0 }.max { ($0.asOf ?? .distantPast) < ($1.asOf ?? .distantPast) }
        var l = pick ?? Limits()
        // Past its reset time the saved number is stale: a fresh window started at 0% used.
        for kp in [\Limits.fiveHour, \Limits.weekly] {
            if let w = l[keyPath: kp], let r = w.resetsAt, r < Date() {
                l[keyPath: kp] = LimitWindow(usedPercent: 0, resetsAt: nil, hasReset: true)
            }
        }
        return l
    }

    /// A file holding a status-line-shaped `rate_limits` object.
    private static func fromSnapshot(_ url: URL, source: String) -> Limits? {
        guard let data = try? Data(contentsOf: url),
              let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rl = j["rate_limits"] as? [String: Any] else { return nil }
        func win(_ k: String) -> LimitWindow? {
            guard let w = rl[k] as? [String: Any], let used = (w["used_percentage"] as? NSNumber)?.doubleValue else { return nil }
            let reset = (w["resets_at"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }
            return LimitWindow(usedPercent: used, resetsAt: reset)
        }
        let mtime = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        let l = Limits(fiveHour: win("five_hour"), weekly: win("seven_day"), source: source, asOf: mtime)
        return (l.fiveHour == nil && l.weekly == nil) ? nil : l
    }

    private static func fromClaudeCache() -> Limits? {
        guard let data = try? Data(contentsOf: Paths.claudeJSON),
              let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let c = j["cachedUsageUtilization"] as? [String: Any],
              let u = c["utilization"] as? [String: Any] else { return nil }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        func win(_ k: String) -> LimitWindow? {
            guard let w = u[k] as? [String: Any], let used = (w["utilization"] as? NSNumber)?.doubleValue else { return nil }
            var reset: Date?
            if let s = w["resets_at"] as? String {
                reset = iso.date(from: s) ?? ISO8601DateFormatter().date(from: s)
                if reset == nil, let dot = s.firstIndex(of: ".") , let plus = s.lastIndex(where: { $0 == "+" || $0 == "Z" }) {
                    // Trim microseconds that ISO8601DateFormatter can't parse
                    let trimmed = String(s[..<dot]) + String(s[plus...])
                    reset = ISO8601DateFormatter().date(from: trimmed)
                }
            }
            return LimitWindow(usedPercent: used, resetsAt: reset)
        }
        let asOf = (c["fetchedAtMs"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue / 1000) }
        let l = Limits(fiveHour: win("five_hour"), weekly: win("seven_day"), source: "Claude Code cache", asOf: asOf)
        return (l.fiveHour == nil && l.weekly == nil) ? nil : l
    }
}

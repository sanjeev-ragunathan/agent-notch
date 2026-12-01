import Foundation

/// 5-hour and weekly plan usage.
/// 1. Status line snapshot (documented `rate_limits` object), saved by our status line script.
/// 2. Fallback: Claude Code's own cache in ~/.claude.json (undocumented, read-only).
/// Whichever is newer wins; each value says where it came from.
struct LimitWindow: Equatable {
    var usedPercent: Double
    var resetsAt: Date?
    var leftPercent: Int { max(0, min(100, Int((100 - usedPercent).rounded()))) }
}

struct Limits: Equatable {
    var fiveHour: LimitWindow?
    var weekly: LimitWindow?
    var source: String = "none"   // "status line" | "Claude Code cache" | "none"
    var asOf: Date?

    static func read() -> Limits {
        let a = fromStatusLine()
        let b = fromClaudeCache()
        let pick = [a, b].compactMap { $0 }.max { ($0.asOf ?? .distantPast) < ($1.asOf ?? .distantPast) }
        var l = pick ?? Limits()
        // Drop windows whose reset time has passed: the number is stale.
        if let r = l.fiveHour?.resetsAt, r < Date() { l.fiveHour = nil }
        if let r = l.weekly?.resetsAt, r < Date() { l.weekly = nil }
        return l
    }

    private static func fromStatusLine() -> Limits? {
        let url = Paths.statusLineSnapshot
        guard let data = try? Data(contentsOf: url),
              let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rl = j["rate_limits"] as? [String: Any] else { return nil }
        func win(_ k: String) -> LimitWindow? {
            guard let w = rl[k] as? [String: Any], let used = (w["used_percentage"] as? NSNumber)?.doubleValue else { return nil }
            let reset = (w["resets_at"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }
            return LimitWindow(usedPercent: used, resetsAt: reset)
        }
        let mtime = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        let l = Limits(fiveHour: win("five_hour"), weekly: win("seven_day"), source: "status line", asOf: mtime)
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

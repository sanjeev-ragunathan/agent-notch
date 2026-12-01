import Foundation

/// Every file location the app reads or writes, in one place.
enum Paths {
    static let home = FileManager.default.homeDirectoryForCurrentUser

    // Claude Code (read-only, except settings.json during install/uninstall)
    static let claudeDir = home.appendingPathComponent(".claude")
    static let claudeSettings = claudeDir.appendingPathComponent("settings.json")
    static let claudeProjects = claudeDir.appendingPathComponent("projects")
    static let claudeSessions = claudeDir.appendingPathComponent("sessions")
    static let claudeStatsCache = claudeDir.appendingPathComponent("stats-cache.json")
    static let claudeJSON = home.appendingPathComponent(".claude.json")

    // Agent Notch's own folder
    static let appDir = home.appendingPathComponent(".agent-notch")
    static let bin = appDir.appendingPathComponent("bin")
    static let spool = appDir.appendingPathComponent("spool")
    static let backups = appDir.appendingPathComponent("backups")
    static let cache = appDir.appendingPathComponent("cache")
    static let pidFile = appDir.appendingPathComponent("app.pid")
    static let statusLineSnapshot = appDir.appendingPathComponent("statusline.json")
    static let statusLineOriginal = appDir.appendingPathComponent("statusline-original")
    static let hookScript = bin.appendingPathComponent("agent-notch-hook")
    static let statusLineScript = bin.appendingPathComponent("agent-notch-statusline")

    static func ensureAppDirs() {
        for d in [appDir, bin, spool, backups, cache] {
            try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        }
    }
}

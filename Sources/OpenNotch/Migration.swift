import Foundation

/// OpenNotch used to be called Agent Notch (up to 0.1.3). On first launch after the rename,
/// bring over its folder and settings so nothing is lost. Safe to run every launch.
enum Migration {
    static let oldDir = Paths.home.appendingPathComponent(".agent-notch")
    static let oldDefaults = "dev.agentnotch.AgentNotch"
    private static let doneKey = "migratedFromAgentNotch"

    static func fromAgentNotch() {
        let fm = FileManager.default
        // ~/.agent-notch → ~/.opennotch (backups, cache, your original status line command).
        if fm.fileExists(atPath: oldDir.path) {
            if !fm.fileExists(atPath: Paths.appDir.path) {
                try? fm.moveItem(at: oldDir, to: Paths.appDir)
            } else {
                // Both exist: move over whatever the new folder doesn't have yet (backups, cache, status line).
                for sub in (try? fm.contentsOfDirectory(atPath: oldDir.path)) ?? [] {
                    let from = oldDir.appendingPathComponent(sub), to = Paths.appDir.appendingPathComponent(sub)
                    if !fm.fileExists(atPath: to.path) { try? fm.moveItem(at: from, to: to) }
                    else if sub == "backups", let files = try? fm.contentsOfDirectory(atPath: from.path) {
                        for f in files { try? fm.moveItem(at: from.appendingPathComponent(f), to: to.appendingPathComponent(f)) }
                    }
                }
            }
        }
        // Preferences: copy the old app's keys once, without overwriting anything already set.
        let d = UserDefaults.standard
        guard !d.bool(forKey: doneKey) else { return }
        d.set(true, forKey: doneKey)
        let domain = oldDefaults as CFString
        guard let keys = CFPreferencesCopyKeyList(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? [String] else { return }
        for key in keys where d.object(forKey: key) == nil {
            if let v = CFPreferencesCopyAppValue(key as CFString, domain) { d.set(v, forKey: key) }
        }
    }
}

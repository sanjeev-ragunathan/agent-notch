import Foundation

/// Sessions started in the Claude desktop app have their own id (local_…) and title.
/// Desktop keeps one small JSON file per session that links it to the Claude Code session id,
/// so we can open that exact session (claude://code/continue?session=local_…) and show the
/// title you see in Desktop's sidebar. Read-only; if the files move or change shape,
/// we simply fall back to bringing Claude to the front.
enum DesktopSessions {
    struct Entry { let localId: String; let title: String?; let archived: Bool }

    private static let root = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Claude/claude-code-sessions")
    private static let idPattern = #"^local_[A-Za-z0-9-]{1,64}$"#

    private static var cache: [String: (mtime: Date, cli: String?, entry: Entry?)] = [:]  // by file path
    private static var byCli: [String: Entry] = [:]
    private static var lastScan = Date.distantPast
    private static let lock = NSLock()

    /// Desktop's entry for a Claude Code session id, if there is one. Rescans at most every few seconds.
    static func entry(forCli id: String, fresh: Bool = false) -> Entry? {
        lock.lock(); defer { lock.unlock() }
        if fresh || Date().timeIntervalSince(lastScan) > 5 { scan() }
        return byCli[id]
    }

    static func deepLink(_ e: Entry) -> URL? {
        guard e.localId.range(of: idPattern, options: .regularExpression) != nil else { return nil }
        return URL(string: "claude://code/continue?session=\(e.localId)")
    }

    private static func scan() {
        lastScan = Date()
        let fm = FileManager.default
        guard let it = fm.enumerator(at: root, includingPropertiesForKeys: [.contentModificationDateKey],
                                     options: [.skipsHiddenFiles]) else { byCli = [:]; return }
        var seen = Set<String>(), map: [String: Entry] = [:]
        for case let url as URL in it where url.pathExtension == "json" && url.lastPathComponent.hasPrefix("local_") {
            let path = url.path
            seen.insert(path)
            let mtime = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            if let c = cache[path], c.mtime == mtime {
                if let cli = c.cli, let e = c.entry { map[cli] = e }
                continue
            }
            var cli: String?, entry: Entry?
            if let data = try? Data(contentsOf: url),
               let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let local = j["sessionId"] as? String, let c = j["cliSessionId"] as? String {
                cli = c
                entry = Entry(localId: local, title: (j["title"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                              archived: j["isArchived"] as? Bool ?? false)
            }
            cache[path] = (mtime, cli, entry)
            if let cli, let entry { map[cli] = entry }
        }
        cache = cache.filter { seen.contains($0.key) }
        byCli = map
    }
}

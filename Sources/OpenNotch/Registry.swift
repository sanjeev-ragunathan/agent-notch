import Foundation

/// Reads Claude Code's live session list in ~/.claude/sessions/<pid>.json.
/// Undocumented, so it is only a backup: used for first-launch state and to find
/// sessions whose hooks haven't fired yet. Read-only.
struct RegistryEntry {
    let pid: Int32
    let sessionId: String
    let cwd: String
    let name: String?
    let entrypoint: String?
    let status: String?
    let statusAt: Date?
    let startedAt: Date?
}

enum Registry {
    static func read() -> [RegistryEntry] {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: Paths.claudeSessions, includingPropertiesForKeys: nil) else { return [] }
        var out: [RegistryEntry] = []
        for f in files where f.pathExtension == "json" {
            guard let data = try? Data(contentsOf: f),
                  let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let sid = j["sessionId"] as? String else { continue }
            let pid = Int32((j["pid"] as? Int) ?? Int(f.deletingPathExtension().lastPathComponent) ?? 0)
            guard pid > 0, kill(pid, 0) == 0 else { continue } // process gone
            if OwnProcesses.contains(pid) { continue } // our own background /usage run
            func date(_ k: String) -> Date? { (j[k] as? Double).map { Date(timeIntervalSince1970: $0 / 1000) } }
            out.append(RegistryEntry(pid: pid, sessionId: sid, cwd: j["cwd"] as? String ?? "",
                                     name: j["name"] as? String, entrypoint: j["entrypoint"] as? String,
                                     status: j["status"] as? String,
                                     statusAt: date("statusUpdatedAt") ?? date("updatedAt"),
                                     startedAt: date("startedAt")))
        }
        return out
    }
}

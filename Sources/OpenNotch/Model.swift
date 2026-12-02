import Foundation

enum SessionState: String, Codable { case working, waiting, idle }

/// Why a session is waiting for you.
enum WaitKind: String, Codable {
    case done, permission, question

    var phrase: String {
        switch self {
        case .done: return "is done"
        case .permission: return "needs permission"
        case .question: return "has a question"
        }
    }
    var label: String {
        switch self {
        case .done: return "Finished · waiting for your reply"
        case .permission: return "Needs permission"
        case .question: return "Asked you a question"
        }
    }
    var word: String {
        switch self {
        case .done: return "done"
        case .permission: return "permission"
        case .question: return "question"
        }
    }
}

struct TokenCount: Codable, Equatable {
    /// input + output + cache writes + cache reads
    var total: Int = 0
    /// input + output + cache writes (no cache reads)
    var fresh: Int = 0

    static func + (a: TokenCount, b: TokenCount) -> TokenCount {
        TokenCount(total: a.total + b.total, fresh: a.fresh + b.fresh)
    }
    static func - (a: TokenCount, b: TokenCount) -> TokenCount {
        TokenCount(total: a.total - b.total, fresh: a.fresh - b.fresh)
    }
    func value(newOnly: Bool) -> Int { newOnly ? fresh : total }
}

/// Where the terminal/editor running a session lives, captured by the hook.
struct HostInfo: Equatable {
    var termProgram: String?
    var itermSessionId: String?
    var tty: String?
    var bundleId: String?
}

struct Session: Identifiable, Equatable {
    let id: String
    var cwd: String = ""
    var name: String?
    var entrypoint: String?
    var pid: Int32?
    var startedAt: Date?
    var registryStatus: String?
    var registryStatusAt: Date?
    var inRegistry = false

    var state: SessionState = .idle
    var waitKind: WaitKind?
    var waitingSince: Date?
    var activity: String = "idle"
    var lastMessage: String?
    var lastPromptAt: Date?
    var lastHookAt: Date?
    var subagents: Set<String> = []
    var host = HostInfo()

    /// The session's own name (Claude Code titles each session), if known.
    var title: String?

    /// Folder the session runs in.
    var project: String {
        let p = URL(fileURLWithPath: cwd).lastPathComponent
        return p.isEmpty ? "session" : p
    }
    /// What the UI shows: the session's name, falling back to its folder.
    var displayName: String {
        guard let t = (title ?? name)?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return project }
        return t.count > 42 ? String(t.prefix(41)) + "…" : t
    }
    /// The folder, only when it adds information beyond the name.
    var folderHint: String? { displayName == project ? nil : project }
    /// "Since you": time of your last message, with sensible fallbacks.
    var sinceYou: Date? { lastPromptAt ?? registryStatusAt ?? startedAt }

    /// Short one-word-ish status for the Compact panel.
    var shortStatus: String {
        switch state {
        case .waiting: return waitKind?.word ?? "waiting"
        case .idle: return "idle"
        case .working: return activity
        }
    }
}

enum Fmt {
    /// "8 GB", "24 GB"
    static func memory(_ bytes: UInt64) -> String { "\(Int((Double(bytes) / 1_073_741_824).rounded())) GB" }
    static func tokens(_ n: Int) -> String {
        let d = Double(n)
        if d >= 1e9 { return String(format: "%.1fB", d / 1e9) }
        if d >= 1e6 { return String(format: d >= 1e7 ? "%.1fM" : "%.2fM", d / 1e6) }
        if d >= 1e3 { return String(format: d >= 1e5 ? "%.0fk" : "%.1fk", d / 1e3) }
        return "\(n)"
    }
    static func since(_ date: Date?, now: Date = Date()) -> String {
        guard let date else { return "–" }
        let m = Int(now.timeIntervalSince(date) / 60)
        if m < 1 { return "<1m" }
        if m < 60 { return "\(m)m" }
        if m < 60 * 24 { return "\(m / 60)h \(String(format: "%02d", m % 60))m" }
        return "\(m / (60 * 24))d"
    }
}

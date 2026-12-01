import Foundation

/// One Claude Code hook event, as written by `agent-notch-hook` into ~/.agent-notch/spool/.
struct HookEvent {
    let time: Date
    let name: String
    let sessionId: String
    let json: [String: Any]
    let host: HostInfo

    var cwd: String? { json["cwd"] as? String }
    var toolName: String? { json["tool_name"] as? String }
    var toolInput: [String: Any] { json["tool_input"] as? [String: Any] ?? [:] }
    var notificationType: String? { json["notification_type"] as? String }
    var agentId: String? { json["agent_id"] as? String }
    var lastAssistantMessage: String? { json["last_assistant_message"] as? String }
}

/// Watches the spool folder and hands events to the store in the order they were written.
final class HookSpool {
    var onEvents: (([HookEvent]) -> Void)?
    private var source: DispatchSourceFileSystemObject?
    private var fd: Int32 = -1
    private let queue = DispatchQueue(label: "agentnotch.spool", qos: .userInitiated)

    func start() {
        Paths.ensureAppDirs()
        // Events written while the app was closed are stale; clear them.
        if let old = try? FileManager.default.contentsOfDirectory(at: Paths.spool, includingPropertiesForKeys: nil) {
            old.forEach { try? FileManager.default.removeItem(at: $0) }
        }
        fd = open(Paths.spool.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: .write, queue: queue)
        src.setEventHandler { [weak self] in self?.drain() }
        src.setCancelHandler { [fd] in close(fd) }
        src.resume()
        source = src
        // Safety net in case a directory event is coalesced away.
        queue.asyncAfter(deadline: .now() + 2) { [weak self] in self?.poll() }
    }

    private func poll() {
        drain()
        queue.asyncAfter(deadline: .now() + 2) { [weak self] in self?.poll() }
    }

    private func drain() {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(at: Paths.spool, includingPropertiesForKeys: [.contentModificationDateKey],
                                                     options: [.skipsHiddenFiles]) else { return }
        let files = urls.filter { $0.pathExtension == "json" }
        guard !files.isEmpty else { return }
        let dated = files.map { ($0, (try? $0.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? Date()) }
            .sorted { $0.1 < $1.1 }
        var events: [HookEvent] = []
        for (url, mtime) in dated {
            defer { try? fm.removeItem(at: url) }
            guard let data = try? Data(contentsOf: url), let ev = Self.parse(data, mtime: mtime) else { continue }
            events.append(ev)
        }
        if !events.isEmpty {
            let cb = onEvents
            DispatchQueue.main.async { cb?(events) }
        }
    }

    static func parse(_ data: Data, mtime: Date) -> HookEvent? {
        guard let wrap = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let ev = wrap["event"] as? [String: Any],
              let name = ev["hook_event_name"] as? String,
              let sid = ev["session_id"] as? String else { return nil }
        func s(_ k: String) -> String? { (wrap[k] as? String).flatMap { $0.isEmpty ? nil : $0 } }
        let host = HostInfo(termProgram: s("term"), itermSessionId: s("iterm"), tty: s("tty"), bundleId: s("bundle"))
        return HookEvent(time: mtime, name: name, sessionId: sid, json: ev, host: host)
    }
}

/// Turns a tool call into a short, human status: "editing NotchIsland.swift".
enum Activity {
    static func describe(tool: String?, input: [String: Any]) -> String {
        guard let tool else { return "working" }
        func file(_ k: String = "file_path") -> String {
            (input[k] as? String).map { URL(fileURLWithPath: $0).lastPathComponent } ?? ""
        }
        func clip(_ s: String, _ n: Int = 40) -> String {
            let one = s.replacingOccurrences(of: "\n", with: " ")
            return one.count > n ? String(one.prefix(n)) + "…" : one
        }
        switch tool {
        case "Edit", "MultiEdit", "NotebookEdit": return "editing \(file())"
        case "Write": return "writing \(file())"
        case "Read": return "reading \(file())"
        case "Bash": return "running \(clip(input["command"] as? String ?? ""))"
        case "Grep": return "searching \(clip("“\(input["pattern"] as? String ?? "")”", 30))"
        case "Glob": return "finding \(clip(input["pattern"] as? String ?? "", 30))"
        case "Task", "Agent": return "subagent: \(clip(input["description"] as? String ?? "working", 30))"
        case "WebFetch", "WebSearch": return "browsing the web"
        case "TodoWrite": return "planning"
        default:
            if tool.hasPrefix("mcp__") { return "using \(tool.split(separator: "_").dropFirst(2).first.map(String.init) ?? "a tool")" }
            return tool.lowercased()
        }
    }
}

import Foundation
import Darwin

/// Counts tokens from Claude Code transcripts (~/.claude/projects/**.jsonl).
///
/// - Reads each file once, then only the bytes appended since last time (offsets are cached),
///   so a 600 MB transcript costs nothing after the first pass.
/// - Counts tokens the same way Claude Code's `/stats` does: every saved assistant record's usage,
///   including the extra copies written while a reply streams. That's what people compare the
///   notch against, so matching it matters more than de-duplicating.
/// - Subagent transcripts (<session>/subagents/agent-*.jsonl) count towards their parent session.
final class TranscriptScanner {
    struct FileState: Codable {
        var offset: UInt64 = 0
        var sessionId: String
        var perDay: [String: TokenCount] = [:]
        /// Tokens per minute (key = minutes since 1970), kept for the last few days, so the app can
        /// add exactly what was used since Claude Code last saved its own all-time total.
        var perMinute: [Int: TokenCount]? = [:]
        var total = TokenCount()
    }
    private struct CacheFile: Codable { var version = 3; var files: [String: FileState] }

    struct Snapshot {
        var perSession: [String: TokenCount] = [:]
        var perDay: [String: TokenCount] = [:]
        var perMinute: [Int: TokenCount] = [:]
        var scanning = true

        /// Tokens written to transcripts at or after `date`.
        func tokens(since date: Date) -> TokenCount {
            let m = Int(date.timeIntervalSince1970 / 60)
            return perMinute.filter { $0.key >= m }.values.reduce(TokenCount(), +)
        }
    }

    var onUpdate: ((Snapshot) -> Void)?

    private var files: [String: FileState] = [:]
    private var recent: [String: [String: TokenCount]] = [:]
    private let queue = DispatchQueue(label: "agentnotch.transcripts", qos: .utility)
    private var watcher: FSWatcher?
    private var dirty = false
    private var scanning = true
    private var hourToDay: [Substring: String] = [:]
    private let cacheURL = Paths.cache.appendingPathComponent("tokens.json")

    private lazy var iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private lazy var dayFmt: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()

    func start() {
        queue.async { [self] in
            loadCache()
            publish()
            fullScan()
            scanning = false
            publish()
            saveCache()
            watcher = FSWatcher(path: Paths.claudeProjects.path, queue: queue) { [weak self] paths in
                self?.changed(paths)
            }
            schedulePeriodicSave()
        }
    }

    static func localDay(_ date: Date = Date()) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f.string(from: date)
    }

    // MARK: - Scanning

    private func fullScan() {
        let fm = FileManager.default
        guard let projects = try? fm.contentsOfDirectory(at: Paths.claudeProjects, includingPropertiesForKeys: nil) else { return }
        for project in projects {
            guard let items = try? fm.contentsOfDirectory(at: project, includingPropertiesForKeys: nil) else { continue }
            for item in items {
                if item.pathExtension == "jsonl" {
                    scan(path: item.path, sessionId: item.deletingPathExtension().lastPathComponent)
                } else {
                    let subs = item.appendingPathComponent("subagents")
                    if let agents = try? fm.contentsOfDirectory(at: subs, includingPropertiesForKeys: nil) {
                        for a in agents where a.pathExtension == "jsonl" {
                            scan(path: a.path, sessionId: item.lastPathComponent)
                        }
                    }
                }
            }
        }
    }

    private var pending = Set<String>()
    private var flushScheduled = false

    /// Coalesces bursts of file events (an active session appends many times a second) into one pass per second.
    private func changed(_ paths: [String]) {
        for p in paths where p.hasSuffix(".jsonl") && p.hasPrefix(Paths.claudeProjects.path) { pending.insert(p) }
        guard !pending.isEmpty, !flushScheduled else { return }
        flushScheduled = true
        queue.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self else { return }
            flushScheduled = false
            let batch = pending
            pending.removeAll()
            autoreleasepool {
                for p in batch { if let sid = Self.sessionId(for: p) { self.scan(path: p, sessionId: sid) } }
            }
            publish()
        }
    }

    static func sessionId(for path: String) -> String? {
        let url = URL(fileURLWithPath: path)
        let parent = url.deletingLastPathComponent()
        if parent.lastPathComponent == "subagents" { return parent.deletingLastPathComponent().lastPathComponent }
        return url.deletingPathExtension().lastPathComponent
    }

    private func scan(path: String, sessionId: String) {
        guard let fh = FileHandle(forReadingAtPath: path) else { return }
        defer { try? fh.close() }
        let size = (try? fh.seekToEnd()) ?? 0
        var st = files[path] ?? FileState(sessionId: sessionId)
        if size < st.offset { st = FileState(sessionId: sessionId); recent[path] = nil } // file was rewritten
        guard size > st.offset else { files[path] = st; return }
        try? fh.seek(toOffset: st.offset)

        var carry = Data()
        let chunk = 8 * 1024 * 1024
        while true {
            let more: Bool = autoreleasepool {
            guard let data = try? fh.read(upToCount: chunk), !data.isEmpty else { return false }
            var buf = carry
            buf.append(data)
            var consumed = 0
            buf.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
                guard let base = raw.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
                let n = raw.count
                var start = 0
                while start < n {
                    guard let nl = memchr(base + start, 0x0A, n - start) else { break }
                    let end = UnsafeRawPointer(nl).assumingMemoryBound(to: UInt8.self) - base
                    processLine(base + start, end - start, path: path, state: &st)
                    start = end + 1
                }
                consumed = start
            }
            st.offset += UInt64(consumed)
            carry = consumed < buf.count ? buf.subdata(in: consumed..<buf.count) : Data()
            return carry.count <= 64 * 1024 * 1024 // pathological line; stop and retry later
            }
            if !more { break }
        }
        // Per-minute counts are only needed for the last few days.
        let oldest = Int(Date().timeIntervalSince1970 / 60) - 3 * 24 * 60
        st.perMinute = st.perMinute?.filter { $0.key >= oldest }
        files[path] = st
        dirty = true
    }

    private static let needleUsage = Array("\"usage\"".utf8)
    private static let needleAssistant = Array("\"assistant\"".utf8)

    private func contains(_ p: UnsafePointer<UInt8>, _ n: Int, _ needle: [UInt8]) -> Bool {
        needle.withUnsafeBytes { nb in memmem(p, n, nb.baseAddress, nb.count) != nil }
    }

    private func processLine(_ p: UnsafePointer<UInt8>, _ n: Int, path: String, state: inout FileState) {
        guard n > 20, n < 8_000_000,
              contains(p, n, Self.needleUsage), contains(p, n, Self.needleAssistant) else { return }
        let data = Data(bytes: p, count: n)
        guard let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              j["type"] as? String == "assistant",
              let m = j["message"] as? [String: Any],
              let u = m["usage"] as? [String: Any] else { return }
        func i(_ k: String) -> Int { (u[k] as? NSNumber)?.intValue ?? 0 }
        let fresh = i("input_tokens") + i("output_tokens") + i("cache_creation_input_tokens")
        let tc = TokenCount(total: fresh + i("cache_read_input_tokens"), fresh: fresh)
        let id = (m["id"] as? String) ?? (j["requestId"] as? String) ?? (j["uuid"] as? String) ?? UUID().uuidString
        let ts = j["timestamp"] as? String
        let day = dayString(ts)
        let minute = ts.flatMap { iso.date(from: $0) }.map { Int($0.timeIntervalSince1970 / 60) }

        _ = id
        let delta = tc // every record counts, like Claude Code's /stats

        state.total = state.total + delta
        state.perDay[day] = (state.perDay[day] ?? TokenCount()) + delta
        if let minute, Double(minute * 60) > Date().timeIntervalSince1970 - 3 * 86400 {
            var pm = state.perMinute ?? [:]
            pm[minute] = (pm[minute] ?? TokenCount()) + delta
            state.perMinute = pm
        }
    }

    private func dayString(_ ts: String?) -> String {
        guard let ts, ts.count >= 13 else { return Self.localDay() }
        let hourKey = ts.prefix(13) // "2026-11-30T15" – local day only changes per UTC hour
        if let d = hourToDay[hourKey] { return d }
        let d = iso.date(from: ts).map { dayFmt.string(from: $0) } ?? String(ts.prefix(10))
        hourToDay[hourKey] = d
        return d
    }

    // MARK: - Output

    private func publish() {
        var snap = Snapshot()
        for f in files.values {
            snap.perSession[f.sessionId] = (snap.perSession[f.sessionId] ?? TokenCount()) + f.total
            for (day, c) in f.perDay { snap.perDay[day] = (snap.perDay[day] ?? TokenCount()) + c }
            for (m, c) in f.perMinute ?? [:] { snap.perMinute[m] = (snap.perMinute[m] ?? TokenCount()) + c }
        }
        snap.scanning = scanning
        let cb = onUpdate
        DispatchQueue.main.async { cb?(snap) }
    }

    // MARK: - Cache

    private func loadCache() {
        guard let data = try? Data(contentsOf: cacheURL),
              let c = try? JSONDecoder().decode(CacheFile.self, from: data), c.version == 3 else { return } // older cache (different counting): rescan once
        files = c.files
    }

    private func saveCache() {
        guard dirty else { return }
        dirty = false
        if let data = try? JSONEncoder().encode(CacheFile(files: files)) {
            try? data.write(to: cacheURL, options: .atomic)
        }
    }

    private func schedulePeriodicSave() {
        queue.asyncAfter(deadline: .now() + 60) { [weak self] in
            self?.saveCache()
            self?.schedulePeriodicSave()
        }
    }

    func flush() { queue.sync { saveCache() } }
}

/// All-time totals from Claude Code's own daily stats cache (undocumented, read-only).
struct StatsCache {
    var total = TokenCount()
    var lastDay: String?
    /// When Claude Code last wrote the file: its total covers everything up to this moment.
    var savedAt: Date?
    /// Claude Code's per-day totals (all tokens), keyed "yyyy-MM-dd".
    var daily: [String: Int] = [:]

    static func read() -> StatsCache? {
        guard let data = try? Data(contentsOf: Paths.claudeStatsCache),
              let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let usage = j["modelUsage"] as? [String: [String: Any]] else { return nil }
        var s = StatsCache()
        for (_, u) in usage {
            func i(_ k: String) -> Int { (u[k] as? NSNumber)?.intValue ?? 0 }
            let fresh = i("inputTokens") + i("outputTokens") + i("cacheCreationInputTokens")
            s.total = s.total + TokenCount(total: fresh + i("cacheReadInputTokens"), fresh: fresh)
        }
        s.lastDay = j["lastComputedDate"] as? String
        for d in j["dailyModelTokens"] as? [[String: Any]] ?? [] {
            guard let date = d["date"] as? String, let byModel = d["tokensByModel"] as? [String: Any] else { continue }
            s.daily[date] = byModel.values.reduce(0) { $0 + ((($1 as? NSNumber)?.intValue) ?? 0) }
        }
        s.savedAt = (try? Paths.claudeStatsCache.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        return s
    }
}

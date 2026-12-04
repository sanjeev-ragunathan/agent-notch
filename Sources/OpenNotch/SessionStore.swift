import Foundation
import AppKit

/// The single source of truth the UI draws from. Merges hook events (primary),
/// Claude Code's live session list (backup), transcripts (tokens), limits and CPU/GPU.
@MainActor
final class SessionStore: ObservableObject {
    @Published private(set) var sessions: [String: Session] = [:]
    @Published private(set) var tokensBySession: [String: TokenCount] = [:]
    @Published private(set) var today = TokenCount()
    @Published private(set) var allTime = TokenCount()
    @Published private(set) var scanning = true
    @Published private(set) var limits = Limits()
    @Published private(set) var cpu: Double?
    @Published private(set) var gpu: Double?
    @Published private(set) var ram: Double?
    @Published private(set) var now = Date()
    @Published private(set) var hooksSeen = false

    // UI state shared by the bar and the panel
    @Published var isOpen = false
    /// The display the panel is open on (a display key); nil before it's first opened.
    @Published private(set) var openDisplay: String?
    /// Which display to open on when none is given (menu, shortcut): set by the window controller.
    var pickDisplay: () -> String? = { nil }
    @Published var noteSessionId: String?
    @Published var focusId: String?
    @Published var fanned = false
    @Published var hoverId: String?
    @Published private(set) var celebrateUntil = Date.distantPast

    let settings = AppSettings.shared
    private let scanner = TranscriptScanner()
    private let spool = HookSpool()
    private let stats = SystemStats()
    private var perDay: [String: TokenCount] = [:]
    private var lastSnapshot = TranscriptScanner.Snapshot()
    private var statsCache: StatsCache?
    private var timer: Timer?
    private var tickCount = 0
    private var noteUntil = Date.distantPast


    func start() {
        statsCache = StatsCache.read()
        scanner.onUpdate = { [weak self] snap in self?.apply(snap) }
        scanner.start()
        spool.onEvents = { [weak self] evs in self?.apply(evs) }
        spool.start()
        refreshRegistry()
        limits = Limits.read()
        UsageProbe.shared.onSaved = { [weak self] in
            guard let self else { return }
            let l = Limits.read(); if l != self.limits { self.limits = l }
        }
        if wantsFreshLimits { UsageProbe.shared.request(after: 2) }
        _ = stats.cpuPercent()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    func stop() { scanner.flush() }

    /// Only publishes when something visible changed, so SwiftUI isn't redrawing the bar for nothing.
    private func tick() {
        tickCount += 1
        let date = Date()
        // The clock only matters while the panel is open ("since you" times).
        if isOpen || tickCount % 30 == 0 { now = date }
        if tickCount % 2 == 0 {
            refreshRegistry()
            // Only measure what's on screen: in the bar, or a meter in the open panel.
            let bar = Set(settings.left + settings.right)
            let open = isOpen ? Set(settings.meters) : []
            if bar.contains(.cpu) || open.contains(.cpu), let c = stats.cpuPercent(), Int(c) != cpu.map(Int.init) { cpu = c }
            if bar.contains(.gpu) || open.contains(.gpu), let g = stats.gpuPercent(), Int(g) != gpu.map(Int.init) { gpu = g }
            if bar.contains(.ram) || open.contains(.ram), let r = stats.ramPercent(), Int(r) != ram.map(Int.init) { ram = r }
        }
        if tickCount % 5 == 0 { let l = Limits.read(); if l != limits { limits = l } }
        // Long turns without a reply yet still use up the limits: refresh every 5 minutes meanwhile.
        if tickCount % 300 == 0, wantsFreshLimits, sessions.values.contains(where: { $0.state == .working }) {
            UsageProbe.shared.request(after: 0)
        } // cheap; keeps up with Claude Code refreshing its cache
        if tickCount % 10 == 0 { // pick up Claude Code's refreshed total as soon as it saves it
            let saved = (try? Paths.claudeStatsCache.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            if saved != statsCache?.savedAt { statsCache = StatsCache.read(); recomputeTotals() }
        }
        // Optionally, finished sessions you haven't opened settle to idle after a while (Settings).
        let clearAfter = TimeInterval(settings.doneClearsAfter * 60)
        for (id, s) in sessions where clearAfter > 0 && s.state == .waiting && s.waitKind == .done {
            if let since = s.waitingSince, date.timeIntervalSince(since) > clearAfter {
                sessions[id]?.state = .idle
                sessions[id]?.waitKind = nil
            }
        }
        if noteSessionId != nil, date > noteUntil { noteSessionId = nil }
        if date < celebrateUntil.addingTimeInterval(1.5), date > celebrateUntil { objectWillChange.send() } // end the hop
    }

    // MARK: - Derived

    var visibleSessions: [Session] {
        let order: [SessionState: Int] = [.waiting: 0, .working: 1, .idle: 2]
        let hide = settings.hideIdleAfter
        return sessions.values
            .filter { s in
                guard s.state == .idle, hide > 0, let t = s.sinceYou else { return true }
                return now.timeIntervalSince(t) < Double(hide * 60)
            }
            .sorted {
                if order[$0.state]! != order[$1.state]! { return order[$0.state]! < order[$1.state]! }
                return tokens(for: $0) > tokens(for: $1)
            }
    }
    var waiting: [Session] { visibleSessions.filter { $0.state == .waiting } }
    var working: [Session] { visibleSessions.filter { $0.state == .working } }
    var idle: [Session] { visibleSessions.filter { $0.state == .idle } }
    var subagentCount: Int { sessions.values.filter { $0.state == .working }.reduce(0) { $0 + $1.subagents.count } }

    var mood: MascotState {
        if now < celebrateUntil { return .done }
        if sessions.values.contains(where: { $0.state == .working }) { return .working }
        if sessions.values.contains(where: { $0.state == .waiting }) { return .waiting }
        return .idle
    }

    func tokens(for s: Session) -> Int { (tokensBySession[s.id] ?? TokenCount()).value(newOnly: settings.newTokensOnly) }
    var allTimeValue: Int { allTime.value(newOnly: settings.newTokensOnly) }
    var todayValue: Int { today.value(newOnly: settings.newTokensOnly) }

    // MARK: - Tokens

    private func apply(_ snap: TranscriptScanner.Snapshot) {
        tokensBySession = snap.perSession
        perDay = snap.perDay
        lastSnapshot = snap
        scanning = snap.scanning
        recomputeTotals()
    }

    /// All-time, computed the way Claude Code's `/stats` does: its saved totals for every day
    /// before its last save day, plus a live count from the transcripts from that day on.
    /// (Its saved "today" is a partial snapshot, so it's replaced by the live count.)
    /// Without its stats file: the transcripts alone.
    private func recomputeTotals() {
        today = perDay[TranscriptScanner.localDay()] ?? TokenCount()
        if let sc = statsCache, let last = sc.lastDay, !sc.daily.isEmpty {
            let saved = sc.daily.filter { $0.key < last }.values.reduce(0, +)
            let live = perDay.filter { $0.key >= last }.values.reduce(TokenCount(), +)
            // "New tokens only" has no per-day split in Claude Code's file: use its total + tokens since it saved.
            let fresh = sc.total.fresh + (sc.savedAt.map { lastSnapshot.tokens(since: $0).fresh } ?? 0)
            allTime = TokenCount(total: saved + live.total, fresh: fresh)
        } else if let sc = statsCache, let saved = sc.savedAt {
            allTime = sc.total + lastSnapshot.tokens(since: saved)
        } else if let sc = statsCache, let last = sc.lastDay {
            allTime = perDay.filter { $0.key > last }.values.reduce(sc.total, +)
        } else {
            allTime = perDay.values.reduce(TokenCount(), +)
        }
    }

    // MARK: - Registry (backup source)

    private func refreshRegistry() {
        let entries = Registry.read()
        var live = Set<String>()
        var next = sessions
        var finished: [Session] = []
        for e in entries {
            live.insert(e.sessionId)
            var s = next[e.sessionId] ?? Session(id: e.sessionId)
            if !e.cwd.isEmpty { s.cwd = e.cwd }
            s.name = e.name; s.entrypoint = e.entrypoint; s.pid = e.pid
            if let n = e.name, !n.isEmpty { s.title = n }
            // Desktop sessions: use the title shown in Claude's sidebar.
            if e.entrypoint == "claude-desktop", let t = DesktopSessions.entry(forCli: e.sessionId)?.title { s.title = t }
            s.startedAt = e.startedAt; s.registryStatus = e.status; s.registryStatusAt = e.statusAt
            s.inRegistry = true
            // Use the registry when no hook has reported this session, or when it is newer than the last hook.
            let registryIsNewer: Bool = {
                guard let hookAt = s.lastHookAt else { return true }
                guard let at = e.statusAt else { return false }
                return at > hookAt.addingTimeInterval(3)
            }()
            if registryIsNewer {
                if e.status == "busy" {
                    if s.state != .working {
                        s.state = .working; s.waitKind = nil
                        if s.activity == "idle" { s.activity = "working" }
                        s.lastPromptAt = e.statusAt ?? Date() // it started working because you sent something
                    }
                } else if s.state == .working {
                    // busy → idle: it finished. That needs a look from you.
                    s.state = .waiting; s.waitKind = .done; s.waitingSince = e.statusAt ?? Date(); s.activity = "idle"
                    finished.append(s)
                }
            }
            next[e.sessionId] = s
        }
        for (id, s) in next {
            if s.inRegistry && !live.contains(id) { next[id] = nil; continue }
            if !s.inRegistry, let t = s.lastHookAt, Date().timeIntervalSince(t) > 6 * 3600 { next[id] = nil }
        }
        if next != sessions { sessions = next } // publish only real changes
        for s in finished { announce(s, celebrate: true) }
    }

    // MARK: - Hook events (primary source)

    private func apply(_ events: [HookEvent]) {
        hooksSeen = true
        for ev in events { apply(ev) }
    }

    private func apply(_ ev: HookEvent) {
        if ev.name == "SessionEnd" {
            sessions[ev.sessionId] = nil
            if focusId == ev.sessionId { focusId = nil }
            return
        }
        var s = sessions[ev.sessionId] ?? Session(id: ev.sessionId)
        let before = s.state
        s.lastHookAt = ev.time
        if let cwd = ev.cwd, !cwd.isEmpty { s.cwd = cwd }
        if let t = ev.json["session_title"] as? String, !t.isEmpty { s.title = t }
        if ev.host.termProgram != nil || ev.host.bundleId != nil { s.host = ev.host }

        switch ev.name {
        case "SessionStart":
            if s.state != .working { s.state = .idle; s.activity = "idle" }
        case "UserPromptSubmit":
            s.state = .working; s.waitKind = nil; s.activity = "thinking"
            s.lastPromptAt = ev.time
        case "PreToolUse":
            s.state = .working; s.waitKind = nil
            s.activity = Activity.describe(tool: ev.toolName, input: ev.toolInput)
        case "PermissionRequest":
            s.state = .waiting; s.waitKind = .permission; s.waitingSince = ev.time
            let what = Activity.describe(tool: ev.toolName, input: ev.toolInput)
            if let cmd = ev.toolInput["command"] as? String {
                s.lastMessage = "Wants to run: \(cmd)"
            } else {
                s.lastMessage = "Wants permission for: \(what)"
            }
        case "Notification":
            switch ev.notificationType ?? "" {
            case "permission_prompt":
                if s.waitKind != .permission {
                    s.state = .waiting; s.waitKind = .permission; s.waitingSince = ev.time
                    s.lastMessage = (ev.json["message"] as? String) ?? s.lastMessage
                }
            case "idle_prompt", "agent_needs_input", "elicitation_dialog":
                if s.state != .waiting {
                    s.state = .waiting; s.waitKind = .question; s.waitingSince = ev.time
                }
            default: break
            }
        case "Stop":
            s.state = .waiting; s.waitingSince = ev.time
            s.lastMessage = ev.lastAssistantMessage ?? s.lastMessage
            let trimmed = (s.lastMessage ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            s.waitKind = trimmed.hasSuffix("?") ? .question : .done
        case "SubagentStart":
            if let a = ev.agentId { s.subagents.insert(a) }
        case "SubagentStop":
            if let a = ev.agentId { s.subagents.remove(a) }
        default: break
        }
        sessions[ev.sessionId] = s
        if before != .waiting && s.state == .waiting { announce(s, celebrate: before == .working) }
        // A reply just finished somewhere: its usage is counted, so fetch fresh limits.
        if ev.name == "Stop" && wantsFreshLimits { UsageProbe.shared.request(after: 3) }
    }

    private func announce(_ s: Session, celebrate: Bool) {
        if celebrate { celebrateUntil = Date().addingTimeInterval(2.2) }
        if settings.attnMode == .note && !isOpen {
            noteSessionId = s.id
            noteUntil = Date().addingTimeInterval(6)
        }
        if settings.sound { NSSound(named: "Tink")?.play() }
    }

    // MARK: - Actions

    /// Open on this display (nil = any display, e.g. snapshots).
    func openHere(_ display: String?) -> Bool {
        isOpen && (display == nil || openDisplay == nil || openDisplay == display)
    }
    /// Clicking a bar on another display moves the panel there.
    func toggleOpen(on display: String? = nil) {
        if openHere(display) { setOpen(false) } else { setOpen(true, on: display) }
    }
    /// Limits are on screen (bar or panel) and fresh ones are wanted (Settings).
    var wantsFreshLimits: Bool {
        guard settings.freshLimits else { return false }
        // Split up so CI's compiler can type-check it in time.
        let bar: Set<BarItem> = Set(settings.left).union(settings.right)
        if bar.contains(.h5) || bar.contains(.wk) { return true }
        let meters: [Meter] = settings.meters
        return meters.contains(.h5) || meters.contains(.wk)
    }

    func setOpen(_ open: Bool, on display: String? = nil) {
        if open { openDisplay = display ?? pickDisplay() }
        if open, wantsFreshLimits, Date().timeIntervalSince(limits.asOf ?? .distantPast) > 60 {
            UsageProbe.shared.request(after: 0)
        }
        isOpen = open
        if open { noteSessionId = nil; now = Date() } else { fanned = false }
    }
    func openFromNote() {
        guard let id = noteSessionId else { return }
        focusId = id
        settings.layout = .stack
        setOpen(true)
    }
    func session(_ id: String?) -> Session? { id.flatMap { sessions[$0] } }

    /// Jump to a session. Opening a finished one counts as having seen it, so it leaves "Needs you".
    func open(_ s: Session) {
        SessionOpener.open(s)
        if var cur = sessions[s.id], cur.state == .waiting, cur.waitKind == .done {
            cur.state = .idle; cur.waitKind = nil
            sessions[s.id] = cur
        }
        if focusId == s.id { focusId = nil }
        setOpen(false)
    }

    /// Used by the demo mode to show what the app looks like with activity.
    func injectDemo() {
        let names = ["opennotch", "web-app", "api-gateway", "notes", "landing"]
        for (i, n) in names.enumerated() {
            var s = Session(id: "demo-\(i)")
            s.cwd = "/demo/\(n)"
            s.title = ["Notch bar polish", "Fix login tests", "Rate limiter", "Weekly summary notes", "Hero section v2"][i]
            s.state = i < 3 ? .working : .waiting
            s.waitKind = i == 3 ? .done : (i == 4 ? .permission : nil)
            s.waitingSince = Date().addingTimeInterval(-Double(i) * 60)
            s.activity = ["editing NotchIsland.swift", "running npm test", "reading 14 files", "", ""][i]
            s.lastMessage = i == 3 ? "Done. I updated the meeting notes and pushed to main. Anything else?" : (i == 4 ? "Wants to run: git push origin feat/hero" : nil)
            s.lastPromptAt = Date().addingTimeInterval(-Double(3 + i * 4) * 60)
            s.subagents = i == 0 ? ["a", "b"] : []
            s.lastHookAt = Date()
            sessions[s.id] = s
            tokensBySession[s.id] = TokenCount(total: [182_340, 312_900, 88_410, 64_210, 30_150][i], fresh: 9_000)
        }
        var idle = Session(id: "demo-5")
        idle.cwd = "/demo/scratch"; idle.lastPromptAt = Date().addingTimeInterval(-95 * 60); idle.lastHookAt = Date()
        sessions[idle.id] = idle
        allTime = TokenCount(total: 21_604_000_000, fresh: 952_000_000)
        today = TokenCount(total: 1_243_870, fresh: 120_000)
        limits = Limits(fiveHour: LimitWindow(usedPercent: 38, resetsAt: Date().addingTimeInterval(7200)),
                        weekly: LimitWindow(usedPercent: 29, resetsAt: Date().addingTimeInterval(86400 * 3)),
                        source: "status line", asOf: Date().addingTimeInterval(-120))
        cpu = 26; gpu = 9; ram = 62
        scanning = false
    }
}

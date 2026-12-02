import SwiftUI

/// What drops down when you click the bar: Stack + Focus, or Compact.
struct PanelView: View {
    @ObservedObject var store: SessionStore
    @ObservedObject var settings: AppSettings

    var body: some View {
        let g = GlassStyle.of(settings.glass)
        VStack(alignment: .leading, spacing: 0) {
            if settings.showHeader { HeaderRow(store: store, g: g) }
            switch settings.layout {
            case .stack: StackFocusView(store: store, settings: settings, g: g)
            case .compact: CompactView(store: store, settings: settings, g: g)
            }
            if !settings.meters.isEmpty {
                if settings.layout == .stack { UsageStrip(store: store, meters: settings.meters, g: g) } else { UsageLine(store: store, meters: settings.meters, g: g) }
            }
            HStack {
                Text(store.scanning ? "Counting tokens…" : (settings.layout == .stack ? "Click a waiting card to focus it" : "Click a session to jump to it"))
                Spacer()
                Text("⌥⌘N")
            }
            .font(.system(size: 10.5)).foregroundStyle(g.sub)
            .padding(.top, 10).padding(.horizontal, 4)
        }
        .padding(.horizontal, 14)
        .padding(.top, 6)
        .padding(.bottom, 12)
        .foregroundStyle(g.fg)
    }
}

// MARK: - Shared pieces

struct SectionHeader: View {
    var dot: AnyView
    var title: String
    var g: GlassStyle
    var trailing: AnyView? = nil
    var body: some View {
        HStack(spacing: 6) {
            dot
            Text(title.uppercased()).font(.system(size: 10.5, weight: .semibold)).kerning(0.8)
            Spacer()
            if let trailing { trailing }
        }
        .foregroundStyle(g.sub)
        .padding(.horizontal, 4).padding(.top, 12).padding(.bottom, 6)
    }
}

struct HeaderRow: View {
    @ObservedObject var store: SessionStore
    var g: GlassStyle
    var body: some View {
        HStack(spacing: 12) {
            MascotView(state: store.mood, size: 36, busy: store.working.count)
            VStack(alignment: .leading, spacing: 2) {
                Text(headline).font(.system(size: 19, weight: .medium, design: .serif))
                Text("\(Fmt.tokens(store.allTimeValue)) tokens all-time · \(store.subagentCount) subagents").font(.system(size: 12)).foregroundStyle(g.sub)
            }
        }
        .padding(.horizontal, 4).padding(.vertical, 6)
    }
    var headline: String {
        let w = store.working.count, a = store.waiting.count
        if w > 0 { return "\(w) session\(w == 1 ? "" : "s") working" + (a > 0 ? ", \(a) waiting" : "") }
        if a > 0 { return "\(a) waiting for you" }
        return "All quiet"
    }
}

struct Chip: View {
    let session: Session
    var store: SessionStore
    var g: GlassStyle
    var color: Color
    var dim = false
    var body: some View {
        Button { store.open(session) } label: {
            HStack(spacing: 6) {
                Text(session.displayName).font(.system(size: 12)).lineLimit(1)
                if session.state == .working && !session.subagents.isEmpty {
                    Text("\(session.subagents.count)").font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(Palette.sub)
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(Capsule().fill(Palette.sub.opacity(0.14)))
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(Capsule().fill(g.cell))
            .opacity(dim ? 0.7 : 1)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help([session.folderHint.map { "in \($0)" }, session.state == .working ? session.activity : nil].compactMap { $0 }.joined(separator: " · "))
    }
}

// MARK: - Stack + Focus

struct StackFocusView: View {
    @ObservedObject var store: SessionStore
    @ObservedObject var settings: AppSettings
    var g: GlassStyle

    var body: some View {
        let waiting = store.waiting
        let focus = waiting.first { $0.id == store.focusId }
        VStack(alignment: .leading, spacing: 0) {
            if waiting.isEmpty {
                Text("Nothing needs you right now.")
                    .font(.system(size: 13)).foregroundStyle(g.sub)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14).padding(.vertical, 11)
                    .background(RoundedRectangle(cornerRadius: 14).fill(g.cell))
                    .padding(.top, 6)
            } else {
                SectionHeader(dot: AnyView(Dot(color: Palette.wait, glow: true)), title: "Needs you · \(waiting.count)", g: g,
                              trailing: (focus == nil && waiting.count > 1) ? AnyView(fanButton) : nil)
                if let focus {
                    FocusCard(session: focus, store: store, g: g, next: waiting.first { $0.id != focus.id })
                    let others = waiting.filter { $0.id != focus.id }
                    if !others.isEmpty {
                        HStack(spacing: 6) {
                            Text("Also waiting:").font(.system(size: 11.5)).foregroundStyle(g.sub)
                            ForEach(others.prefix(4)) { s in
                                Button { store.focusId = s.id } label: {
                                    Text(s.displayName).font(.system(size: 11.5))
                                        .padding(.horizontal, 8).padding(.vertical, 3)
                                        .background(Capsule().fill(g.cell))
                                }.buttonStyle(.plain)
                            }
                        }
                        .padding(.top, 8).padding(.horizontal, 4)
                    }
                } else if store.fanned {
                    VStack(spacing: 6) { ForEach(waiting) { card($0) } }
                } else {
                    // The cards behind are as tall as the front one and peek out below it,
                    // so it reads as a stack whatever the front card's height.
                    card(waiting[0])
                        .background(alignment: .top) {
                            ZStack(alignment: .top) {
                                if waiting.count > 2 { ghost(0.06).padding(.horizontal, 20).offset(y: 12) }
                                if waiting.count > 1 { ghost(0.09).padding(.horizontal, 10).offset(y: 6) }
                            }
                        }
                        .padding(.bottom, waiting.count > 2 ? 12 : (waiting.count > 1 ? 6 : 0))
                }
            }

            let running = store.working
            if !running.isEmpty {
                SectionHeader(dot: AnyView(Dot(color: Palette.run, glow: true)),
                              title: "Running · \(running.count)" + (store.subagentCount > 0 ? "   ◦ \(store.subagentCount) subagents" : ""), g: g)
                FlowLayout(spacing: 5) {
                    ForEach(running.prefix(14)) { Chip(session: $0, store: store, g: g, color: Palette.run) }
                    if running.count > 14 { Text("+\(running.count - 14) more").font(.system(size: 12)).foregroundStyle(g.sub).padding(4) }
                }
            }
            let idle = store.idle
            if !idle.isEmpty {
                SectionHeader(dot: AnyView(Dot(color: Color(hex: 0x6F7279))), title: "Idle · \(idle.count)", g: g)
                FlowLayout(spacing: 5) {
                    ForEach(idle.prefix(10)) { Chip(session: $0, store: store, g: g, color: Color(hex: 0x6F7279), dim: true) }
                    if idle.count > 10 { Text("+\(idle.count - 10) more").font(.system(size: 12)).foregroundStyle(g.sub).padding(4) }
                }
            }
        }
    }

    private var fanButton: some View {
        Button(store.fanned ? "Stack" : "Show all") { store.fanned.toggle() }
            .buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(g.sub)
    }

    /// A card waiting behind the front one: solid like it, with a fainter tint.
    private func ghost(_ tint: Double) -> some View {
        RoundedRectangle(cornerRadius: 16).fill(Palette.wait.opacity(tint))
            .background(RoundedRectangle(cornerRadius: 16).fill(g.dark ? Color(hex: 0x111113) : Color(hex: 0xF4F1EC)))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Palette.wait.opacity(0.14)))
    }

    private func card(_ s: Session) -> some View {
        Button { store.focusId = s.id; store.fanned = false } label: {
            HStack(spacing: 10) {
                MascotView(state: .waiting, size: 27, phase: s.id.hashValue & 15)
                VStack(alignment: .leading, spacing: 1) {
                    Text(s.displayName).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    HStack(spacing: 4) {
                        Text(s.waitKind?.label ?? "Waiting").foregroundStyle(Palette.wait)
                        if let f = s.folderHint { Text("· \(f)").foregroundStyle(g.sub) }
                    }
                    .font(.system(size: 11.5)).lineLimit(1)
                }
                Spacer()
                Text(Fmt.since(s.sinceYou, now: store.now)).font(.system(size: 12, weight: .medium, design: .rounded)).foregroundStyle(g.sub)
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(g.sub)
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 16).fill(Palette.wait.opacity(0.13)).background(RoundedRectangle(cornerRadius: 16).fill(g.dark ? Color(hex: 0x141416) : .white)))
            .contentShape(RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
    }
}

struct FocusCard: View {
    let session: Session
    @ObservedObject var store: SessionStore
    var g: GlassStyle
    var next: Session?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                MascotView(state: .waiting, size: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text(session.displayName).font(.system(size: 18, weight: .medium, design: .serif)).lineLimit(2)
                    HStack(spacing: 4) {
                        Text(session.waitKind?.label ?? "Waiting").foregroundStyle(Palette.wait)
                        if let f = session.folderHint { Text("· \(f)").foregroundStyle(g.sub) }
                    }
                    .font(.system(size: 12)).lineLimit(1)
                }
                Spacer()
                Button { store.focusId = nil } label: {
                    Image(systemName: "xmark").font(.system(size: 11, weight: .semibold)).frame(width: 24, height: 24)
                        .background(Circle().fill(g.cell))
                }.buttonStyle(.plain).foregroundStyle(g.sub).help("Close focus")
            }
            if let msg = session.lastMessage, !msg.isEmpty {
                Text(MarkdownPreview.attributed(msg))
                    .font(.system(size: 13.5, design: .serif))
                    .lineLimit(7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12).padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 12).fill(g.fg.opacity(0.06)))
                    .textSelection(.enabled)
            }
            HStack(spacing: 14) {
                Text("\(Fmt.since(session.sinceYou, now: store.now)) since your last message")
                Text("\(Fmt.tokens(store.tokens(for: session))) tokens")
                if let app = SessionOpener.appName(for: session) { Text("in \(app)") }
            }
            .font(.system(size: 11.5, weight: .medium, design: .rounded)).foregroundStyle(g.sub)
            HStack {
                Button { store.open(session) } label: {
                    Text("Open in \(SessionOpener.appName(for: session) ?? "its app")")
                        .font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 12).padding(.vertical, 5)
                        .background(Capsule().fill(g.fg))
                        .foregroundStyle(g.dark ? Color.black : Color.white)
                }.buttonStyle(.plain)
                Spacer()
                if let next {
                    Button("Next: \(next.displayName) ›") { store.focusId = next.id }
                        .buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(g.sub)
                }
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 18).fill(Palette.wait.opacity(0.10))
                .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Palette.wait.opacity(0.28)))
        )
    }
}

// MARK: - Compact

struct CompactView: View {
    @ObservedObject var store: SessionStore
    @ObservedObject var settings: AppSettings
    var g: GlassStyle

    var body: some View {
        let list = store.visibleSessions
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 9) {
                Color.clear.frame(width: 8)
                Text("SESSION").frame(maxWidth: .infinity, alignment: .leading)
                Text("NOW").frame(width: 118, alignment: .leading)
                Text("TOKENS").frame(width: 52, alignment: .trailing)
                Text("SINCE YOU").lineLimit(1).fixedSize().frame(width: 64, alignment: .trailing)
            }
            .font(.system(size: 9.5, weight: .semibold)).foregroundStyle(g.sub)
            .padding(.horizontal, 6).padding(.top, 6).padding(.bottom, 4)

            if list.isEmpty {
                Text("No Claude Code sessions open.").font(.system(size: 12.5)).foregroundStyle(g.sub).padding(8)
            }
            ForEach(Array(list.prefix(16).enumerated()), id: \.element.id) { i, s in
                if i > 0 && list[i - 1].state != s.state {
                    Rectangle().fill(g.line).frame(height: 1).padding(.horizontal, 6).padding(.vertical, 3)
                }
                Row(s: s, store: store, g: g)
            }
            if list.count > 16 {
                Text("+\(list.count - 16) more").font(.system(size: 11.5)).foregroundStyle(g.sub).padding(6)
            }
        }
    }

    struct Row: View {
        let s: Session
        @ObservedObject var store: SessionStore
        var g: GlassStyle
        private var hover: Bool { store.hoverId == s.id }
        var body: some View {
            Button { store.open(s) } label: {
                HStack(spacing: 9) {
                    Dot(color: color, glow: s.state != .idle, size: 6).frame(width: 8)
                    HStack(spacing: 4) {
                        Text(s.displayName).font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
                        if s.state == .working && !s.subagents.isEmpty {
                            Text("+\(s.subagents.count)").font(.system(size: 10.5, weight: .semibold, design: .rounded)).foregroundStyle(Palette.sub)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Text(s.shortStatus).font(.system(size: 11, weight: s.state == .waiting ? .semibold : .regular))
                        .foregroundStyle(s.state == .waiting ? Palette.wait : g.sub)
                        .lineLimit(1).truncationMode(.tail)
                        .frame(width: 118, alignment: .leading)
                    Text(Fmt.tokens(store.tokens(for: s))).font(.system(size: 11, weight: .semibold, design: .rounded).monospacedDigit())
                        .frame(width: 52, alignment: .trailing)
                    Text(Fmt.since(s.sinceYou, now: store.now)).font(.system(size: 11, design: .rounded).monospacedDigit()).foregroundStyle(g.sub)
                        .frame(width: 64, alignment: .trailing)
                }
                .padding(.horizontal, 6).frame(height: 27)
                .background(RoundedRectangle(cornerRadius: 8).fill(hover ? g.cell : .clear))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { inside in
                if inside { store.hoverId = s.id } else if store.hoverId == s.id { store.hoverId = nil }
            }
            .help([s.folderHint.map { "in \($0)" }, s.state == .working ? s.activity : s.lastMessage.map(MarkdownPreview.plain)].compactMap { $0 }.joined(separator: " · "))
        }
        var color: Color { s.state == .working ? Palette.run : s.state == .waiting ? Palette.wait : Color(hex: 0x6F7279) }
    }
}

// MARK: - Usage

struct UsageStrip: View {
    @ObservedObject var store: SessionStore
    var meters: [Meter]
    var g: GlassStyle
    var body: some View {
        VStack(spacing: 6) {
            Rectangle().fill(g.line).frame(height: 1)
            HStack(alignment: .top, spacing: 14) {
                ForEach(meters) { m in
                    switch m {
                    case .h5: meter("5-hour used", store.limits.fiveHour.map { Double($0.used) }, Palette.h5, sub: store.limits.fiveHour?.resetText)
                    case .wk: meter("Weekly used", store.limits.weekly.map { Double($0.used) }, Palette.wk, sub: store.limits.weekly?.resetText)
                    case .cpu: meter("CPU used", store.cpu, Palette.run, sub: "all apps")
                    case .gpu: meter("GPU used", store.gpu, Color(hex: 0xC49BFF), sub: "all apps")
                    case .ram: meter("RAM used", store.ram, Color(hex: 0x5AC8C8), sub: Fmt.memory(ProcessInfo.processInfo.physicalMemory))
                    }
                }
            }
            .padding(.horizontal, 4).padding(.top, 4)
            // Where the limits come from; only when a limit is showing.
            if meters.contains(.h5) || meters.contains(.wk) {
                Text(sourceLine).font(.system(size: 10)).foregroundStyle(g.sub).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 4)
            }
        }
        .padding(.top, 12)
    }
    var sourceLine: String {
        let l = store.limits
        guard l.source != "none" else { return "Limits: no data yet. They appear after your next Claude Code reply in a terminal." }
        let line = "Limits from \(l.source), updated \(Fmt.since(l.asOf, now: store.now)) ago"
        // With background refresh off, only a terminal Claude Code session keeps them fresh (the
        // desktop app and editor extensions don't run status lines), so say so once they're old.
        guard !store.settings.freshLimits, let at = l.asOf, store.now.timeIntervalSince(at) > 30 * 60 else { return line }
        return line + ". They refresh while Claude Code runs in a terminal."
    }
    /// Percent used, with a bar that turns red past 85%.
    func meter(_ title: String, _ v: Double?, _ c: Color, sub: String?) -> some View {
        let pct = max(0, min(100, v ?? 0))
        let color = pct >= 85 ? Color(hex: 0xFF5F57) : c
        return VStack(alignment: .leading, spacing: 3) {
            Text(title.uppercased()).font(.system(size: 9.5, weight: .semibold)).foregroundStyle(g.sub).lineLimit(1)
            Text(v.map { "\(Int($0.rounded()))%" } ?? "–").font(.system(size: 13, weight: .semibold, design: .rounded).monospacedDigit())
            GeometryReader { p in
                ZStack(alignment: .leading) {
                    Capsule().fill(g.fg.opacity(0.14))
                    Capsule().fill(color).frame(width: p.size.width * CGFloat(pct) / 100)
                }
            }.frame(height: 3)
            if let sub, !sub.isEmpty {
                Text(sub).font(.system(size: 10)).foregroundStyle(g.sub).lineLimit(1).minimumScaleFactor(0.8)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct UsageLine: View {
    @ObservedObject var store: SessionStore
    var meters: [Meter]
    var g: GlassStyle
    var body: some View {
        VStack(spacing: 6) {
            Rectangle().fill(g.line).frame(height: 1)
            HStack(spacing: 6) {
                ForEach(Array(meters.enumerated()), id: \.element) { i, m in
                    if i > 0 { Text("·") }
                    switch m {
                    case .h5: part("5h used", store.limits.fiveHour.map { "\($0.used)%" })
                    case .wk: part("week", store.limits.weekly.map { "\($0.used)%" })
                    case .cpu: part("cpu", store.cpu.map { "\(Int($0))%" })
                    case .gpu: part("gpu", store.gpu.map { "\(Int($0))%" })
                    case .ram: part("ram", store.ram.map { "\(Int($0))%" })
                    }
                }
                Spacer()
            }
            .font(.system(size: 11, design: .rounded)).foregroundStyle(g.sub)
            .padding(.horizontal, 6)
        }
        .padding(.top, 8)
    }
    func part(_ l: String, _ v: String?) -> some View {
        HStack(spacing: 4) { Text(l); Text(v ?? "–").fontWeight(.semibold).foregroundStyle(g.fg) }
    }
}

// MARK: - Flow layout for chips

struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? 500
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, widest: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0 && x + s.width > maxW { x = 0; y += rowH + spacing; rowH = 0 }
            x += s.width + spacing
            rowH = max(rowH, s.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: min(maxW, widest), height: y + rowH)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > bounds.minX && x + s.width > bounds.maxX { x = bounds.minX; y += rowH + spacing; rowH = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            rowH = max(rowH, s.height)
        }
    }
}

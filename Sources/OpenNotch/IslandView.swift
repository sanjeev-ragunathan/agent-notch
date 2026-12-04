import SwiftUI

/// Size of the physical notch on the screen we draw on. Without one, either a drawn notch
/// (solid black, flush with the top edge, a small gap where a camera would be) or a floating pill.
struct NotchGeometry: Equatable {
    var hasNotch: Bool
    var notchWidth: CGFloat
    var barHeight: CGFloat
    var topOffset: CGFloat
    /// Which edge it hugs. Only `.top` uses the physical notch.
    var edge: DockEdge = .top

    /// Gap left in the middle on the bottom and side edges (there's no camera there).
    static let edgeGap: CGFloat = 22
    static let sideGap: CGFloat = 4

    /// Width of the pretend camera gap on displays without a notch.
    static let drawnNotchWidth: CGFloat = 72

    static func of(_ screen: NSScreen, noNotch: NoNotchStyle = .notch, edge: DockEdge = .top) -> NotchGeometry {
        if edge != .top {
            return NotchGeometry(hasNotch: true, notchWidth: edge.vertical ? sideGap : edgeGap, barHeight: 32, topOffset: 0, edge: edge)
        }
        let top = screen.safeAreaInsets.top
        if top > 0 {
            let l = screen.auxiliaryTopLeftArea?.width ?? 0
            let r = screen.auxiliaryTopRightArea?.width ?? 0
            let w = screen.frame.width - l - r
            return NotchGeometry(hasNotch: true, notchWidth: w > 50 ? w : 186, barHeight: top, topOffset: 0)
        }
        let menuBar = screen.frame.maxY - screen.visibleFrame.maxY
        if noNotch == .notch {
            // Drawn like a real notch: attached to the top edge, as tall as the menu bar.
            return NotchGeometry(hasNotch: true, notchWidth: drawnNotchWidth, barHeight: max(menuBar, 24), topOffset: 0)
        }
        return NotchGeometry(hasNotch: false, notchWidth: 6, barHeight: 30, topOffset: max(menuBar, 24) + 6)
    }
}


/// How the shape closes; the contents use the same curve so they fold away with it.
let closeCurve: Animation = .smooth(duration: 0.34)

extension AnyTransition {
    /// Panel and note content: appear once the black shape has mostly grown (a short fade and
    /// a 6 pt drop). On the way out they shrink back into the bar together with the shape, on
    /// the same curve, fading as they go, so the whole thing folds away as one piece.
    static var contentReveal: AnyTransition { contentReveal(from: .top) }

    /// The same reveal, sliding out from whichever edge the island hugs.
    static func contentReveal(from edge: DockEdge) -> AnyTransition {
        func off(_ d: CGFloat) -> CGSize {
            switch edge {
            case .top: return CGSize(width: 0, height: -d)
            case .bottom: return CGSize(width: 0, height: d)
            case .left: return CGSize(width: -d, height: 0)
            case .right: return CGSize(width: d, height: 0)
            }
        }
        let toward: UnitPoint
        switch edge {
        case .top: toward = .top
        case .bottom: toward = .bottom
        case .left: toward = .leading
        case .right: toward = .trailing
        }
        return .asymmetric(
            // A touch behind the shape on the way in, a touch ahead of it on the way out.
            insertion: .opacity.combined(with: .offset(off(6)))
                .animation(.easeOut(duration: 0.26).delay(0.2)),
            // Scale toward the edge on the shape's own curve; the fade is a little quicker
            // so nothing shows outside the shape as it narrows.
            removal: AnyTransition.scale(scale: 0.35, anchor: toward).animation(closeCurve)
                .combined(with: AnyTransition.opacity.animation(.easeOut(duration: 0.12)))
        )
    }
}

/// Which part of the island a child view is, so the layout can place it.
enum IslandRole { case background, left, right, note, panel }
private struct RoleKey: LayoutValueKey { static let defaultValue: IslandRole = .background }

/// Places the bar's two wings exactly either side of the camera, and sizes the black
/// background to whatever is showing: snug around the wings when closed, wider for the
/// drop-down note, widest for the panel. Measures its children directly, so it fits any
/// notch width and any display scaling.
struct IslandFrameLayout: Layout {
    var notchWidth: CGFloat
    var barHeight: CGFloat
    var top: CGFloat
    var panelWidth: CGFloat
    /// Open: the panel sets the shape. Closed: the panel may still be fading out, so it keeps
    /// its spot (no jumping) but no longer counts toward the shape.
    var open: Bool
    var edge: DockEdge = .top
    /// Where the bar's centre sits along the edge (nil = the middle).
    var anchor: CGFloat? = nil
    /// Wrapped around the physical notch: exactly there, never nudged.
    var pinned = false
    private let margin: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: proposal.width ?? 820, height: proposal.height ?? 720)
    }

    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        if edge.vertical { placeOnSide(in: b, subviews: subviews); return }
        func sub(_ r: IslandRole) -> Slot? {
            guard let s = subviews.first(where: { $0[RoleKey.self] == r }) else { return nil }
            return Slot(base: s, bounds: b, flip: edge == .bottom)
        }
        let minWing: CGFloat = 14
        let L = max(minWing, sub(.left)?.sizeThatFits(.unspecified).width ?? 0)
        let R = max(minWing, sub(.right)?.sizeThatFits(.unspecified).width ?? 0)
        let n = notchWidth, y0 = b.minY + top
        var cx = anchor.map { b.minX + $0 } ?? b.midX
        if !pinned { cx = min(max(cx, b.minX + margin + n / 2 + L), b.maxX - margin - n / 2 - R) }
        // The note or panel opens centred under the bar, nudged inward near a corner.
        func across(_ w: CGFloat) -> CGFloat { min(max(cx - w / 2, b.minX + margin), b.maxX - margin - w) }
        var lo = cx - n / 2 - L, hi = cx + n / 2 + R
        var extraH: CGFloat = 0

        if let p = sub(.panel) {
            let w = max(panelWidth, n + 2 * max(L, R))
            let h = p.sizeThatFits(ProposedViewSize(width: w, height: nil)).height
            let x = across(w)
            p.place(at: CGPoint(x: x, y: y0 + barHeight), proposal: ProposedViewSize(width: w, height: h))
            if open { lo = min(lo, x); hi = max(hi, x + w); extraH = h }
        }
        if let note = sub(.note) {
            let s = note.sizeThatFits(.unspecified)
            // At least as wide as the bar, so the shape stays one even block.
            let w = max(s.width, n + 2 * max(L, R))
            let x = across(w)
            note.place(at: CGPoint(x: x + (w - s.width) / 2, y: y0 + barHeight), proposal: ProposedViewSize(s))
            if !open { lo = min(lo, x); hi = max(hi, x + w); extraH = s.height }
        }
        sub(.left)?.place(at: CGPoint(x: cx - n / 2 - L, y: y0), proposal: ProposedViewSize(width: L, height: barHeight))
        sub(.right)?.place(at: CGPoint(x: cx + n / 2, y: y0), proposal: ProposedViewSize(width: R, height: barHeight))
        sub(.background)?.place(at: CGPoint(x: lo, y: y0), proposal: ProposedViewSize(width: hi - lo, height: barHeight + extraH))
    }

    /// Bottom edge: lay out exactly as on top, then flip each frame vertically within the bounds.
    private struct Slot {
        let base: LayoutSubview
        let bounds: CGRect
        let flip: Bool
        func sizeThatFits(_ p: ProposedViewSize) -> CGSize { base.sizeThatFits(p) }
        func place(at pt: CGPoint, proposal: ProposedViewSize) {
            guard flip else { base.place(at: pt, proposal: proposal); return }
            let h = proposal.height ?? base.sizeThatFits(proposal).height
            base.place(at: CGPoint(x: pt.x, y: bounds.minY + bounds.maxY - pt.y - h), proposal: proposal)
        }
    }

    /// Left and right edges: the bar's two groups stack above and below a small gap, the tab
    /// is as wide as its widest piece, and the note and panel slide out sideways.
    private func placeOnSide(in b: CGRect, subviews: Subviews) {
        func sub(_ r: IslandRole) -> LayoutSubview? { subviews.first { $0[RoleKey.self] == r } }
        let ls = sub(.left)?.sizeThatFits(.unspecified) ?? .zero
        let rs = sub(.right)?.sizeThatFits(.unspecified) ?? .zero
        let tab = max(36, ls.width, rs.width)
        let n = notchWidth
        let L = max(14, ls.height), R = max(14, rs.height)
        let cy = min(max(anchor.map { b.minY + $0 } ?? b.midY, b.minY + margin + n / 2 + L), b.maxY - margin - n / 2 - R)
        let toLeft = edge == .left
        // x of something `depth` wide that starts `inset` away from the edge
        func x(_ inset: CGFloat, _ depth: CGFloat) -> CGFloat { toLeft ? b.minX + inset : b.maxX - inset - depth }

        // The tab: first group above the gap, second below, like the two sides of the camera.
        var top = cy - n / 2 - L, bottom = cy + n / 2 + R
        let mid = (top + bottom) / 2
        var outward: CGFloat = 0
        // The note or panel slides out beside the tab, centred on it (kept on screen).
        func beside(_ v: LayoutSubview, _ size: CGSize, counts: Bool) {
            let h = min(size.height, b.height - 16)
            let y = min(max(mid - h / 2, b.minY + margin), b.maxY - margin - h)
            v.place(at: CGPoint(x: x(tab, size.width), y: y), proposal: ProposedViewSize(width: size.width, height: h))
            guard counts else { return }
            top = min(top, y); bottom = max(bottom, y + h)
            outward = size.width
        }
        if let p = sub(.panel) {
            beside(p, CGSize(width: panelWidth, height: p.sizeThatFits(ProposedViewSize(width: panelWidth, height: nil)).height), counts: open)
        }
        if let note = sub(.note) {
            beside(note, note.sizeThatFits(.unspecified), counts: !open)
        }
        sub(.left)?.place(at: CGPoint(x: x(0, tab), y: cy - n / 2 - L), proposal: ProposedViewSize(width: tab, height: L))
        sub(.right)?.place(at: CGPoint(x: x(0, tab), y: cy + n / 2), proposal: ProposedViewSize(width: tab, height: R))
        sub(.background)?.place(at: CGPoint(x: x(0, tab + outward), y: top),
                                proposal: ProposedViewSize(width: tab + outward, height: bottom - top))
    }
}

/// The whole thing: bar around the camera, the drop-down note, and the panel.
/// One black shape that hugs its contents when closed and widens when it has more to say.
struct IslandView: View {
    @ObservedObject var store: SessionStore
    @ObservedObject var settings: AppSettings
    @ObservedObject var placement: Placement
    var onRect: (CGRect) -> Void = { _ in }
    var snapshot = false
    /// The display this bar is on (nil in snapshots).
    var display: String?

    private var geo: NotchGeometry { placement.geo }

    init(store: SessionStore, settings: AppSettings, placement: Placement, display: String? = nil, onRect: @escaping (CGRect) -> Void = { _ in }) {
        self.store = store
        self.display = display
        self.settings = settings
        self.placement = placement
        self.onRect = onRect
    }

    /// Fixed geometry, centred (snapshots).
    init(store: SessionStore, settings: AppSettings, geo: NotchGeometry, snapshot: Bool = false) {
        self.store = store
        self.settings = settings
        self.placement = Placement(geo: geo)
        self.snapshot = snapshot
    }

    private var panelWidth: CGFloat { settings.layout == .stack ? 520 : 440 }

    var body: some View {
        let open = store.openHere(display)
        let note = open ? nil : store.session(store.noteSessionId)
        let glass = GlassStyle.of(settings.glass)
        let radius: CGFloat = open ? 28 : (note != nil ? 20 : (geo.hasNotch ? 13 : geo.barHeight / 2))

        IslandFrameLayout(notchWidth: geo.notchWidth, barHeight: geo.barHeight, top: geo.topOffset,
                          panelWidth: panelWidth, open: open, edge: geo.edge,
                          anchor: placement.layoutAnchor, pinned: placement.onNotch) {
            background(open: open, glass: glass, radius: radius)
                .contentShape(Rectangle())
                .onTapGesture { if !open || settings.openOn == .click { store.toggleOpen(on: display) } }
                .simultaneousGesture(drag, including: open ? .subviews : .all)
                .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }, action: { onRect($0) })
                .layoutValue(key: RoleKey.self, value: .background)
            wing(settings.left, open: open, trailing: true)
                .layoutValue(key: RoleKey.self, value: .left)
            wing(settings.right, open: open, trailing: false)
                .layoutValue(key: RoleKey.self, value: .right)
            if let note {
                NoteRow(session: note, side: geo.edge.vertical) { store.openFromNote() }
                    .transition(.contentReveal(from: geo.edge))
                    .layoutValue(key: RoleKey.self, value: .note)
            }
            if open {
                PanelView(store: store, settings: settings)
                    .contentShape(Rectangle())
                    .onTapGesture {} // empty panel space shouldn't close it
                    .padding(geo.edge == .bottom ? .bottom : .top, geo.edge.vertical ? 10 : 0)
                    .padding(geo.edge == .bottom ? .top : .bottom, geo.edge == .bottom ? 8 : 0)
                    // Fade the panel as one picture. Otherwise each layer fades on its own and
                    // stacked ones (the Needs you cards: solid base, tint, ghost cards behind)
                    // add up, so they show up early and linger after the rest has gone.
                    .compositingGroup()
                    .transition(.contentReveal(from: geo.edge))
                    .layoutValue(key: RoleKey.self, value: .panel)
            }
        }
        // Opening: a lively spring. Closing: a calm ease with no bounce; the contents shrink
        // into the bar along with it.
        .animation(open ? .spring(response: 0.45, dampingFraction: 0.86) : closeCurve, value: open)
        .animation(note != nil ? .spring(response: 0.45, dampingFraction: 0.86) : .smooth(duration: 0.3), value: note?.id)
        .animation(.spring(response: 0.4, dampingFraction: 0.9), value: settings.left)
        .animation(.spring(response: 0.4, dampingFraction: 0.9), value: settings.right)
        .environment(\.colorScheme, .dark)
    }

    /// Drag the bar along its edge. It needs a few points of movement first, so clicks still
    /// open it. Grabbing the bar while the panel is open (hover users) closes the panel and drags.
    private var drag: some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .global)
            .onChanged { v in
                guard !snapshot else { return }
                if !placement.dragging && store.openHere(display) { store.setOpen(false) }
                placement.drag(by: geo.edge.vertical ? v.translation.height : v.translation.width)
            }
            .onEnded { _ in placement.endDrag() }
    }

    private func background(open: Bool, glass: GlassStyle, radius: CGFloat) -> some View {
        // Glass and black are both always present and cross-fade, so the colour never
        // snaps while the shape is still large.
        // Every layer is flexible, so the shape is exactly the size the layout gives it
        // (the fixed-height top fade lives in an overlay and can't stretch it).
        ZStack(alignment: .top) {
            Group {
                if !snapshot { VisualEffect(material: glass.dark ? .hudWindow : .popover) }
                glass.tint
            }
            .opacity(open ? 1 : 0)
            Color.black.opacity(open ? 0 : 1)
        }
        // Black leaves quickly as it opens, and comes back only as it's nearly closed, so you
        // never see a big black block grow or shrink.
        .animation(open ? .easeOut(duration: 0.18) : .easeIn(duration: 0.3), value: open)
        .overlay(alignment: fadeAlignment) {
            // The edge it hugs stays black, so the open panel grows out of the bar (and the notch).
            LinearGradient(colors: [.black, .black, .black.opacity(0)], startPoint: fadeStart, endPoint: fadeEnd)
                .frame(width: geo.edge.vertical ? 64 : nil, height: geo.edge.vertical ? nil : geo.barHeight + 22)
                .opacity(open && geo.hasNotch ? 1 : 0)
                .allowsHitTesting(false)
        }
        // With a notch: flush with the bezel. Without one: a free-floating capsule / rounded panel.
        .clipShape(geo.edge != .top ? AnyShape(EdgeShape(edge: geo.edge, radius: radius))
                   : geo.hasNotch ? AnyShape(NotchShape(bottomRadius: radius, shoulder: 10))
                   : AnyShape(RoundedRectangle(cornerRadius: open ? 22 : geo.barHeight / 2, style: .continuous)))
        .overlay {
            if !geo.hasNotch && !open {
                RoundedRectangle(cornerRadius: geo.barHeight / 2, style: .continuous).stroke(.white.opacity(0.1))
            }
        }
        .shadow(color: .black.opacity(open ? 0.45 : 0), radius: 24, y: geo.edge == .bottom ? -14 : 14)
    }

    private var fadeAlignment: Alignment {
        switch geo.edge { case .top: return .top; case .bottom: return .bottom; case .left: return .leading; case .right: return .trailing }
    }
    private var fadeStart: UnitPoint {
        switch geo.edge { case .top: return .top; case .bottom: return .bottom; case .left: return .leading; case .right: return .trailing }
    }
    private var fadeEnd: UnitPoint {
        switch geo.edge { case .top: return .bottom; case .bottom: return .top; case .left: return .trailing; case .right: return .leading }
    }

    @ViewBuilder
    private func wing(_ items: [BarItem], open: Bool, trailing: Bool) -> some View {
        if geo.edge.vertical { sideWing(items, open: open, above: trailing) } else { barWing(items, open: open, trailing: trailing) }
    }

    /// On the left or right edge: pieces stacked, centred in the tab.
    private func sideWing(_ items: [BarItem], open: Bool, above: Bool) -> some View {
        let shown = items.filter { visible($0, open: open) }
        return VStack(spacing: 9) {
            ForEach(shown) { BarItemView(item: $0, store: store, settings: settings) }
        }
        .padding(.top, shown.isEmpty ? 0 : (above ? 12 : 9))
        .padding(.bottom, shown.isEmpty ? 0 : (above ? 9 : 12))
        .padding(.horizontal, shown.isEmpty ? 0 : 8)
        .fixedSize()
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .onTapGesture { if !open || settings.openOn == .click { store.toggleOpen(on: display) } }
        .simultaneousGesture(drag)
    }

    private func barWing(_ items: [BarItem], open: Bool, trailing: Bool) -> some View {
        let shown = items.filter { visible($0, open: open) }
        return HStack(spacing: 9) {
            ForEach(shown) { BarItemView(item: $0, store: store, settings: settings) }
        }
        .padding(.leading, shown.isEmpty ? 0 : (trailing ? 12 : 9))
        .padding(.trailing, shown.isEmpty ? 0 : (trailing ? 9 : 12))
        .fixedSize()
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture { if !open || settings.openOn == .click { store.toggleOpen(on: display) } }
        .simultaneousGesture(drag)
    }

    private func visible(_ item: BarItem, open: Bool) -> Bool {
        switch item {
        case .attn: return !open && settings.attnMode == .bar && !store.waiting.isEmpty
        case .run: return !store.working.isEmpty || store.waiting.isEmpty
        case .wait: return !store.waiting.isEmpty
        case .subs: return store.subagentCount > 0
        default: return true
        }
    }
}


struct BarItemView: View {
    let item: BarItem
    @ObservedObject var store: SessionStore
    @ObservedObject var settings: AppSettings

    private let num = Font.system(size: 13, weight: .semibold, design: .rounded).monospacedDigit()
    private let label = Font.system(size: 9.5, weight: .semibold).smallCaps()

    var body: some View {
        switch item {
        case .mascot:
            MascotView(state: store.mood, size: 24, busy: store.working.count)
        case .run:
            let n = store.working.count
            count(n, dot: Dot(color: n > 0 ? Palette.run : .gray, glow: n > 0))
                .foregroundStyle(n > 0 ? Palette.barText : Palette.barDim)
        case .wait:
            count(store.waiting.count, dot: Dot(color: Palette.wait, glow: true))
        case .subs:
            count(store.subagentCount, dot: RingDot(color: Palette.sub))
        case .attn:
            if let s = store.waiting.first {
                HStack(spacing: 5) {
                    Text(s.displayName).font(.system(size: 12.5, weight: .semibold))
                    Text(s.waitKind?.phrase ?? "needs you").font(.system(size: 12.5)).foregroundStyle(Palette.wait)
                    if store.waiting.count > 1 {
                        Text("+\(store.waiting.count - 1)").font(.system(size: 11, weight: .semibold, design: .rounded)).foregroundStyle(Palette.barDim)
                    }
                }
            }
        case .tokens:
            Text(Fmt.tokens(store.allTimeValue)).font(num)
        case .today:
            labelled("today", Fmt.tokens(store.todayValue))
        case .h5:
            limit("5h", store.limits.fiveHour, Palette.h5)
        case .wk:
            limit("wk", store.limits.weekly, Palette.wk)
        case .cpu:
            labelled("cpu", store.cpu.map { "\(Int($0))%" } ?? "–")
        case .gpu:
            labelled("gpu", store.gpu.map { "\(Int($0))%" } ?? "–")
        case .ram:
            labelled("ram", store.ram.map { "\(Int($0))%" } ?? "–")
        case .beads:
            Beads(sessions: store.visibleSessions)
        }
    }

    private func count(_ n: Int, dot: some View) -> some View {
        HStack(spacing: 5) { dot; Text("\(n)").font(num) }
    }
    private func labelled(_ l: String, _ v: String) -> some View {
        HStack(spacing: 4) {
            Text(l.uppercased()).font(.system(size: 9.5, weight: .semibold)).foregroundStyle(Palette.barDim)
            Text(v).font(num)
        }
    }
    private func limit(_ l: String, _ w: LimitWindow?, _ c: Color) -> some View {
        HStack(spacing: 4) {
            MiniRing(fraction: Double(w?.used ?? 0) / 100, color: c).frame(width: 13, height: 13)
            Text(l.uppercased()).font(.system(size: 9.5, weight: .semibold)).foregroundStyle(Palette.barDim)
            Text(w.map { "\($0.used)%" } ?? "–").font(num)
        }
    }
}

struct Dot: View {
    var color: Color
    var glow = false
    var size: CGFloat = 7
    var body: some View {
        Circle().fill(color).frame(width: size, height: size)
            .shadow(color: glow ? color.opacity(0.8) : .clear, radius: 3.5)
    }
}

struct RingDot: View {
    var color: Color
    var body: some View { Circle().strokeBorder(color, lineWidth: 2).frame(width: 8, height: 8) }
}

struct MiniRing: View {
    var fraction: Double
    var color: Color
    var line: CGFloat = 2.4
    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.18), lineWidth: line)
            Circle().trim(from: 0, to: max(0, min(1, fraction)))
                .stroke(color, style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
    }
}

struct Beads: View {
    var sessions: [Session]
    var body: some View {
        let cols = Int(ceil(Double(max(sessions.count, 1)) / 2))
        Grid(horizontalSpacing: 3, verticalSpacing: 3) {
            ForEach(0..<2, id: \.self) { row in
                GridRow {
                    ForEach(0..<cols, id: \.self) { c in
                        let i = c * 2 + row
                        if i < sessions.count {
                            Circle().fill(color(sessions[i].state)).frame(width: 5, height: 5)
                        } else {
                            Color.clear.frame(width: 5, height: 5)
                        }
                    }
                }
            }
        }
    }
    private func color(_ s: SessionState) -> Color {
        switch s { case .working: return Palette.run; case .waiting: return Palette.wait; case .idle: return Color(hex: 0x45474C) }
    }
}

/// The bar grows a line taller to name the session that just finished or needs you.
struct NoteRow: View {
    let session: Session
    var side = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                MascotView(state: .waiting, size: 20)
                Text(session.displayName).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                Text(session.waitKind?.phrase ?? "needs you").font(.system(size: 13)).foregroundStyle(Palette.wait)
                Text("Click to see").font(.system(size: 11.5)).foregroundStyle(Palette.barDim).padding(.leading, 4)
            }
            .padding(.horizontal, side ? 14 : 18)
            .padding(.top, side ? 10 : 2)
            .padding(.bottom, side ? 10 : 11)
            .fixedSize()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

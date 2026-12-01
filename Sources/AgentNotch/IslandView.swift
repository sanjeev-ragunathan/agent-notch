import SwiftUI

/// Size of the physical notch on the screen we draw on. Without one, either a drawn notch
/// (solid black, flush with the top edge, a small gap where a camera would be) or a floating pill.
struct NotchGeometry: Equatable {
    var hasNotch: Bool
    var notchWidth: CGFloat
    var barHeight: CGFloat
    var topOffset: CGFloat

    /// Width of the pretend camera gap on displays without a notch.
    static let drawnNotchWidth: CGFloat = 72

    static func of(_ screen: NSScreen, noNotch: NoNotchStyle = .notch) -> NotchGeometry {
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


extension AnyTransition {
    /// Panel and note content: appear only once the black shape has mostly grown
    /// (a short fade and a 6 pt drop), and disappear quickly before it shrinks back.
    static var contentReveal: AnyTransition {
        .asymmetric(
            insertion: .opacity.combined(with: .offset(y: -6))
                .animation(.easeOut(duration: 0.22).delay(0.16)),
            removal: .opacity.combined(with: .offset(y: -4)).animation(.easeIn(duration: 0.12))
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
    var panelWidth: CGFloat?

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: proposal.width ?? 820, height: proposal.height ?? 720)
    }

    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        func sub(_ r: IslandRole) -> LayoutSubview? { subviews.first { $0[RoleKey.self] == r } }
        let minWing: CGFloat = 14
        let L = max(minWing, sub(.left)?.sizeThatFits(.unspecified).width ?? 0)
        let R = max(minWing, sub(.right)?.sizeThatFits(.unspecified).width ?? 0)
        let cx = b.midX, n = notchWidth, y0 = b.minY + top
        var side: CGFloat?
        var extraH: CGFloat = 0

        if let pw = panelWidth, let p = sub(.panel) {
            let w = max(pw, n + 2 * max(L, R))
            side = (w - n) / 2
            let h = p.sizeThatFits(ProposedViewSize(width: w, height: nil)).height
            p.place(at: CGPoint(x: cx - w / 2, y: y0 + barHeight), proposal: ProposedViewSize(width: w, height: h))
            extraH = h
        } else if let note = sub(.note) {
            let s = note.sizeThatFits(.unspecified)
            side = max(L, R, (s.width - n) / 2)
            note.place(at: CGPoint(x: cx - s.width / 2, y: y0 + barHeight), proposal: ProposedViewSize(s))
            extraH = s.height
        }
        sub(.left)?.place(at: CGPoint(x: cx - n / 2 - L, y: y0), proposal: ProposedViewSize(width: L, height: barHeight))
        sub(.right)?.place(at: CGPoint(x: cx + n / 2, y: y0), proposal: ProposedViewSize(width: R, height: barHeight))
        let lw = side ?? L, rw = side ?? R
        sub(.background)?.place(at: CGPoint(x: cx - n / 2 - lw, y: y0),
                                proposal: ProposedViewSize(width: lw + n + rw, height: barHeight + extraH))
    }
}

/// The whole thing: bar around the camera, the drop-down note, and the panel.
/// One black shape that hugs its contents when closed and widens when it has more to say.
struct IslandView: View {
    @ObservedObject var store: SessionStore
    @ObservedObject var settings: AppSettings
    var geo: NotchGeometry
    var onRect: (CGRect) -> Void = { _ in }
    var snapshot = false

    private var panelWidth: CGFloat { settings.layout == .stack ? 520 : 440 }

    var body: some View {
        let open = store.isOpen
        let note = open ? nil : store.session(store.noteSessionId)
        let glass = GlassStyle.of(settings.glass)
        let radius: CGFloat = open ? 28 : (note != nil ? 20 : (geo.hasNotch ? 13 : geo.barHeight / 2))

        IslandFrameLayout(notchWidth: geo.notchWidth, barHeight: geo.barHeight, top: geo.topOffset,
                          panelWidth: open ? panelWidth : nil) {
            background(open: open, glass: glass, radius: radius)
                .contentShape(Rectangle())
                .onTapGesture { if !open || settings.openOn == .click { store.toggleOpen() } }
                .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }, action: { onRect($0) })
                .layoutValue(key: RoleKey.self, value: .background)
            wing(settings.left, open: open, trailing: true)
                .layoutValue(key: RoleKey.self, value: .left)
            wing(settings.right, open: open, trailing: false)
                .layoutValue(key: RoleKey.self, value: .right)
            if let note {
                NoteRow(session: note) { store.openFromNote() }
                    .transition(.contentReveal)
                    .layoutValue(key: RoleKey.self, value: .note)
            }
            if open {
                PanelView(store: store, settings: settings)
                    .contentShape(Rectangle())
                    .onTapGesture {} // empty panel space shouldn't close it
                    .transition(.contentReveal)
                    .layoutValue(key: RoleKey.self, value: .panel)
            }
        }
        // Opening: a lively spring. Closing: a calm ease with no bounce, so it settles into the notch.
        .animation(open ? .spring(response: 0.45, dampingFraction: 0.86) : .smooth(duration: 0.34), value: open)
        .animation(note != nil ? .spring(response: 0.45, dampingFraction: 0.86) : .smooth(duration: 0.3), value: note?.id)
        .animation(.spring(response: 0.4, dampingFraction: 0.9), value: settings.left)
        .animation(.spring(response: 0.4, dampingFraction: 0.9), value: settings.right)
        .environment(\.colorScheme, .dark)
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
        .overlay(alignment: .top) {
            LinearGradient(colors: [.black, .black, .black.opacity(0)], startPoint: .top, endPoint: .bottom)
                .frame(height: geo.barHeight + 22)
                .opacity(open && geo.hasNotch ? 1 : 0) // only needed to blend into the physical notch
                .allowsHitTesting(false)
        }
        // With a notch: flush with the bezel. Without one: a free-floating capsule / rounded panel.
        .clipShape(geo.hasNotch ? AnyShape(NotchShape(bottomRadius: radius, shoulder: 10))
                                : AnyShape(RoundedRectangle(cornerRadius: open ? 22 : geo.barHeight / 2, style: .continuous)))
        .overlay {
            if !geo.hasNotch && !open {
                RoundedRectangle(cornerRadius: geo.barHeight / 2, style: .continuous).stroke(.white.opacity(0.1))
            }
        }
        .shadow(color: .black.opacity(open ? 0.45 : 0), radius: 24, y: 14)
    }

    private func wing(_ items: [BarItem], open: Bool, trailing: Bool) -> some View {
        let shown = items.filter { visible($0, open: open) }
        return HStack(spacing: 9) {
            ForEach(shown) { BarItemView(item: $0, store: store, settings: settings) }
        }
        .padding(.leading, shown.isEmpty ? 0 : (trailing ? 12 : 9))
        .padding(.trailing, shown.isEmpty ? 0 : (trailing ? 9 : 12))
        .fixedSize()
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture { if !open || settings.openOn == .click { store.toggleOpen() } }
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
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                MascotView(state: .waiting, size: 20)
                Text(session.displayName).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                Text(session.waitKind?.phrase ?? "needs you").font(.system(size: 13)).foregroundStyle(Palette.wait)
                Text("Click to see").font(.system(size: 11.5)).foregroundStyle(Palette.barDim).padding(.leading, 4)
            }
            .padding(.horizontal, 18)
            .padding(.top, 2)
            .padding(.bottom, 11)
            .fixedSize()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

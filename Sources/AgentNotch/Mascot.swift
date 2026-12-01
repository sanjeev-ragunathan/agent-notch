import SwiftUI
import AppKit

enum MascotState { case working, waiting, idle, done }

/// Bit: an original pixel character on an 18×16 grid, animated frame by frame.
/// Working: types with alternating arms, sparks rise. Waiting: waves, "!" overhead.
/// Done: double hop and confetti. Idle: grey, eyes shut, slow breath.
///
/// Frames are pre-rendered once into tiny 18×16 bitmaps and swapped on a plain layer
/// (nearest-neighbour scaling), so animating costs almost no CPU.
struct MascotView: View {
    var state: MascotState
    var size: CGFloat = 24
    /// More sessions working → faster typing.
    var busy: Int = 1
    var phase: Int = 0

    var body: some View {
        Group {
            if Bit.snapshotMode {
                Image(decorative: BitFrames.image(state: state, t: 3 + phase, fast: busy > 5), scale: 1)
                    .interpolation(.none).resizable()
            } else {
                BitLayer(state: state, fast: busy > 5, phase: phase)
            }
        }
        .frame(width: size, height: size * 16 / 18)
        .accessibilityLabel("Agent Notch mascot, \(String(describing: state))")
    }
}

private struct BitLayer: NSViewRepresentable {
    var state: MascotState
    var fast: Bool
    var phase: Int
    func makeNSView(context: Context) -> BitLayerView { BitLayerView() }
    func updateNSView(_ v: BitLayerView, context: Context) { v.configure(state: state, fast: fast, phase: phase) }
}

final class BitLayerView: NSView {
    private var state: MascotState = .idle
    private var fast = false
    private var phase = 0
    private var t = 0
    private var timer: Timer?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.magnificationFilter = .nearest
        layer?.contentsGravity = .resizeAspect
    }
    required init?(coder: NSCoder) { fatalError() }

    func configure(state: MascotState, fast: Bool, phase: Int) {
        let changed = state != self.state || fast != self.fast || timer == nil
        self.state = state; self.fast = fast; self.phase = phase
        if changed { restart() }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { timer?.invalidate(); timer = nil } else { restart() }
    }

    private func restart() {
        timer?.invalidate()
        guard window != nil else { return }
        draw()
        if ProcessInfo.processInfo.environment["AGENT_NOTCH_STILL"] != nil { return }
        // 8 fps while active; idle needs ~1 frame a second.
        let interval = state == .idle ? 1.0 : 0.125
        let tm = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.t += self.state == .idle ? 8 : 1
            self.draw()
        }
        RunLoop.main.add(tm, forMode: .common)
        timer = tm
    }

    private func draw() {
        layer?.contents = BitFrames.image(state: state, t: t + phase, fast: fast)
    }
}

/// Cache of rendered frames. Each state's animation repeats, so the cache stays small.
enum BitFrames {
    nonisolated(unsafe) private static var cache: [String: CGImage] = [:]

    static func period(_ s: MascotState) -> Int {
        switch s { case .working: return 120; case .waiting: return 312; case .idle: return 288; case .done: return 42 }
    }

    static func image(state: MascotState, t: Int, fast: Bool) -> CGImage {
        let ft = ((t % period(state)) + period(state)) % period(state)
        let key = "\(state)-\(fast)-\(ft)"
        if let img = cache[key] { return img }
        let w = 18, h = 16
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        for p in Bit.pixels(state: state, t: ft, busy: fast ? 6 : 1) {
            let x = p.x + 2, y = p.y + 5
            guard x >= 0, x < w, y >= 0, y < h else { continue }
            ctx.setFillColor(NSColor(p.color).withAlphaComponent(p.opacity).cgColor)
            ctx.fill(CGRect(x: x, y: h - 1 - y, width: 1, height: 1)) // CG origin is bottom-left
        }
        let img = ctx.makeImage()!
        cache[key] = img
        return img
    }
}

enum Bit {
    nonisolated(unsafe) static var snapshotMode = false

    struct Px { let x: Int; let y: Int; let color: Color; var opacity: Double = 1 }

    private static let body = ["...oooooooo...", "..oooooooooo..", "..oooooooooo..", "..oooooooooo..",
                               "..oooooooooo..", "..oooooooooo..", "..oooooooooo..", "...dddddddd...", "...ff....ff..."]
    private static let confetti: [Color] = [.init(hex: 0x3FD07A), .init(hex: 0xFFB347), .init(hex: 0x7FB8FF),
                                            .init(hex: 0xF27BA8), .init(hex: 0xFFE066), .init(hex: 0xD97757)]

    static func palette(_ s: MascotState) -> [Character: Color] {
        s == .idle
        ? ["o": .init(hex: 0x8F9299), "d": .init(hex: 0x6F7279), "e": .init(hex: 0x24262A), "f": .init(hex: 0x55585E),
           "a": .init(hex: 0x868990), "s": .init(hex: 0xB9BCC2), "x": .init(hex: 0xFFB347)]
        : ["o": .init(hex: 0xD97757), "d": .init(hex: 0xB5593A), "e": .init(hex: 0x2A1A12), "f": .init(hex: 0x8E4127),
           "a": .init(hex: 0xCF6E4E), "s": .init(hex: 0xFFE1CC), "x": .init(hex: 0xFFB347)]
    }

    static func pixels(state st: MascotState, t: Int, busy: Int) -> [Px] {
        let pal = palette(st)
        var out: [Px] = []
        func put(_ x: Int, _ y: Int, _ c: Character, _ o: Double = 1) { out.append(Px(x: x, y: y, color: pal[c] ?? .white, opacity: max(0, o))) }
        func putC(_ x: Int, _ y: Int, _ c: Color, _ o: Double = 1) { out.append(Px(x: x, y: y, color: c, opacity: max(0, o))) }

        let step = st == .working ? (busy > 5 ? 1 : 2) : 3
        let f = (t / step) % 2
        var bob = 0, eyeDy = 0
        switch st {
        case .working: bob = f; eyeDy = 1
        case .idle: bob = (t / 9) % 2
        case .done: bob = [0, -1, -2, -2, -1, 0, -1, -2, -1, 0, 0, 0, 0, 0][t % 14]
        case .waiting: break
        }
        for (y, row) in body.enumerated() {
            for (x, ch) in row.enumerated() where ch != "." { put(x, ch == "f" ? y : y + bob, ch) }
        }
        let blink = st == .waiting ? (t % 26 < 2) : (st == .working ? (t % 40 < 1) : false)
        switch st {
        case .idle: [3, 4, 9, 10].forEach { put($0, 4 + bob, "e") }
        case .done: [(3, 4), (4, 3), (5, 4), (8, 4), (9, 3), (10, 4)].forEach { put($0.0, $0.1 + bob, "e") }
        default:
            if blink { [3, 4, 9, 10].forEach { put($0, 4 + bob, "e") } }
            else {
                let ey = 3 + bob + eyeDy
                for x in [4, 9] { put(x, ey, "e"); put(x, ey + 1, "e") }
                if st == .waiting { for x in [4, 9] { put(x, ey, "s") } }
            }
        }
        if st == .waiting || st == .done { put(6, 6 + bob, "e"); put(7, 6 + bob, "e") }

        func arm(_ left: Bool, _ cells: [(Int, Int)]) { for (dx, y) in cells { put(left ? dx : 13 - dx, y + bob, "a") } }
        let down = [(0, 5), (1, 5), (0, 6), (1, 6)], up = [(0, 3), (1, 3), (0, 4), (1, 4)]
        let raised = [(1, 2), (1, 1), (0, 1), (0, 0)]
        switch st {
        case .working: arm(true, f == 1 ? up : down); arm(false, f == 1 ? down : up)
        case .waiting: arm(true, down); arm(false, (t / 3) % 2 == 1 ? [(1, 3), (1, 2), (0, 1), (0, 0)] : [(1, 3), (1, 2), (1, 1), (0, 1)])
        case .done: arm(true, raised); arm(false, raised)
        case .idle: arm(true, down); arm(false, down)
        }
        put(7, -1 + bob, "d")
        put(7, -2 + bob, st == .idle ? "d" : (st == .working && f == 1 ? "s" : "x"))

        switch st {
        case .working:
            for k in 0..<3 {
                let ph = (t + k * 5) % 15
                guard ph < 10 else { continue }
                put([2, 6, 11][k] + ((ph >> 1) % 2), -2 - Int(Double(ph) / 2.6), k % 2 == 1 ? "s" : "x", 1 - Double(ph) / 10)
            }
        case .waiting:
            let o = (t / 4) % 2 == 1 ? 1.0 : 0.55
            for (x, y) in [(1, -5), (1, -4), (1, -2)] { put(x, y, "x", o) }
        case .idle:
            for k in 0..<2 {
                let ph = (t + k * 16) % 32
                guard ph < 24 else { continue }
                putC(11 + k, -1 - ph / 6, Color(hex: 0xA4A7AD), 1 - Double(ph) / 24)
            }
        case .done:
            for k in 0..<8 {
                let ph = (t + k * 3) % 21
                let y = -5 + Int(Double(ph) / 2.5)
                guard y <= 3 else { continue }
                putC((k * 5 + 1) % 14, y, confetti[k % confetti.count], 1 - Double(ph) / 21)
            }
        }
        return out
    }

    /// Small static image of Bit for the menu bar.
    @MainActor static func menuBarImage(state: MascotState) -> NSImage {
        let size = NSSize(width: 20, height: 18)
        let img = NSImage(size: size, flipped: true) { rect in
            let px = rect.width / 18
            let still: MascotState = state == .done ? .waiting : state
            for p in pixels(state: still, t: 0, busy: 1) where p.y >= -2 {
                NSColor(p.color).withAlphaComponent(p.opacity).setFill()
                NSRect(x: CGFloat(p.x + 2) * px, y: CGFloat(p.y + 3) * px, width: px + 0.2, height: px + 0.2).fill()
            }
            return true
        }
        return img
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: opacity)
    }
}

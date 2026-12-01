import SwiftUI
import AppKit

enum Palette {
    static let run = Color(hex: 0x3FD07A)
    static let wait = Color(hex: 0xFF9A3D)
    static let sub = Color(hex: 0xFFD43B)
    static let terra = Color(hex: 0xD97757)
    static let barText = Color.white
    static let barDim = Color(hex: 0x8D9097)
    static let h5 = Color(hex: 0xFF9A3D)
    static let wk = Color(hex: 0x7FB8FF)
}

/// Colours for the open panel, per glass style.
struct GlassStyle {
    let tint: Color
    let fg: Color
    let sub: Color
    let cell: Color
    let line: Color
    let dark: Bool

    static func of(_ g: Glass) -> GlassStyle {
        switch g {
        case .smoke: return .init(tint: .black.opacity(0.86), fg: Color(hex: 0xF5F2EC), sub: Color(hex: 0xF5F2EC, opacity: 0.56),
                                  cell: .white.opacity(0.06), line: .white.opacity(0.09), dark: true)
        case .clear: return .init(tint: .black.opacity(0.28), fg: .white, sub: .white.opacity(0.74),
                                  cell: .white.opacity(0.12), line: .white.opacity(0.2), dark: true)
        case .frost: return .init(tint: Color(hex: 0xFCFAF6, opacity: 0.7), fg: Color(hex: 0x211F1B), sub: Color(hex: 0x211F1B, opacity: 0.6),
                                  cell: .white.opacity(0.55), line: .black.opacity(0.08), dark: false)
        }
    }
}

/// Behind-window blur for the glass panel.
struct VisualEffect: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.blendingMode = .behindWindow
        v.state = .active
        v.material = material
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) { v.material = material }
}

/// The notch shape: flat top that flares into the bezel with two concave shoulders,
/// rounded bottom corners. Draws the same shape closed, with a note, or fully open.
struct NotchShape: Shape {
    var bottomRadius: CGFloat
    var shoulder: CGFloat = 10
    var animatableData: CGFloat {
        get { bottomRadius }
        set { bottomRadius = newValue }
    }
    func path(in r: CGRect) -> Path {
        var p = Path()
        let s = shoulder, br = min(bottomRadius, r.height / 2)
        p.move(to: CGPoint(x: r.minX - s, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX + s, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY + s), control: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - br))
        p.addQuadCurve(to: CGPoint(x: r.maxX - br, y: r.maxY), control: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + br, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.minX, y: r.maxY - br), control: CGPoint(x: r.minX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + s))
        p.addQuadCurve(to: CGPoint(x: r.minX - s, y: r.minY), control: CGPoint(x: r.minX, y: r.minY))
        p.closeSubpath()
        return p
    }
}

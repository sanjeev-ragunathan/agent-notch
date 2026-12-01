import SwiftUI

/// What RAM shows, in the mode chosen in Settings → Panel.
struct RamReading {
    let text: String       // "62%" or "OK" / "High" / "Critical"
    let fill: Double       // 0...100, for meters
    let color: Color

    static let okColor = Color(hex: 0x5AC8C8)

    @MainActor
    static func of(_ store: SessionStore, mode: RamMode) -> RamReading? {
        switch mode {
        case .percent:
            guard let r = store.ram else { return nil }
            return RamReading(text: "\(Int(r.rounded()))%", fill: r, color: r >= 85 ? Color(hex: 0xFF5F57) : okColor)
        case .pressure:
            guard let p = store.ramPressure else { return nil }
            let c: Color = p == .ok ? Palette.run : p == .high ? Palette.wait : Color(hex: 0xFF5F57)
            return RamReading(text: p.word, fill: p.fill, color: c)
        }
    }
}

import AppKit
import SwiftUI

/// Where the bar sits along its edge, and the drag that moves it there.
///
/// Positions are measured along the edge in the window's own coordinates (top-left origin),
/// and saved as a fraction of the edge so they survive resolution changes. `nil` means the
/// default spot: around the notch on a notched top edge, otherwise the middle of the edge.
@MainActor
final class Placement: ObservableObject {
    /// The shape in use right now: the notch's own, or a free-standing one away from it.
    @Published private(set) var geo: NotchGeometry
    /// Where the bar's centre sits along the edge; `nil` = default spot.
    @Published private(set) var anchor: CGFloat?
    @Published private(set) var dragging = false

    /// Top edge of a notched screen only: the notch's geometry and its centre (window coords).
    let notchGeo: NotchGeometry?
    let notchCenter: CGFloat?
    /// The look away from the notch, and how long the edge is (window coords).
    let freeGeo: NotchGeometry
    let length: CGFloat
    /// Called with the new saved fraction (or nil for the default spot) when a drag ends.
    var onDragEnd: (Double?) -> Void = { _ in }
    /// The island's current size along the edge, kept up to date by the view.
    var barLength: CGFloat = 0

    private var start: CGFloat = 0
    private var freeBar: CGFloat = 0

    /// Snapshots and previews: fixed geometry, centred, never dragged.
    init(geo: NotchGeometry) {
        self.geo = geo
        notchGeo = nil
        notchCenter = nil
        freeGeo = geo
        length = 0
    }

    init(notchGeo: NotchGeometry?, notchCenter: CGFloat?, freeGeo: NotchGeometry, length: CGFloat, saved: Double?) {
        self.notchGeo = notchGeo
        self.notchCenter = notchCenter
        self.freeGeo = freeGeo
        self.length = length
        if let saved, length > 0 {
            anchor = CGFloat(saved) * length
            geo = freeGeo
        } else {
            anchor = nil
            geo = notchGeo ?? freeGeo
        }
    }

    /// True while it sits around the physical notch.
    var onNotch: Bool { notchGeo != nil && anchor == nil }

    /// Where the layout should centre the bar; nil = the middle of the edge.
    var layoutAnchor: CGFloat? { anchor ?? notchCenter }

    /// Move along the edge by `t` points from where the drag started.
    func drag(by t: CGFloat) {
        guard length > 0 else { return }
        if !dragging {
            dragging = true
            start = layoutAnchor ?? length / 2
            // How long the bar is away from the notch (it's wider while wrapped around it).
            if onNotch, let ng = notchGeo { freeBar = max(60, barLength - ng.notchWidth + freeGeo.notchWidth) } else { freeBar = max(60, barLength) }
        }
        let margin: CGFloat = 8
        let c = min(max(start + t, freeBar / 2 + margin), length - freeBar / 2 - margin)

        if let nc = notchCenter, let ng = notchGeo {
            // Overlapping the notch snaps it back around the camera; anywhere else it stands free.
            let overlaps = abs(c - nc) < freeBar / 2 + ng.notchWidth / 2
            if overlaps != onNotch {
                withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
                    anchor = overlaps ? nil : c
                    geo = overlaps ? ng : freeGeo
                }
            } else if !overlaps {
                anchor = c
            }
        } else {
            // Elsewhere, the middle of the edge is a gentle magnet.
            let centred = abs(c - length / 2) < 12
            if centred != (anchor == nil) {
                withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) { anchor = centred ? nil : c }
            } else if !centred {
                anchor = c
            }
        }
    }

    func endDrag() {
        guard dragging else { return }
        dragging = false
        onDragEnd(anchor.map { Double($0 / length) })
    }
}

extension NSScreen {
    /// Survives reboots and reconnecting, so each display remembers its own spot.
    var stableKey: String {
        if let n = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
           let uuid = CGDisplayCreateUUIDFromDisplayID(n.uint32Value)?.takeRetainedValue(),
           let s = CFUUIDCreateString(nil, uuid) {
            return s as String
        }
        return localizedName
    }
}

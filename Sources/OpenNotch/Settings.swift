import Foundation
import SwiftUI
import ServiceManagement

/// Pieces that can sit left or right of the camera.
enum BarItem: String, CaseIterable, Identifiable, Codable {
    case mascot, run, wait, subs, attn, tokens, today, h5, wk, cpu, gpu, ram, beads
    var id: String { rawValue }
    var label: String {
        switch self {
        case .mascot: return "Mascot"
        case .run: return "Running"
        case .wait: return "Waiting"
        case .subs: return "Subagents"
        case .attn: return "Who needs you"
        case .tokens: return "Tokens all-time"
        case .today: return "Tokens today"
        case .h5: return "5-hour used"
        case .wk: return "Weekly used"
        case .cpu: return "CPU"
        case .gpu: return "GPU"
        case .ram: return "RAM"
        case .beads: return "Beads (one per session)"
        }
    }
}

enum AttnMode: String, CaseIterable, Identifiable { case note, bar, off; var id: String { rawValue } }
enum PanelLayout: String, CaseIterable, Identifiable { case stack, compact; var id: String { rawValue } }
enum Glass: String, CaseIterable, Identifiable { case smoke, clear; var id: String { rawValue } }
enum OpenOn: String, CaseIterable, Identifiable { case click, hover; var id: String { rawValue } }
/// Which screen edge OpenNotch sits on. Top is around the notch; the others draw their own.
enum DockEdge: String, CaseIterable, Identifiable {
    case top, bottom, left, right
    var id: String { rawValue }
    var vertical: Bool { self == .left || self == .right }
}
/// The usage meters along the bottom of the panel.
enum Meter: String, CaseIterable, Identifiable {
    case h5, wk, cpu, gpu, ram
    var id: String { rawValue }
    var label: String {
        switch self { case .h5: return "5-hour"; case .wk: return "Weekly"; case .cpu: return "CPU"; case .gpu: return "GPU"; case .ram: return "RAM" }
    }
}
/// How it looks on a display without a notch.
enum NoNotchStyle: String, CaseIterable, Identifiable { case notch, pill; var id: String { rawValue } }

@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()
    private let d = UserDefaults.standard

    @Published var left: [BarItem] { didSet { save("left", left.map(\.rawValue).joined(separator: ",")) } }
    @Published var right: [BarItem] { didSet { save("right", right.map(\.rawValue).joined(separator: ",")) } }
    @Published var attnMode: AttnMode { didSet { save("attnMode", attnMode.rawValue) } }
    @Published var layout: PanelLayout { didSet { save("layout", layout.rawValue) } }
    @Published var glass: Glass { didSet { save("glass", glass.rawValue) } }
    @Published var openOn: OpenOn { didSet { save("openOn", openOn.rawValue) } }
    @Published var showHeader: Bool { didSet { save("showHeader", showHeader) } }
    /// Which usage meters show at the bottom of the panel (in this order).
    @Published var meters: [Meter] { didSet { save("meters", meters.map(\.rawValue).joined(separator: ",")) } }
    /// Run Claude Code's `/usage` in the background after replies, for fresh limits everywhere.
    @Published var freshLimits: Bool { didSet { save("freshLimits", freshLimits) } }
    /// Minutes; 0 = never hide idle sessions.
    @Published var hideIdleAfter: Int { didSet { save("hideIdleAfter", hideIdleAfter) } }
    @Published var newTokensOnly: Bool { didSet { save("newTokensOnly", newTokensOnly) } }
    @Published var sound: Bool { didSet { save("sound", sound) } }
    @Published var externalDisplays: Bool { didSet { save("externalDisplays", externalDisplays) } }
    /// Displays switched on or off by hand (by display key). The rest follow the default:
    /// only the main display (see `Displays`).
    @Published var displayChoices: [String: Bool] { didSet { save("displayChoices", displayChoices) } }
    @Published var position: DockEdge { didSet { save("position", position.rawValue) } }
    @Published var noNotchStyle: NoNotchStyle { didSet { save("noNotchStyle", noNotchStyle.rawValue) } }
    /// Keep the notch visible while swiping between Spaces / full-screen apps.
    @Published var stayOnSpaces: Bool { didSet { save("stayOnSpaces", stayOnSpaces) } }
    /// Minutes a finished session stays in "Needs you"; 0 = until you open it or reply.
    @Published var doneClearsAfter: Int { didSet { save("doneClearsAfter", doneClearsAfter) } }
    /// Opt-in: once a day, ask GitHub whether a newer release exists. Off by default.
    @Published var checkUpdates: Bool { didSet { save("checkUpdates", checkUpdates) } }
    /// Bumped by "Reset position" so the window can move back to the default spot.
    @Published private(set) var placementResets = 0

    private init() {
        let d = UserDefaults.standard
        func items(_ key: String, _ def: [BarItem]) -> [BarItem] {
            guard let s = d.string(forKey: key) else { return def }
            return s.split(separator: ",").compactMap { BarItem(rawValue: String($0)) }
        }
        left = items("left", [.run, .wait, .subs, .mascot])
        right = items("right", [.attn, .tokens])
        attnMode = AttnMode(rawValue: d.string(forKey: "attnMode") ?? "") ?? .note
        layout = PanelLayout(rawValue: d.string(forKey: "layout") ?? "") ?? .stack
        glass = Glass(rawValue: d.string(forKey: "glass") ?? "") ?? .smoke
        openOn = OpenOn(rawValue: d.string(forKey: "openOn") ?? "") ?? .click
        showHeader = d.object(forKey: "showHeader") as? Bool ?? false
        if let s = d.string(forKey: "meters") {
            meters = s.split(separator: ",").compactMap { Meter(rawValue: String($0)) }
        } else {
            // Before per-meter switches there was one switch for the whole row.
            meters = (d.object(forKey: "showUsage") as? Bool ?? true) ? Meter.allCases : []
        }
        freshLimits = d.object(forKey: "freshLimits") as? Bool ?? true
        hideIdleAfter = d.object(forKey: "hideIdleAfter") as? Int ?? 0
        newTokensOnly = d.object(forKey: "newTokensOnly") as? Bool ?? false
        sound = d.object(forKey: "sound") as? Bool ?? false
        externalDisplays = d.object(forKey: "externalDisplays") as? Bool ?? true
        displayChoices = d.dictionary(forKey: "displayChoices") as? [String: Bool] ?? [:]
        position = DockEdge(rawValue: d.string(forKey: "position") ?? "") ?? .top
        noNotchStyle = NoNotchStyle(rawValue: d.string(forKey: "noNotchStyle") ?? "") ?? .notch
        stayOnSpaces = d.object(forKey: "stayOnSpaces") as? Bool ?? true
        doneClearsAfter = d.object(forKey: "doneClearsAfter") as? Int ?? 0
        checkUpdates = d.object(forKey: "checkUpdates") as? Bool ?? false
    }

    private func save(_ key: String, _ value: Any) { d.set(value, forKey: key) }

    // MARK: Dragged positions, one per edge and display (a fraction along the edge)
    private func placementKey(_ edge: DockEdge, _ display: String) -> String { "\(edge.rawValue)@\(display)" }
    func savedPlacement(_ edge: DockEdge, display: String) -> Double? {
        (d.dictionary(forKey: "placements") as? [String: Double])?[placementKey(edge, display)]
    }
    func savePlacement(_ value: Double?, edge: DockEdge, display: String) {
        var all = d.dictionary(forKey: "placements") as? [String: Double] ?? [:]
        all[placementKey(edge, display)] = value
        d.set(all, forKey: "placements")
    }
    /// Back to the default spot on the current edge, on every display.
    func resetPlacement() {
        let all = (d.dictionary(forKey: "placements") as? [String: Double] ?? [:]).filter { !$0.key.hasPrefix("\(position.rawValue)@") }
        d.set(all, forKey: "placements")
        placementResets += 1
    }

    func shows(_ m: Meter) -> Bool { meters.contains(m) }
    func setMeter(_ m: Meter, _ on: Bool) {
        meters = Meter.allCases.filter { $0 == m ? on : meters.contains($0) }
    }

    var unusedItems: [BarItem] { BarItem.allCases.filter { !left.contains($0) && !right.contains($0) } }

    // MARK: Launch at login (works when running from the .app bundle)
    var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            objectWillChange.send()
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                NSLog("OpenNotch: launch at login change failed: \(error.localizedDescription)")
            }
        }
    }
}

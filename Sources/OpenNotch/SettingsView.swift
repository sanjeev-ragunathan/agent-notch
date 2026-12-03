import SwiftUI

/// Settings window state (kept outside the views: no SwiftUI macros needed).
final class SettingsUI: ObservableObject {
    @Published var pane: SettingsView.Pane? = .bar
    @Published var hooks = Installer.isInstalled()
    @Published var message: String?
    @Published var dropTarget: String?
}

struct SettingsView: View {
    @ObservedObject var store: SessionStore
    @ObservedObject var settings: AppSettings
    @ObservedObject var ui: SettingsUI

    enum Pane: String, CaseIterable, Identifiable {
        case bar = "Notch bar", panel = "Panel", general = "General"
        var id: String { rawValue }
        var icon: String { self == .bar ? "rectangle.topthird.inset.filled" : self == .panel ? "list.bullet.rectangle" : "gearshape" }
    }

    var body: some View {
        NavigationSplitView {
            List(Pane.allCases, selection: $ui.pane) { p in
                Label(p.rawValue, systemImage: p.icon).tag(p)
            }
            .navigationSplitViewColumnWidth(170)
        } detail: {
            switch ui.pane ?? .bar {
            case .bar: BarPane(store: store, settings: settings, ui: ui)
            case .panel: PanelPane(settings: settings)
            case .general: GeneralPane(settings: settings, ui: ui)
            }
        }
        .frame(minWidth: 720, minHeight: 520)
    }
}

private struct BarPane: View {
    @ObservedObject var store: SessionStore
    @ObservedObject var settings: AppSettings
    @ObservedObject var ui: SettingsUI

    var body: some View {
        Form {
            Section {
                BarPreview(store: store, settings: settings)
                    .frame(maxWidth: .infinity)
                    .listRowInsets(EdgeInsets())
            }
            Section {
                Picker("Show who needs you", selection: $settings.attnMode) {
                    Text("Drop-down note").tag(AttnMode.note)
                    Text("In the bar").tag(AttnMode.bar)
                    Text("Off").tag(AttnMode.off)
                }
                .pickerStyle(.segmented)
                Text("Only while the panel is closed. The panel already lists them.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                HStack(alignment: .top, spacing: 10) {
                    column("Left of camera", .left)
                    VStack(spacing: 4) {
                        Circle().fill(Color(hex: 0x1B2233)).overlay(Circle().stroke(.black, lineWidth: 2)).frame(width: 12, height: 12)
                        Text("camera").font(.caption2).foregroundStyle(.secondary)
                    }
                    .padding(.top, 26)
                    column("Right of camera", .right)
                }
                .padding(.vertical, 4)
                Text("Drag pieces to reorder them or move them across the camera. Drag a piece onto Add to take it out of the bar.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Add") {
                if settings.unusedItems.isEmpty {
                    Text("Everything is in the bar.").foregroundStyle(.secondary)
                }
                FlowLayout(spacing: 6) {
                    ForEach(settings.unusedItems) { item in
                        Text(item.label)
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(Capsule().strokeBorder(.secondary.opacity(0.4)))
                            .contentShape(Capsule())
                            .draggable(item.rawValue) { dragPreview(item) }
                            .onTapGesture(count: 2) { _ = place(item.rawValue, .right, before: nil) }
                            .help("Drag into the bar, or double-click to add it on the right")
                    }
                }
                .padding(.vertical, 2)
                .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8).fill(ui.dropTarget == "pool" ? Color.accentColor.opacity(0.12) : .clear))
                .dropDestination(for: String.self) { vals, _ in
                    guard let raw = vals.first, let item = BarItem(rawValue: raw) else { return false }
                    withAnimation(.snappy) { settings.left.removeAll { $0 == item }; settings.right.removeAll { $0 == item } }
                    return true
                } isTargeted: { setTarget("pool", $0) }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Notch bar")
    }

    enum Side { case left, right }

    private func items(_ side: Side) -> [BarItem] { side == .left ? settings.left : settings.right }

    private func column(_ title: String, _ side: Side) -> some View {
        let key = "\(side)-end"
        return VStack(alignment: .leading, spacing: 6) {
            Text(title.uppercased()).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            VStack(spacing: 5) {
                if items(side).isEmpty {
                    Text("Drop pieces here").font(.callout).foregroundStyle(.secondary).padding(6)
                }
                ForEach(items(side)) { chip($0, side) }
            }
            .padding(6)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .top)
            .background(RoundedRectangle(cornerRadius: 8)
                .strokeBorder(ui.dropTarget == key ? Color.accentColor : .secondary.opacity(0.35),
                              style: StrokeStyle(lineWidth: ui.dropTarget == key ? 2 : 1, dash: [4, 3])))
            .dropDestination(for: String.self) { vals, _ in place(vals.first, side, before: nil) }
                isTargeted: { setTarget(key, $0) }
        }
        .frame(maxWidth: .infinity)
    }

    private func chip(_ item: BarItem, _ side: Side) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "line.3.horizontal").font(.caption).foregroundStyle(.tertiary)
            VStack(alignment: .leading, spacing: 0) {
                Text(item.label).lineLimit(1)
                if item == .attn && settings.attnMode != .bar {
                    Text("shown as the drop-down note").font(.caption2).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 4)
            Button {
                withAnimation(.snappy) { settings.left.removeAll { $0 == item }; settings.right.removeAll { $0 == item } }
            } label: { Image(systemName: "xmark") }
            .buttonStyle(.borderless).help("Remove")
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 6).fill(.quaternary))
        .overlay(alignment: .top) {
            if ui.dropTarget == item.rawValue {
                Capsule().fill(Color.accentColor).frame(height: 2).offset(y: -3.5)
            }
        }
        .contentShape(Rectangle())
        .draggable(item.rawValue) { dragPreview(item) }
        .dropDestination(for: String.self) { vals, _ in place(vals.first, side, before: item) }
            isTargeted: { setTarget(item.rawValue, $0) }
    }

    private func dragPreview(_ item: BarItem) -> some View {
        Text(item.label)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 6).fill(.regularMaterial))
    }

    private func setTarget(_ key: String, _ on: Bool) {
        if on { ui.dropTarget = key } else if ui.dropTarget == key { ui.dropTarget = nil }
    }

    /// Put a dragged piece on a side, before another piece (or at the end).
    private func place(_ raw: String?, _ side: Side, before: BarItem?) -> Bool {
        guard let raw, let item = BarItem(rawValue: raw), item != before else { return false }
        var l = settings.left.filter { $0 != item }
        var r = settings.right.filter { $0 != item }
        if side == .left {
            l.insert(item, at: before.flatMap { l.firstIndex(of: $0) } ?? l.endIndex)
        } else {
            r.insert(item, at: before.flatMap { r.firstIndex(of: $0) } ?? r.endIndex)
        }
        withAnimation(.snappy) { settings.left = l; settings.right = r }
        ui.dropTarget = nil
        return true
    }
}

/// A live copy of the closed bar for the settings window.
struct BarPreview: View {
    @ObservedObject var store: SessionStore
    @ObservedObject var settings: AppSettings
    /// The top of your own desktop picture behind the preview (snapshots set a fixed photo).
    static var backdrop: NSImage? = {
        guard let screen = NSScreen.main, let url = NSWorkspace.shared.desktopImageURL(for: screen) else { return nil }
        return NSImage(contentsOf: url)
    }()
    var body: some View {
        ZStack(alignment: .top) {
            if let img = Self.backdrop {
                GeometryReader { g in
                    let scale = max(g.size.width / max(img.size.width, 1), 0.01)
                    Image(nsImage: img).resizable().interpolation(.medium)
                        .frame(width: g.size.width, height: img.size.height * scale)
                        .frame(width: g.size.width, height: g.size.height, alignment: .top)
                        .clipped()
                }
            } else {
                LinearGradient(colors: [Color(hex: 0x3C5D12), Color(hex: 0x1F3309)], startPoint: .top, endPoint: .bottom)
            }
            HStack(spacing: 0) {
                side(settings.left).padding(.leading, 12).padding(.trailing, 9)
                ZStack { Color.black; Circle().fill(Color(hex: 0x1B2233)).frame(width: 8, height: 8) }.frame(width: 150)
                side(settings.right).padding(.leading, 9).padding(.trailing, 12)
            }
            .frame(height: 32)
            .background(NotchShape(bottomRadius: 13).fill(.black))
        }
        .frame(height: 64)
        .environment(\.colorScheme, .dark)
    }
    private func side(_ items: [BarItem]) -> some View {
        HStack(spacing: 9) {
            ForEach(items.filter { $0 != .attn || settings.attnMode == .bar }) {
                BarItemView(item: $0, store: store, settings: settings)
            }
        }
        .foregroundStyle(.white)
    }
}

private struct PanelPane: View {
    @ObservedObject var settings: AppSettings
    var body: some View {
        Form {
            Section {
                Picker("Layout", selection: $settings.layout) {
                    Text("Stack + Focus").tag(PanelLayout.stack)
                    Text("Compact").tag(PanelLayout.compact)
                }
                .pickerStyle(.segmented)
                Toggle(isOn: $settings.showHeader) {
                    Text("Summary at the top")
                    Text("Mascot and \"10 sessions working\". The bar already says this.")
                }
                LabeledContent {
                    HStack(spacing: 12) {
                        ForEach(Meter.allCases) { m in
                            Toggle(m.label, isOn: Binding(get: { settings.shows(m) }, set: { settings.setMeter(m, $0) }))
                                .toggleStyle(.checkbox)
                        }
                    }
                } label: {
                    Text("Meters at the bottom")
                    Text("Usage limits and how busy your Mac is. Turn them all off to hide the row.")
                }
                Toggle(isOn: $settings.freshLimits) {
                    Text("Refresh limits after each reply")
                    Text("Runs Claude Code's /usage in the background, so the 5-hour and weekly numbers stay current from any app (terminal, desktop or editor). Uses no tokens. Off: they update only from terminal sessions.")
                }
                Picker("Hide sessions idle for over", selection: $settings.hideIdleAfter) {
                    Text("30 min").tag(30)
                    Text("2 h").tag(120)
                    Text("Never").tag(0)
                }
            }
            Section {
                Picker("Glass", selection: $settings.glass) {
                    Text("Smoke").tag(Glass.smoke)
                    Text("Clear").tag(Glass.clear)
                }
                .pickerStyle(.segmented)
                Picker("Open the panel", selection: $settings.openOn) {
                    Text("On click").tag(OpenOn.click)
                    Text("On hover").tag(OpenOn.hover)
                }
                .pickerStyle(.segmented)
                Toggle(isOn: $settings.newTokensOnly) {
                    Text("Count new tokens only")
                    Text("Leaves out cache reads, which are cheap re-reads of earlier context.")
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Panel")
    }
}

private struct GeneralPane: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var ui: SettingsUI
    private var hooks: Bool { ui.hooks }

    var body: some View {
        Form {
            Section {
                Toggle("Launch at login", isOn: Binding(get: { settings.launchAtLogin }, set: { settings.launchAtLogin = $0 }))
                Toggle("Soft sound when a session needs you", isOn: $settings.sound)
                Picker(selection: $settings.position) {
                    Text("Top").tag(DockEdge.top)
                    Text("Bottom").tag(DockEdge.bottom)
                    Text("Left").tag(DockEdge.left)
                    Text("Right").tag(DockEdge.right)
                } label: {
                    Text("Position")
                    Text("Drag the bar to move it along that edge. On top, drop it over the notch to put it back around the camera.")
                }
                .pickerStyle(.segmented)
                LabeledContent {
                    Button("Reset position") { settings.resetPlacement() }
                } label: {
                    Text("Moved it?")
                    Text("Puts it back in the default spot on this edge.")
                }
                Toggle(isOn: $settings.stayOnSpaces) {
                    Text("Stay visible while switching Spaces")
                    Text("Keeps the notch in place when you swipe between desktops or full-screen apps, like the menu bar. Uses a private macOS feature; turn off if anything looks wrong.")
                }
                LabeledContent("Toggle panel", value: "⌥⌘N")
            }
            DisplaysSection(settings: settings)
            Section {
                Picker(selection: $settings.doneClearsAfter) {
                    Text("Until I open it or reply").tag(0)
                    Text("30 minutes").tag(30)
                    Text("2 hours").tag(120)
                } label: {
                    Text("Keep finished sessions in Needs you")
                    Text("A session that finished stays in Needs you so you know to take a look.")
                }
            }
            Section("Updates") {
                Toggle(isOn: $settings.checkUpdates) {
                    Text("Check for updates automatically")
                    Text("Once a day, OpenNotch asks GitHub whether a newer version exists. Nothing about you or your sessions is sent. Off by default.")
                }
                UpdateRow(updater: Updater.shared)
            }
            Section("Claude Code connection") {
                LabeledContent("Hooks", value: hooks ? "Installed" : "Not installed")
                Text("Hooks tell OpenNotch the moment a session starts working or needs you. Without them it falls back to Claude Code's session list, which is slower and can't tell \"done\" from \"needs permission\".")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button(hooks ? "Reinstall hooks" : "Install hooks") { run(Installer.install) }
                    if hooks { Button("Remove hooks") { run(Installer.uninstall) } }
                }
                if let message = ui.message { Text(message).font(.caption).textSelection(.enabled) }
            }
            Section("Privacy") {
                Text("Everything stays on this Mac. No account, no telemetry. The only network request is the optional update check above, and it sends nothing about you or your sessions.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("General")
    }

    private func run(_ f: () throws -> String) {
        do { ui.message = try f() } catch { ui.message = error.localizedDescription }
        ui.hooks = Installer.isInstalled()
    }
}

/// Version, "Check now", and "Install" when a newer release exists.
private struct UpdateRow: View {
    @ObservedObject var updater: Updater
    var body: some View {
        HStack(spacing: 10) {
            Text("Version \(updater.currentVersion)").foregroundStyle(.secondary)
            Spacer()
            if !updater.status.isEmpty { Text(updater.status).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
            if let rel = updater.available {
                Button("Install \(rel.version)") { Task { await updater.install() } }.disabled(updater.busy)
            } else {
                Button("Check now") { Task { await updater.check(userInitiated: true) } }.disabled(updater.busy)
            }
        }
    }
}

/// One switch per connected display. The main display is on by default, the others off.
private struct DisplaysSection: View {
    @ObservedObject var settings: AppSettings
    @StateObject private var list = ScreenList()
    private var screens: [NSScreen] { list.screens }

    var body: some View {
        Section {
            ForEach(screens, id: \.stableKey) { s in
                Toggle(isOn: Binding(get: { Displays.isOn(s, settings) },
                                     set: { settings.displayChoices[s.stableKey] = $0 })) {
                    Text(s.localizedName)
                    Text(detail(s))
                }
            }
            if !screens.contains(where: { Displays.isOn($0, settings) }) {
                Text("OpenNotch is hidden on every display. It's still in the menu bar.")
                    .foregroundStyle(.secondary)
            }
            Picker("On displays without a notch, look like", selection: $settings.noNotchStyle) {
                Text("A notch").tag(NoNotchStyle.notch)
                Text("A floating pill").tag(NoNotchStyle.pill)
            }
        } header: {
            Text("Displays")
        }
    }

    private func detail(_ s: NSScreen) -> String {
        let notch = s.safeAreaInsets.top > 0
        if Displays.isMain(s) { return notch ? "Main display, with the notch" : "Main display, with the menu bar" }
        return "Extended display. The panel opens on the display you click."
    }
}

/// Connected displays, updated when one is plugged in or removed.
@MainActor
private final class ScreenList: ObservableObject {
    @Published private(set) var screens = NSScreen.screens
    private var observer: Any?
    init() {
        observer = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.screens = NSScreen.screens }
        }
    }
}

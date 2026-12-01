import SwiftUI

/// Settings window state (kept outside the views: no SwiftUI macros needed).
final class SettingsUI: ObservableObject {
    @Published var pane: SettingsView.Pane? = .bar
    @Published var hooks = Installer.isInstalled()
    @Published var message: String?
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
            case .bar: BarPane(store: store, settings: settings)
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
                    column("Left of camera", \.left, other: \.right)
                    VStack(spacing: 4) {
                        Circle().fill(Color(hex: 0x1B2233)).overlay(Circle().stroke(.black, lineWidth: 2)).frame(width: 12, height: 12)
                        Text("camera").font(.caption2).foregroundStyle(.secondary)
                    }
                    .padding(.top, 26)
                    column("Right of camera", \.right, other: \.left)
                }
                .padding(.vertical, 4)
            }
            Section("Add") {
                if settings.unusedItems.isEmpty {
                    Text("Everything is in the bar.").foregroundStyle(.secondary)
                }
                ForEach(settings.unusedItems) { item in
                    HStack {
                        Text(item.label)
                        Spacer()
                        Button("Add left") { settings.left.append(item) }
                        Button("Add right") { settings.right.append(item) }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Notch bar")
    }

    private func column(_ title: String, _ key: ReferenceWritableKeyPath<AppSettings, [BarItem]>,
                        other: ReferenceWritableKeyPath<AppSettings, [BarItem]>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title.uppercased()).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            VStack(spacing: 5) { slotList(key, other: other) }
                .padding(6)
                .frame(maxWidth: .infinity, minHeight: 40, alignment: .top)
                .background(RoundedRectangle(cornerRadius: 8).strokeBorder(.secondary.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func slotList(_ key: ReferenceWritableKeyPath<AppSettings, [BarItem]>, other: ReferenceWritableKeyPath<AppSettings, [BarItem]>) -> some View {
        let items = settings[keyPath: key]
        if items.isEmpty { Text("Empty").font(.callout).foregroundStyle(.secondary).padding(6) }
        ForEach(Array(items.enumerated()), id: \.element) { i, item in
            HStack(spacing: 4) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(item.label).lineLimit(1)
                    if item == .attn && settings.attnMode != .bar {
                        Text("shown as the drop-down note").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 4)
                Button { move(key, i, -1) } label: { Image(systemName: "chevron.left") }.disabled(i == 0).help("Move earlier")
                Button { move(key, i, 1) } label: { Image(systemName: "chevron.right") }.disabled(i == items.count - 1).help("Move later")
                Button { let x = settings[keyPath: key].remove(at: i); settings[keyPath: other].append(x) } label: {
                    Image(systemName: "arrow.left.arrow.right")
                }.help("Move to the other side of the camera")
                Button { settings[keyPath: key].remove(at: i) } label: { Image(systemName: "xmark") }.help("Remove")
            }
            .buttonStyle(.borderless)
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 6).fill(.quaternary))
        }
    }

    private func move(_ key: ReferenceWritableKeyPath<AppSettings, [BarItem]>, _ i: Int, _ d: Int) {
        var arr = settings[keyPath: key]
        let j = i + d
        guard arr.indices.contains(j) else { return }
        arr.swapAt(i, j)
        settings[keyPath: key] = arr
    }
}

/// A live copy of the closed bar for the settings window.
private struct BarPreview: View {
    @ObservedObject var store: SessionStore
    @ObservedObject var settings: AppSettings
    var body: some View {
        ZStack(alignment: .top) {
            LinearGradient(colors: [Color(hex: 0x3C5D12), Color(hex: 0x1F3309)], startPoint: .top, endPoint: .bottom)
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
                Toggle("Limits and CPU / GPU at the bottom", isOn: $settings.showUsage)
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
                    Text("Frost").tag(Glass.frost)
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
                Toggle(isOn: $settings.externalDisplays) {
                    Text("Use on Macs without a notch")
                    Text("Shows a small pill at the top centre of the main display.")
                }
                Toggle(isOn: $settings.stayOnSpaces) {
                    Text("Stay visible while switching Spaces")
                    Text("Keeps the notch in place when you swipe between desktops or full-screen apps, like the menu bar. Uses a private macOS feature; turn off if anything looks wrong.")
                }
                LabeledContent("Toggle panel", value: "⌥⌘N")
            }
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
            Section("Claude Code connection") {
                LabeledContent("Hooks", value: hooks ? "Installed" : "Not installed")
                Text("Hooks tell Agent Notch the moment a session starts working or needs you. Without them it falls back to Claude Code's session list, which is slower and can't tell \"done\" from \"needs permission\".")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button(hooks ? "Reinstall hooks" : "Install hooks") { run(Installer.install) }
                    if hooks { Button("Remove hooks") { run(Installer.uninstall) } }
                }
                if let message = ui.message { Text(message).font(.caption).textSelection(.enabled) }
            }
            Section("Privacy") {
                Text("Everything stays on this Mac. No account, no network access, no telemetry. Agent Notch only reads Claude Code's local files and receives its hook events.")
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

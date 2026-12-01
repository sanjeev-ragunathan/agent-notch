import AppKit

/// Optional update checks (off by default; Settings → General).
///
/// When turned on, once a day Agent Notch asks GitHub for the latest release of this repo.
/// That request carries nothing about you or your sessions. Installing downloads the release's
/// AgentNotch.dmg (only from this repo's releases), swaps the app in place and relaunches it.
@MainActor
final class Updater: ObservableObject {
    static let shared = Updater()
    static let repo = "sanjeev-ragunathan/agent-notch"

    struct Release: Equatable {
        let version: String
        let dmg: URL
        let page: URL
    }

    @Published private(set) var available: Release?
    @Published private(set) var status = ""
    @Published private(set) var busy = false
    private var timer: Timer?

    var currentVersion: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0" }

    /// Called at launch and whenever the setting changes.
    func start() {
        timer?.invalidate()
        timer = nil
        guard AppSettings.shared.checkUpdates else { status = ""; return }
        Task { await check(userInitiated: false) }
        timer = Timer.scheduledTimer(withTimeInterval: 24 * 3600, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.check(userInitiated: false) }
        }
    }

    func check(userInitiated: Bool) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        status = "Checking…"
        do {
            var req = URLRequest(url: URL(string: "https://api.github.com/repos/\(Self.repo)/releases/latest")!)
            req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            req.setValue("AgentNotch/\(currentVersion)", forHTTPHeaderField: "User-Agent")
            req.timeoutInterval = 15
            let (data, _) = try await URLSession.shared.data(for: req)
            guard let j = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let tag = j["tag_name"] as? String,
                  let page = (j["html_url"] as? String).flatMap(URL.init(string:)) else {
                status = "Couldn't read the latest release."
                return
            }
            let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
            let assets = j["assets"] as? [[String: Any]] ?? []
            let dmg = assets.compactMap { a -> URL? in
                guard (a["name"] as? String) == "AgentNotch.dmg",
                      let s = a["browser_download_url"] as? String, let u = URL(string: s), Self.trusted(u) else { return nil }
                return u
            }.first
            if Self.isNewer(version, than: currentVersion), let dmg {
                available = Release(version: version, dmg: dmg, page: page)
                status = "Version \(version) is available."
            } else {
                available = nil
                status = "You're up to date (\(currentVersion))."
            }
        } catch {
            status = userInitiated ? "Couldn't reach GitHub. Check your connection and try again." : ""
        }
    }

    /// Only ever download from this repo's own release assets.
    static func trusted(_ url: URL) -> Bool {
        url.scheme == "https" && url.host == "github.com" && url.path.hasPrefix("/\(repo)/releases/download/")
    }

    static func isNewer(_ a: String, than b: String) -> Bool {
        let pa = a.split(separator: ".").map { Int($0) ?? 0 }, pb = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(pa.count, pb.count) {
            let x = i < pa.count ? pa[i] : 0, y = i < pb.count ? pb[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    /// Download the DMG, replace this app with the one inside, relaunch.
    func install() async {
        guard let rel = available, !busy else { return }
        busy = true
        defer { busy = false }
        status = "Downloading \(rel.version)…"
        let dest = Bundle.main.bundleURL
        guard dest.pathExtension == "app" else { status = "Updates only work from the installed app."; return }
        do {
            let work = FileManager.default.temporaryDirectory.appendingPathComponent("agent-notch-update-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
            let (tmp, _) = try await URLSession.shared.download(from: rel.dmg)
            let dmg = work.appendingPathComponent("AgentNotch.dmg")
            try FileManager.default.moveItem(at: tmp, to: dmg)
            status = "Installing \(rel.version)…"
            let mount = work.appendingPathComponent("mnt")
            try await Self.run("/usr/bin/hdiutil", ["attach", "-nobrowse", "-readonly", "-mountpoint", mount.path, dmg.path])
            defer { Task { try? await Self.run("/usr/bin/hdiutil", ["detach", "-quiet", mount.path]) } }
            let newApp = mount.appendingPathComponent("Agent Notch.app")
            guard let info = NSDictionary(contentsOf: newApp.appendingPathComponent("Contents/Info.plist")),
                  info["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier else {
                status = "The download didn't contain Agent Notch. Nothing was changed."
                return
            }
            let staged = work.appendingPathComponent("Agent Notch.app")
            try await Self.run("/usr/bin/ditto", [newApp.path, staged.path])
            _ = try FileManager.default.replaceItemAt(dest, withItemAt: staged)
            status = "Restarting…"
            let relaunch = Process()
            relaunch.executableURL = URL(fileURLWithPath: "/bin/sh")
            relaunch.arguments = ["-c", "sleep 1; /usr/bin/open \"\(dest.path)\""]
            try relaunch.run()
            NSApplication.shared.terminate(nil)
        } catch {
            status = "Update failed: \(error.localizedDescription). You can download it from the website instead."
        }
    }

    private static func run(_ tool: String, _ args: [String]) async throws {
        try await Task.detached {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: tool)
            p.arguments = args
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            try p.run()
            p.waitUntilExit()
            if p.terminationStatus != 0 {
                throw NSError(domain: "AgentNotch.Updater", code: Int(p.terminationStatus),
                              userInfo: [NSLocalizedDescriptionKey: "\(URL(fileURLWithPath: tool).lastPathComponent) failed"])
            }
        }.value
    }
}

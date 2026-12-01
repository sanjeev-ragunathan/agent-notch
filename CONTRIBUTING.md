# Contributing to Agent Notch

Thanks for helping. Agent Notch is small on purpose, so you can understand the whole thing in an afternoon.

## Get a dev build running (about 2 minutes)

You need an Apple Silicon Mac on macOS 15+ and Apple's Command Line Tools (`xcode-select --install`). Full Xcode is optional.

```bash
git clone https://github.com/sanjeev-ragunathan/agent-notch.git
cd agent-notch
swift build
.build/debug/AgentNotch --demo        # runs with demo sessions, no Claude Code needed
```

Other useful commands:

| Command | What it does |
|---|---|
| `.build/debug/AgentNotch --snapshot docs/snapshots` | Renders the bar, panel and banner to PNGs (no screen recording needed). Run it after UI changes and commit the images. |
| `.build/debug/AgentNotch --toggle` | Opens or closes the panel of the running app. |
| `.build/debug/AgentNotch --geometry` | Prints each display's notch size, and whether "stay on all Spaces" is available. |
| `AGENT_NOTCH_CLAUDE_SETTINGS=/tmp/copy.json .build/debug/AgentNotch --install-hooks` | Tests the hook installer on a copy of a settings file. |
| `./scripts/build-app.sh` | Builds `build/Agent Notch.app`. |
| `./scripts/make-dmg.sh` | Builds `build/AgentNotch.dmg`. |

## Where things live

```
Sources/AgentNotch/
  SessionStore.swift      the one source of truth the UI draws from
  HookSpool.swift         reads hook events written by scripts/agent-notch-hook
  Registry.swift          Claude Code's live session list (backup source)
  TranscriptScanner.swift token counting, incremental, deduplicated
  Limits.swift            5-hour / weekly usage
  SystemStats.swift       CPU and GPU
  IslandView.swift        the bar, the drop-down note, the shape (custom Layout)
  PanelView.swift         Stack + Focus and Compact
  Mascot.swift            Bit: pixel frames, pre-rendered, swapped on a layer
  NotchWindow.swift       the borderless panel and click-through
  NotchSpace.swift        keeps the notch visible while switching Spaces
  SettingsView.swift      the Settings window
  Installer.swift         merges / removes hooks in ~/.claude/settings.json
scripts/                  hook + status line scripts, app and DMG builders
docs/                     website (index.html) and README images
```

## Ground rules

These keep Agent Notch trustworthy and light. PRs that break them won't be merged.

1. **Nothing about the user leaves the Mac.** No analytics. The only network call is the opt-in update check, which is off by default and sends nothing personal. Don't add others.
2. **Never slow Claude Code down.** Hooks stay `async` and never block or fail.
3. **Be careful with `~/.claude/settings.json`.** Always back up first, only merge, and only ever remove entries Agent Notch added.
4. **Stay light when idle.** Check CPU with Activity Monitor before and after. Avoid per-frame SwiftUI work, and publish state only when something visible changed.
5. **Builds with just the Command Line Tools.** That means no SwiftUI macros (`@State`, `@Observable`, `#Preview`); use `ObservableObject` instead.
6. **Original art only.** No Anthropic logos or the Claude name as branding.

## Making a change

1. Open an issue first for anything bigger than a small fix, so we can agree on the approach.
2. Fork, then branch from `main`.
3. Keep PRs focused. Include before/after snapshots for UI changes.
4. Make sure `swift build` passes and that you've tried the change in the real app.
5. Fill in the PR template.

## Releasing (maintainers)

Push a tag like `v0.2.0`. The release workflow builds `AgentNotch.dmg` and attaches it to a GitHub Release, and the website's Download button always points to the latest one. Add a line to `CHANGELOG.md` first.

By contributing you agree your work is released under the [MIT License](LICENSE) and that you'll follow the [Code of Conduct](CODE_OF_CONDUCT.md).

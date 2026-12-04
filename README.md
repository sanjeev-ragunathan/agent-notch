<p align="center"><img src="docs/snapshots/banner.png" alt="OpenNotch: everything Claude Code is doing on your Mac, live around the MacBook notch" width="100%"></p>

<p align="center">
  <a href="https://github.com/sanjeev-ragunathan/opennotch/releases/latest/download/OpenNotch.dmg"><b>Download for macOS</b></a> ·
  <a href="https://sanjeevragunathan.com/opennotch/">Website &amp; live demo</a> ·
  <a href="CONTRIBUTING.md">Contribute</a>
</p>

<p align="center">
  <a href="LICENSE"><img alt="MIT License" src="https://img.shields.io/badge/license-MIT-D97757"></a>
  <img alt="macOS 15+" src="https://img.shields.io/badge/macOS-15%2B-black">
  <img alt="Apple Silicon" src="https://img.shields.io/badge/Apple%20Silicon-arm64-black">
  <a href="https://github.com/sanjeev-ragunathan/opennotch/actions/workflows/ci.yml"><img alt="CI" src="https://github.com/sanjeev-ragunathan/opennotch/actions/workflows/ci.yml/badge.svg"></a>
</p>

**OpenNotch** is a small, free, open-source Mac app that turns the MacBook notch into a live window on every Claude Code session you have running: in the terminal, in VS Code or Cursor, and in the Claude desktop app. It covers all your projects at once.

You'll know the moment something finishes or needs you, without hunting through windows.

---

## What you see

### The bar, around the camera

<img src="docs/snapshots/bar-closed.png" width="640" alt="The closed bar">

A snug black bar that blends into the notch:

- **Green:** sessions working right now.
- **Orange:** sessions that need you because they finished, asked a question, or want permission.
- **Yellow ring:** subagents running.
- **Total tokens.**
- **Bit**, the pixel mascot: types while sessions work, waves when one needs you, hops with confetti when one finishes, and sleeps when everything is idle.

You choose what sits left and right of the camera.

### No notch? No problem

<img src="docs/snapshots/note-nonotch.png" width="640" alt="On Macs without a notch, OpenNotch draws its own notch at the top of the screen">

On a Mac without a notch (MacBook Air M1, iMac, an external display), OpenNotch draws its own: solid black, attached to the top edge, with a small gap where a camera would be. It has the same bar, note and panel. Prefer it floating? Choose **A floating pill** in Settings → General.

**More than one display?** Settings → General → Displays has a switch for each connected display. The main one (the built-in display with the notch, or the one with the menu bar) is on by default; turn on any others and each gets its own bar. The panel opens on the display you click, and each display remembers where you dragged its bar.

### Any edge you like

| <img src="docs/snapshots/edge-bottom.png" width="420" alt="Docked to the bottom edge"> | <img src="docs/snapshots/edge-left-note.png" width="300" alt="Docked to the left edge, with a note"> |
|---|---|

Prefer it somewhere else? **Settings → General → Position** puts it on the **bottom**, **left** or **right** edge instead. It keeps the same shape and sits right on that edge of the screen. On the sides, the pieces stack and the panel slides out sideways.

Then **drag the bar** to anywhere along that edge, and it stays there. On the top edge, drag it away from the notch to stand on its own, or drop it over the notch to put it back around the camera. **Reset position** in Settings returns it to the default spot.

### A tap on the shoulder

<img src="docs/snapshots/bar-note.png" width="640" alt="The bar grows a line to say which session is done">

When a session finishes or needs you, the bar grows a line to say which one. Click it to jump straight to that session.

### The panel (click the notch, or ⌥⌘N)

| Stack + Focus | Focus on one session | Compact |
|---|---|---|
| <img src="docs/snapshots/panel-stack.png" width="280" alt="Stack + Focus"> | <img src="docs/snapshots/panel-focus.png" width="280" alt="Focus"> | <img src="docs/snapshots/panel-compact.png" width="280" alt="Compact"> |
| Needs you on top as a stack. Running and idle sessions as chips. | Click a waiting card to see its last message, how long it's been, and an **Open** button. | One line per session: what it's doing right now, tokens, time since your last message. |

Sessions appear by their **Claude Code name** (for example "Fix login tests"), not just their folder, so two sessions in one repo are easy to tell apart. Clicking a session takes you to the exact Terminal or iTerm tab, the right VS Code or Cursor window, or the exact session in the Claude desktop app.

At the bottom of the panel are **5-hour and weekly usage**, **CPU**, **GPU** and **RAM**, each shown as percent used, with reset times. Pick which ones show in **Settings → Panel → Meters at the bottom**.

### Make it yours

<img src="docs/snapshots/settings-bar.png" width="640" alt="OpenNotch Settings: drag the bar's pieces left or right of the camera">

In **Settings** (click Bit in the menu bar), drag the bar's pieces to either side of the camera, choose the drop-down note or the panel layout, and turn on optional update checks.

---

## Install

### One line in Terminal (easiest)

```bash
curl -fsSL https://sanjeevragunathan.com/opennotch/install.sh | sh
```

It downloads the latest release from this repo, checks it's really OpenNotch, puts it in Applications and opens it. There's no "Open Anyway" step this way. [Read the script](docs/install.sh) first if you like.

### Homebrew

```bash
brew install --cask sanjeev-ragunathan/tap/opennotch
```

Until the app is notarised, macOS asks the first time you open it: click **Done**, then **Open Anyway** in System Settings → Privacy & Security.

### Download

1. Download **[OpenNotch.dmg](https://github.com/sanjeev-ragunathan/opennotch/releases/latest/download/OpenNotch.dmg)** and drag **OpenNotch** to Applications.
2. Open it. The app isn't notarised by Apple yet, so macOS asks the first time. Click **Done**, then open **System Settings → Privacy & Security** and choose **Open Anyway**.
3. OpenNotch asks once to **connect to Claude Code**. Say yes.

Requires an Apple Silicon Mac on **macOS 15 or newer** with [Claude Code](https://docs.claude.com/en/docs/claude-code).

### From source

```bash
git clone https://github.com/sanjeev-ragunathan/opennotch.git
cd opennotch
./setup.sh
```

You only need Apple's Command Line Tools (`xcode-select --install`); full Xcode isn't required. `setup.sh` builds the app, installs it to `~/Applications`, connects Claude Code and opens it. Run it again to update.

---

## How it works

Everything is read locally. **Nothing about you leaves your Mac**: no account, no telemetry. The only network request is an **optional** update check (off by default), which asks GitHub for the latest version number and sends nothing about you or your sessions.

| You see | It comes from |
|---|---|
| Working / needs you / idle, and the live status ("editing Notch.swift") | Claude Code **hooks**. Each event is handed to the app as a tiny file. Hooks run with `async: true`, so they never slow Claude Code down, and they do nothing when the app isn't running. |
| The quoted last message in Focus | The `Stop` hook's `last_assistant_message`; for permissions, the command it wants to run. |
| Subagents running | `SubagentStart` / `SubagentStop` hooks. |
| Session names | Claude Code's live session list (`~/.claude/sessions`) and the hooks' `session_title`. |
| Tokens per session, today, all-time | Transcripts in `~/.claude/projects`. Only new lines are read, so it stays light even with gigabytes of history. Each message is counted once. |
| 5-hour and weekly used | A few seconds after any Claude Code session replies (terminal, desktop app or editor), OpenNotch runs Claude Code's own `/usage` in the background: no prompt, no tokens, nothing added to your history, at most once a minute. Also the `rate_limits` data Claude Code passes to status lines (terminal sessions), saved by a tiny status line script that prints nothing; if you already had a status line, it keeps working. Falls back to Claude Code's local usage cache. Pro, Max and Ultra plans. |
| CPU, GPU | macOS host statistics and the GPU's own counters. No admin password. |

**What connecting changes:** OpenNotch backs up `~/.claude/settings.json`, then merges in nine async hooks and a status line. Your other settings and hooks are untouched. **Settings → General → Remove hooks**, or `./uninstall.sh`, puts everything back.

**What it can't see:** regular chats in the Claude desktop app and on claude.ai, because nothing about them is stored on your Mac. Claude Code sessions anywhere (terminal, editors, the desktop app's Code tab) all show up. The background `/usage` run isn't a documented Claude Code feature, so if it ever stops working the numbers fall back to the status line (terminal sessions) and the panel says how old they are. **Settings → Panel → Refresh limits after each reply** turns it off.

---

## Updating

- **Automatic (optional):** turn on **Settings → General → Check for updates automatically**. Once a day OpenNotch checks this repo's releases. When there's a new version, **Update to …** appears in the menu bar. One click downloads it, swaps the app and relaunches.
- **Manually:** download the latest [OpenNotch.dmg](https://github.com/sanjeev-ragunathan/opennotch/releases/latest/download/OpenNotch.dmg) and replace the app, or in a clone run `git pull && ./setup.sh`.

Your settings and hooks are kept either way.

## Uninstall

In the app: **Settings → General → Remove hooks**, then quit and delete the app. Or, from a clone:

```bash
./uninstall.sh
```

This removes only what OpenNotch added. Your settings backups are kept in `~/.opennotch/backups` unless you pass `--purge`.

---

## Contributing

OpenNotch is built in the open and contributions are very welcome: bug reports, ideas, design tweaks, new bar pieces, support for more terminals. Start with **[CONTRIBUTING.md](CONTRIBUTING.md)**. It takes about two minutes to get a dev build running.

Ideas we'd love help with:

- [ ] Notarised builds so the first launch doesn't need **Open Anyway**
- [ ] Exact-tab jumping for Ghostty, Warp and WezTerm
- [ ] More mascots and themes
- [ ] Intel Mac support
- [ ] Localisation

## License

[MIT](LICENSE). OpenNotch is an independent community project for Claude Code. It is not made by, endorsed by, or affiliated with Anthropic. "Claude" is a trademark of Anthropic. Bit is an original character.

Background photo: ["Golden Gate Bridge"](https://commons.wikimedia.org/wiki/File:GoldenGateBridge-001.jpg) by Rich Niewiroski Jr., [CC BY 2.5](https://creativecommons.org/licenses/by/2.5/), resized and cropped. See [docs/CREDITS.md](docs/CREDITS.md).

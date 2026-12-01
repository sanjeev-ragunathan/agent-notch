# Agent Notch

A small, live window into everything Claude Code is doing on your Mac, sitting around the MacBook notch.
Across every session and project, not just one chat.

<p align="center"><img src="docs/snapshots/bar-closed.png" width="620" alt="The closed bar: running, waiting and subagent counts, the mascot, and total tokens either side of the camera"></p>

- **Bit**, an original pixel mascot, types while sessions work, waves when one needs you, hops with confetti when one finishes, and sleeps when everything is idle.
- **At a glance:** sessions running (green), needing you (orange: finished, a question, or a permission), subagents running (yellow ring), total tokens. Sessions are shown by their Claude Code name, not just their folder. You choose what sits left and right of the camera.
- **A tap on the shoulder:** when a session finishes or needs permission, the bar grows a line to say which one. Click it to jump straight to that session.
- **The panel** (click the notch, or ⌥⌘N): what needs you first, each with its last message and an **Open** button that takes you to the right terminal tab or editor window. Then running and idle sessions, 5-hour and weekly limits, CPU and GPU.

| Stack + Focus | Focus on one session | Compact |
|---|---|---|
| <img src="docs/snapshots/panel-stack.png" width="300" alt="Stack + Focus panel"> | <img src="docs/snapshots/panel-focus.png" width="300" alt="Focus view of one waiting session"> | <img src="docs/snapshots/panel-compact.png" width="300" alt="Compact panel"> |

*For Claude Code. Agent Notch is an independent open-source project, not made by or affiliated with Anthropic.*

## Install

Requirements: an Apple Silicon Mac on macOS 15 or newer, and Claude Code. You need Swift, which comes with Apple's Command Line Tools (`xcode-select --install`); full Xcode isn't needed.

```bash
git clone <this repo> agent-notch
cd agent-notch
./setup.sh
```

`setup.sh` builds the app, installs it to `~/Applications/Agent Notch.app`, copies two small helper scripts to `~/.agent-notch/bin`, connects Claude Code (see below) and opens the app. Run it again any time to update.

Settings live behind the mascot in the menu bar: what goes in the bar, Stack + Focus or Compact, glass style, open on click or hover, launch at login.

## How it works

Everything is read locally. Nothing leaves your Mac: no account, no network access, no telemetry.

| What you see | Where it comes from |
|---|---|
| Working / needs you / idle, the live status ("editing Notch.swift") | Claude Code **hooks**. Each event is handed to the app as a tiny file in `~/.agent-notch/spool`. Hooks run with `async: true`, so they never slow Claude Code down, and do nothing if the app isn't running. |
| The quoted last message in Focus | The `Stop` hook's `last_assistant_message`; for permissions, the command it wants to run. |
| Subagents running | `SubagentStart` / `SubagentStop` hooks. |
| Tokens per session, today, all-time | Transcripts in `~/.claude/projects` (each message counted once; only new lines are read, so it stays light even with gigabytes of history), plus Claude Code's daily stats cache for history older than the transcripts. |
| 5-hour and weekly used | The `rate_limits` data Claude Code passes to status lines, saved by a tiny status line script (it prints nothing, and if you already had a status line it still runs). Falls back to Claude Code's local usage cache. The panel says which source it used and how old it is. |
| CPU, GPU | macOS host statistics and the GPU's own counters. No admin password. |
| Sessions open before you installed | Claude Code's live session list in `~/.claude/sessions` (read-only backup). |

### What `setup.sh` changes in `~/.claude/settings.json`

It backs the file up to `~/.agent-notch/backups/` first, then **merges** in:

- one async hook for each of `SessionStart`, `UserPromptSubmit`, `PreToolUse`, `PermissionRequest`, `Notification`, `Stop`, `SubagentStart`, `SubagentStop`, `SessionEnd`, all pointing to `~/.agent-notch/bin/agent-notch-hook`
- `statusLine` → `~/.agent-notch/bin/agent-notch-statusline` (your previous status line command, if any, is saved and still runs)

Your other settings and hooks are left exactly as they were. Hooks apply to sessions started after setup; sessions that were already open still appear, with less detail.

### What it can't see

Only Claude Code writes local files. Claude Code sessions in the terminal, in VS Code / Cursor and in the Claude desktop app all show up. Regular chats in the Claude desktop app and on claude.ai don't, because nothing about them is stored on your Mac.

## Uninstall

```bash
./uninstall.sh
```

Removes only what setup added: its hooks and status line (restoring yours), the app, the login item and `~/.agent-notch`. Backups of your settings file are kept in `~/.agent-notch/backups` unless you run `./uninstall.sh --purge`.

## Development

```bash
swift build                                   # debug build
.build/debug/AgentNotch --demo                # run with demo sessions
.build/debug/AgentNotch --snapshot docs/snapshots   # re-render the README images
./scripts/build-app.sh                        # build "Agent Notch.app" into ./build
```

Other flags: `--install-hooks`, `--uninstall-hooks`, `--hooks-status`, `--geometry`, `--toggle` (open or close the panel of the running app). Set `AGENT_NOTCH_CLAUDE_SETTINGS=/path/to/copy.json` to test the hook installer on a copy of your settings.

Sources are in `Sources/AgentNotch`:

- **Data:** `SessionStore` (state), `HookSpool`, `Registry`, `TranscriptScanner`, `Limits`, `SystemStats`
- **UI:** `IslandView`, `PanelView`, `Mascot`, `NotchWindow`, `SettingsView`

## License

MIT. See [LICENSE](LICENSE).

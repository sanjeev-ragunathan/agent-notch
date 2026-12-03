# Changelog

## Unreleased

- **Settings no longer make the notch jump:** changing a display, the Spaces option or the no-notch look used to rebuild every bar, so they all blinked and jumped. Now only a bar that really changes is rebuilt (moving it to another edge, or Reset position, still moves it).
- **On every display you want** ([#14](https://github.com/sanjeev-ragunathan/opennotch/issues/14)): Settings → General → Displays has a switch for each connected display. The main display is on by default (the built-in one with the notch, or the one with the menu bar); turn on extended displays and each gets its own bar. The panel opens on the display you click (the shortcut and menu open it where the mouse is). Replaces "Use on Macs without a notch".
- **Needs you looks like a stack again:** the cards waiting behind the front one are as tall as it and peek out below, so the stack shows whatever the card's height.
- **5-hour and weekly limits stay fresh from any app** ([#12](https://github.com/sanjeev-ragunathan/opennotch/issues/12)): a few seconds after any Claude Code session replies, in the terminal, the desktop app or an editor, OpenNotch runs Claude Code's own `/usage` in the background (no tokens, nothing saved to your history, at most once a minute) and shows the result. Also when you open the panel and every 5 minutes during long turns. Settings → Panel → Refresh limits after each reply turns it off. A new terminal session also no longer wipes the last numbers before its first reply.
- **Choose your meters:** Settings → Panel → Meters at the bottom has a switch each for 5-hour, Weekly, CPU, GPU and RAM. The ones you turn off aren't measured either.
- **Smoother opening and closing on every edge:** the panel and its contents now move as one piece. Opening, the contents come in just after the shape; closing, they shrink back into the bar with the shape and fade just before it, so nothing (like the orange Needs you cards) lingers.
- **Drag it anywhere along its edge.** Grab the bar and move it; each edge and display remembers its spot. On top, drop it over the notch to snap back around the camera, or anywhere else to stand on its own. Settings → General → Reset position puts it back.
- **Smoother opening on every edge:** the edge it hugs stays black as the panel grows out of it, and the black fades away quickly opening and comes back only at the end of closing.

## 0.2.1 (2026-12-02)

- **Any edge:** Settings → General → Position puts OpenNotch on the bottom, left or right edge (top stays around the notch). Same shape turned to face the edge, sitting right on it; on the sides the pieces stack and the note and panel slide out sideways.
- **RAM used** in the panel and as a bar piece, like CPU and GPU. Shown as percent used, the same "Memory Used" as Activity Monitor. `--stats` prints CPU, GPU and RAM.

## 0.2.0 (2026-12-01)

- **New name: OpenNotch** (was Agent Notch). Your settings, backups and Claude Code connection move over automatically the first time it runs; `setup.sh` and the installer remove the old app.
- **Install in one line:** `curl -fsSL https://sanjeevragunathan.com/opennotch/install.sh | sh`, with no "Open Anyway" step. Also on Homebrew: `brew install --cask sanjeev-ragunathan/tap/opennotch`.
- **Opens the exact Claude Desktop session** you click, and shows Desktop's own session titles.
- **Markdown in previews:** bold, italics, code and links render in Needs you.
- **Macs without a notch** get a real-looking black notch at the top edge (the floating pill is still in Settings).
- Website: the drop-down note widens evenly in every browser, Compact columns fit, both panel options sit in equal tiles, and Download shows a short guide for macOS's first-open prompt.
- Settings: the bar preview shows your own desktop picture.

## 0.1.3 (2026-11-30)

- **Total tokens match Claude Code's `/stats`:** Claude Code's saved totals for past days, plus a live count for today, counted the same way it counts (every saved record).
- **Optional updates:** Settings → General → Check for updates automatically (off by default). Once a day it asks GitHub for the latest version; Update appears in the menu bar and installs in one click.

## 0.1.2 (2026-11-30)

- **Accurate all-time tokens:** the total now starts from Claude Code's own total (what `/stats` shows) and adds only what was used since Claude Code last saved it, minute by minute. Before, it could freeze or lag between Claude Code's saves.
- Picks up Claude Code's refreshed total within 10 seconds.
- `--totals` prints the app's total next to Claude Code's, for checking.

## 0.1.1 (2026-11-30)

- Removed the Frost glass style.
- Macs without a notch get a rounded pill under the menu bar, and a panel rounded on all sides.
- 5-hour and weekly usage refresh every 5 seconds, using whichever source is newest.
- The bar stays exactly notch height when closed.

## 0.1.0 (2026-11-30)

First public release.

- **Notch bar:** fits its contents either side of the camera on any MacBook (a pill on Macs without a notch). Shows running, needs-you and subagent counts, Bit the mascot and total tokens. You choose what sits left and right of the camera by dragging pieces in Settings.
- **Drop-down note:** the bar grows a line when a session finishes or needs you. Click it to jump into Focus.
- **Panel:** Stack + Focus (with the last message and an Open button) or Compact.
- **Session names**, not just folders. "Needs you" covers finished, a question, or a permission.
- **Usage:** 5-hour and weekly used with reset times, plus CPU and GPU.
- **Spaces:** stays visible while you switch Spaces.
- **Setup:** connects to Claude Code with async hooks and a status line, after a backup; easy to remove.
- **Downloadable DMG:** the app installs its own helpers and asks once to connect.

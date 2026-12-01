# Changelog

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

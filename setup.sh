#!/bin/sh
# OpenNotch setup: build the app, install its helper scripts, connect Claude Code, open it.
# Safe to run again. Your ~/.claude/settings.json is backed up before anything changes.
set -e
cd "$(dirname "$0")"

say() { printf '\n\033[1m%s\033[0m\n' "$1"; }

say "OpenNotch setup"
[ "$(uname -s)" = "Darwin" ] || { echo "OpenNotch only runs on macOS."; exit 1; }
major=$(sw_vers -productVersion | cut -d. -f1)
[ "$major" -ge 15 ] || { echo "OpenNotch needs macOS 15 or newer (you have $(sw_vers -productVersion))."; exit 1; }
[ "$(uname -m)" = "arm64" ] || { echo "OpenNotch is built for Apple Silicon Macs."; exit 1; }
if ! command -v swift >/dev/null 2>&1; then
  echo "Swift isn't installed. Run this, then run ./setup.sh again:"
  echo "  xcode-select --install"
  exit 1
fi
[ -d "$HOME/.claude" ] || echo "Note: ~/.claude doesn't exist yet. OpenNotch will start showing data once you use Claude Code."

say "1/4  Building the app"
./scripts/build-app.sh

say "2/4  Installing to ~/Applications"
# Moving over from Agent Notch (this app's old name, up to 0.1.3): quit and remove the old app,
# and bring its folder (backups, cache, your original status line) along.
for old in "$HOME/Applications/Agent Notch.app" "/Applications/Agent Notch.app"; do
  if [ -d "$old" ]; then
    osascript -e 'tell application id "dev.agentnotch.AgentNotch" to quit' >/dev/null 2>&1 || true
    "$old/Contents/MacOS/AgentNotch" --unregister-login >/dev/null 2>&1 || true
    sleep 1
    rm -rf "$old" && echo "› Removed the old Agent Notch app ($old)"
  fi
done
if [ -d "$HOME/.agent-notch" ] && [ ! -d "$HOME/.opennotch" ]; then mv "$HOME/.agent-notch" "$HOME/.opennotch"; fi
mkdir -p "$HOME/Applications"
osascript -e 'tell application id "dev.opennotch.OpenNotch" to quit' >/dev/null 2>&1 || true
sleep 1
rm -rf "$HOME/Applications/OpenNotch.app"
cp -R "build/OpenNotch.app" "$HOME/Applications/"
echo "› ~/Applications/OpenNotch.app"

say "3/4  Installing helper scripts to ~/.opennotch/bin"
mkdir -p "$HOME/.opennotch/bin"
install -m 755 scripts/opennotch-hook "$HOME/.opennotch/bin/opennotch-hook"
install -m 755 scripts/opennotch-statusline "$HOME/.opennotch/bin/opennotch-statusline"

say "4/4  Connecting Claude Code (merging into ~/.claude/settings.json)"
"$HOME/Applications/OpenNotch.app/Contents/MacOS/OpenNotch" --install-hooks

open "$HOME/Applications/OpenNotch.app"
say "Done. Look at your notch."
echo "Hooks apply to Claude Code sessions started from now on; already-open sessions still show up, with less detail."
echo "Settings: click the mascot in the menu bar. Uninstall: ./uninstall.sh"

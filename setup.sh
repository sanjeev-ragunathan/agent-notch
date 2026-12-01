#!/bin/sh
# Agent Notch setup: build the app, install its helper scripts, connect Claude Code, open it.
# Safe to run again. Your ~/.claude/settings.json is backed up before anything changes.
set -e
cd "$(dirname "$0")"

say() { printf '\n\033[1m%s\033[0m\n' "$1"; }

say "Agent Notch setup"
[ "$(uname -s)" = "Darwin" ] || { echo "Agent Notch only runs on macOS."; exit 1; }
major=$(sw_vers -productVersion | cut -d. -f1)
[ "$major" -ge 15 ] || { echo "Agent Notch needs macOS 15 or newer (you have $(sw_vers -productVersion))."; exit 1; }
[ "$(uname -m)" = "arm64" ] || { echo "Agent Notch is built for Apple Silicon Macs."; exit 1; }
if ! command -v swift >/dev/null 2>&1; then
  echo "Swift isn't installed. Run this, then run ./setup.sh again:"
  echo "  xcode-select --install"
  exit 1
fi
[ -d "$HOME/.claude" ] || echo "Note: ~/.claude doesn't exist yet. Agent Notch will start showing data once you use Claude Code."

say "1/4  Building the app"
./scripts/build-app.sh

say "2/4  Installing to ~/Applications"
mkdir -p "$HOME/Applications"
osascript -e 'tell application id "dev.agentnotch.AgentNotch" to quit' >/dev/null 2>&1 || true
sleep 1
rm -rf "$HOME/Applications/Agent Notch.app"
cp -R "build/Agent Notch.app" "$HOME/Applications/"
echo "› ~/Applications/Agent Notch.app"

say "3/4  Installing helper scripts to ~/.agent-notch/bin"
mkdir -p "$HOME/.agent-notch/bin"
install -m 755 scripts/agent-notch-hook "$HOME/.agent-notch/bin/agent-notch-hook"
install -m 755 scripts/agent-notch-statusline "$HOME/.agent-notch/bin/agent-notch-statusline"

say "4/4  Connecting Claude Code (merging into ~/.claude/settings.json)"
"$HOME/Applications/Agent Notch.app/Contents/MacOS/AgentNotch" --install-hooks

open "$HOME/Applications/Agent Notch.app"
say "Done. Look at your notch."
echo "Hooks apply to Claude Code sessions started from now on; already-open sessions still show up, with less detail."
echo "Settings: click the mascot in the menu bar. Uninstall: ./uninstall.sh"

#!/bin/sh
# Agent Notch uninstall: removes only what setup added.
# - Agent Notch's hooks and status line in ~/.claude/settings.json (backed up first;
#   your own hooks and status line are kept or restored)
# - ~/Applications/Agent Notch.app and the login item
# - ~/.agent-notch (helper scripts, cache); settings backups are kept unless you pass --purge
set -e
cd "$(dirname "$0")"
APP="$HOME/Applications/Agent Notch.app"
BIN="$APP/Contents/MacOS/AgentNotch"

echo "Quitting Agent Notch…"
osascript -e 'tell application id "dev.agentnotch.AgentNotch" to quit' >/dev/null 2>&1 || true
sleep 1

echo "Removing hooks from ~/.claude/settings.json…"
if [ -x "$BIN" ]; then
  "$BIN" --uninstall-hooks
elif [ -x ".build/release/AgentNotch" ]; then
  .build/release/AgentNotch --uninstall-hooks
else
  echo "App binary not found; building it just to remove the hooks…"
  swift build -c release >/dev/null && .build/release/AgentNotch --uninstall-hooks
fi

[ -x "$BIN" ] && "$BIN" --unregister-login >/dev/null 2>&1 || true
rm -rf "$APP"

if [ "$1" = "--purge" ]; then
  rm -rf "$HOME/.agent-notch"
  echo "Removed ~/.agent-notch, including settings backups."
else
  find "$HOME/.agent-notch" -mindepth 1 -maxdepth 1 ! -name backups -exec rm -rf {} + 2>/dev/null || true
  echo "Kept your settings.json backups in ~/.agent-notch/backups (run ./uninstall.sh --purge to delete them too)."
fi
echo "Agent Notch is uninstalled."

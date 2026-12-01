#!/bin/sh
# OpenNotch uninstall: removes only what setup added.
# - OpenNotch's hooks and status line in ~/.claude/settings.json (backed up first;
#   your own hooks and status line are kept or restored)
# - ~/Applications/OpenNotch.app and the login item
# - ~/.opennotch (helper scripts, cache); settings backups are kept unless you pass --purge
set -e
cd "$(dirname "$0")"
APP="$HOME/Applications/OpenNotch.app"
BIN="$APP/Contents/MacOS/OpenNotch"

echo "Quitting OpenNotch…"
osascript -e 'tell application id "dev.opennotch.OpenNotch" to quit' >/dev/null 2>&1 || true
sleep 1

echo "Removing hooks from ~/.claude/settings.json…"
if [ -x "$BIN" ]; then
  "$BIN" --uninstall-hooks
elif [ -x ".build/release/OpenNotch" ]; then
  .build/release/OpenNotch --uninstall-hooks
else
  echo "App binary not found; building it just to remove the hooks…"
  swift build -c release >/dev/null && .build/release/OpenNotch --uninstall-hooks
fi

[ -x "$BIN" ] && "$BIN" --unregister-login >/dev/null 2>&1 || true
rm -rf "$APP"

if [ "$1" = "--purge" ]; then
  rm -rf "$HOME/.opennotch"
  echo "Removed ~/.opennotch, including settings backups."
else
  find "$HOME/.opennotch" -mindepth 1 -maxdepth 1 ! -name backups -exec rm -rf {} + 2>/dev/null || true
  echo "Kept your settings.json backups in ~/.opennotch/backups (run ./uninstall.sh --purge to delete them too)."
fi
echo "OpenNotch is uninstalled."

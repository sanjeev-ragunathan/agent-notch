#!/bin/sh
# Agent Notch installer.
#   curl -fsSL https://sanjeevragunathan.com/agent-notch/install.sh | sh
#
# Downloads the latest AgentNotch.dmg from this project's GitHub releases, checks it
# really contains Agent Notch, copies the app into Applications and opens it.
# Files downloaded with curl aren't flagged by macOS, so there's no "Open Anyway" step.
# Read before you run: https://github.com/sanjeev-ragunathan/agent-notch/blob/main/docs/install.sh
set -eu

REPO="sanjeev-ragunathan/agent-notch"
URL="https://github.com/$REPO/releases/latest/download/AgentNotch.dmg"
APP="Agent Notch.app"
BUNDLE_ID="dev.agentnotch.AgentNotch"

say() { printf '› %s\n' "$1"; }
die() { printf '✗ %s\n' "$1" >&2; exit 1; }

[ "$(uname -s)" = "Darwin" ] || die "Agent Notch runs on macOS only."
[ "$(uname -m)" = "arm64" ] || die "Agent Notch needs an Apple Silicon Mac."
major=$(sw_vers -productVersion | cut -d. -f1)
[ "$major" -ge 15 ] || die "Agent Notch needs macOS 15 or newer."

# Where to install: replace an existing copy, else /Applications, else ~/Applications.
# (AGENT_NOTCH_DEST installs somewhere else and doesn't touch a running copy; used for testing.)
if [ -n "${AGENT_NOTCH_DEST:-}" ]; then DEST="$AGENT_NOTCH_DEST"; mkdir -p "$DEST"
elif [ -d "/Applications/$APP" ]; then DEST="/Applications"
elif [ -d "$HOME/Applications/$APP" ]; then DEST="$HOME/Applications"
elif [ -w "/Applications" ]; then DEST="/Applications"
else DEST="$HOME/Applications"; mkdir -p "$DEST"
fi

WORK=$(mktemp -d)
MNT="$WORK/mnt"
cleanup() { hdiutil detach -quiet "$MNT" 2>/dev/null || true; rm -rf "$WORK"; }
trap cleanup EXIT

say "Downloading the latest Agent Notch…"
curl -fsSL "$URL" -o "$WORK/AgentNotch.dmg" || die "Download failed. Check your connection and try again."

hdiutil attach -nobrowse -readonly -quiet -mountpoint "$MNT" "$WORK/AgentNotch.dmg" || die "Couldn't open the downloaded disk image."
id=$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$MNT/$APP/Contents/Info.plist" 2>/dev/null || true)
[ "$id" = "$BUNDLE_ID" ] || die "The download didn't contain Agent Notch. Nothing was installed."
version=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$MNT/$APP/Contents/Info.plist")

# Quit a running copy so it can be replaced.
[ -n "${AGENT_NOTCH_DEST:-}" ] || { pkill -x AgentNotch 2>/dev/null && sleep 1 || true; }

say "Installing Agent Notch $version into $DEST…"
rm -rf "$DEST/$APP"
ditto "$MNT/$APP" "$DEST/$APP"
xattr -dr com.apple.quarantine "$DEST/$APP" 2>/dev/null || true

[ -n "${AGENT_NOTCH_DEST:-}" ] && { say "Installed to $DEST (not opened)."; exit 0; }
open "$DEST/$APP"
say "Done. Agent Notch is running: look at your notch. It will ask once before connecting to Claude Code."

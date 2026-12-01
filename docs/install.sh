#!/bin/sh
# OpenNotch installer.
#   curl -fsSL https://sanjeevragunathan.com/opennotch/install.sh | sh
#
# Downloads the latest OpenNotch.dmg from this project's GitHub releases, checks it
# really contains OpenNotch, copies the app into Applications and opens it.
# Files downloaded with curl aren't flagged by macOS, so there's no "Open Anyway" step.
# Read before you run: https://github.com/sanjeev-ragunathan/opennotch/blob/main/docs/install.sh
set -eu

REPO="sanjeev-ragunathan/opennotch"
URL="https://github.com/$REPO/releases/latest/download/OpenNotch.dmg"
APP="OpenNotch.app"
BUNDLE_ID="dev.opennotch.OpenNotch"

say() { printf '› %s\n' "$1"; }
die() { printf '✗ %s\n' "$1" >&2; exit 1; }

[ "$(uname -s)" = "Darwin" ] || die "OpenNotch runs on macOS only."
[ "$(uname -m)" = "arm64" ] || die "OpenNotch needs an Apple Silicon Mac."
major=$(sw_vers -productVersion | cut -d. -f1)
[ "$major" -ge 15 ] || die "OpenNotch needs macOS 15 or newer."

# Where to install: replace an existing copy, else /Applications, else ~/Applications.
# (OPENNOTCH_DEST installs somewhere else and doesn't touch a running copy; used for testing.)
if [ -n "${OPENNOTCH_DEST:-}" ]; then DEST="$OPENNOTCH_DEST"; mkdir -p "$DEST"
elif [ -d "/Applications/$APP" ]; then DEST="/Applications"
elif [ -d "$HOME/Applications/$APP" ]; then DEST="$HOME/Applications"
elif [ -w "/Applications" ]; then DEST="/Applications"
else DEST="$HOME/Applications"; mkdir -p "$DEST"
fi

WORK=$(mktemp -d)
MNT="$WORK/mnt"
cleanup() { hdiutil detach -quiet "$MNT" 2>/dev/null || true; rm -rf "$WORK"; }
trap cleanup EXIT

say "Downloading the latest OpenNotch…"
curl -fsSL "$URL" -o "$WORK/OpenNotch.dmg" || die "Download failed. Check your connection and try again."

hdiutil attach -nobrowse -readonly -quiet -mountpoint "$MNT" "$WORK/OpenNotch.dmg" || die "Couldn't open the downloaded disk image."
id=$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$MNT/$APP/Contents/Info.plist" 2>/dev/null || true)
[ "$id" = "$BUNDLE_ID" ] || die "The download didn't contain OpenNotch. Nothing was installed."
version=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$MNT/$APP/Contents/Info.plist")

# Moving over from Agent Notch (this app's old name, up to 0.1.3): quit and remove the old app,
# and bring its folder (backups, cache, your original status line) along.
[ -n "${OPENNOTCH_DEST:-}" ] || for old in "$HOME/Applications/Agent Notch.app" "/Applications/Agent Notch.app"; do
  if [ -d "$old" ]; then
    osascript -e 'tell application id "dev.agentnotch.AgentNotch" to quit' >/dev/null 2>&1 || true
    "$old/Contents/MacOS/AgentNotch" --unregister-login >/dev/null 2>&1 || true
    sleep 1
    rm -rf "$old" && echo "› Removed the old Agent Notch app ($old)"
  fi
done
if [ -d "$HOME/.agent-notch" ] && [ ! -d "$HOME/.opennotch" ]; then mv "$HOME/.agent-notch" "$HOME/.opennotch"; fi

# Quit a running copy so it can be replaced.
[ -n "${OPENNOTCH_DEST:-}" ] || { pkill -x OpenNotch 2>/dev/null && sleep 1 || true; }

say "Installing OpenNotch $version into $DEST…"
rm -rf "$DEST/$APP"
ditto "$MNT/$APP" "$DEST/$APP"
xattr -dr com.apple.quarantine "$DEST/$APP" 2>/dev/null || true

[ -n "${OPENNOTCH_DEST:-}" ] && { say "Installed to $DEST (not opened)."; exit 0; }
open "$DEST/$APP"
say "Done. OpenNotch is running: look at your notch. It will ask once before connecting to Claude Code."

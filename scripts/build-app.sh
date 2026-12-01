#!/bin/sh
# Builds "OpenNotch.app" into ./build using Swift Package Manager.
# Needs only the Xcode Command Line Tools (xcode-select --install), not full Xcode.
set -e
cd "$(dirname "$0")/.."

echo "› Building (release)…"
swift build -c release --arch arm64 >/dev/null

APP="build/OpenNotch.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c release --arch arm64 --show-bin-path)/OpenNotch" "$APP/Contents/MacOS/OpenNotch"
cp Resources/Info.plist "$APP/Contents/Info.plist"
[ -f Resources/AppIcon.icns ] && cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
# Helper scripts ship inside the app; it installs them to ~/.opennotch/bin itself.
install -m 755 scripts/opennotch-hook "$APP/Contents/Resources/opennotch-hook"
install -m 755 scripts/opennotch-statusline "$APP/Contents/Resources/opennotch-statusline"

# Ad-hoc signature so macOS runs a locally built app without complaints.
codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || true
echo "› Built $APP"

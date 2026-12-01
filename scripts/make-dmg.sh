#!/bin/sh
# Builds "OpenNotch.app" and packs it into build/OpenNotch.dmg
# (drag-to-Applications window). Used by the release workflow and for local testing.
set -e
cd "$(dirname "$0")/.."
./scripts/build-app.sh

STAGE=build/dmg
rm -rf "$STAGE" build/OpenNotch.dmg
mkdir -p "$STAGE"
cp -R "build/OpenNotch.app" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
cat > "$STAGE/If it won't open.txt" <<'TXT'
OpenNotch isn't notarised by Apple yet, so macOS asks you to allow it once.

1. Drag OpenNotch into Applications, then open it.
2. When macOS says "OpenNotch" Not Opened, click Done.
3. Open System Settings > Privacy & Security, scroll down, and click
   Open Anyway next to OpenNotch. Confirm with your password or Touch ID.

Or skip these steps: paste this into Terminal instead.
  curl -fsSL https://sanjeevragunathan.com/opennotch/install.sh | sh
TXT
hdiutil create -volname "OpenNotch" -srcfolder "$STAGE" -ov -format UDZO build/OpenNotch.dmg >/dev/null
rm -rf "$STAGE"
echo "› Built build/OpenNotch.dmg ($(du -h build/OpenNotch.dmg | cut -f1))"

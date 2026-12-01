#!/bin/sh
# Builds "Agent Notch.app" and packs it into build/AgentNotch.dmg
# (drag-to-Applications window). Used by the release workflow and for local testing.
set -e
cd "$(dirname "$0")/.."
./scripts/build-app.sh

STAGE=build/dmg
rm -rf "$STAGE" build/AgentNotch.dmg
mkdir -p "$STAGE"
cp -R "build/Agent Notch.app" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
cat > "$STAGE/If it won't open.txt" <<'TXT'
Agent Notch isn't notarised by Apple yet, so macOS asks you to allow it once.

1. Drag Agent Notch into Applications, then open it.
2. When macOS says "Agent Notch" Not Opened, click Done.
3. Open System Settings > Privacy & Security, scroll down, and click
   Open Anyway next to Agent Notch. Confirm with your password or Touch ID.

Or skip these steps: paste this into Terminal instead.
  curl -fsSL https://sanjeevragunathan.com/agent-notch/install.sh | sh
TXT
hdiutil create -volname "Agent Notch" -srcfolder "$STAGE" -ov -format UDZO build/AgentNotch.dmg >/dev/null
rm -rf "$STAGE"
echo "› Built build/AgentNotch.dmg ($(du -h build/AgentNotch.dmg | cut -f1))"

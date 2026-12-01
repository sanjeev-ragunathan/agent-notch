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
hdiutil create -volname "Agent Notch" -srcfolder "$STAGE" -ov -format UDZO build/AgentNotch.dmg >/dev/null
rm -rf "$STAGE"
echo "› Built build/AgentNotch.dmg ($(du -h build/AgentNotch.dmg | cut -f1))"

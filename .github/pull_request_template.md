## What this changes

<!-- One or two sentences. Link the issue: Fixes #123 -->

## Screenshots

<!-- For UI changes: before / after. `.build/debug/AgentNotch --snapshot docs/snapshots` renders them. -->

## Checklist

- [ ] `swift build` passes
- [ ] Tried it in the real app (`./scripts/build-app.sh`, then open `build/Agent Notch.app`)
- [ ] No network calls, hooks stay async, settings.json is only merged after a backup (see CONTRIBUTING.md)
- [ ] Idle CPU still near zero (Activity Monitor)
- [ ] CHANGELOG.md updated if users will notice

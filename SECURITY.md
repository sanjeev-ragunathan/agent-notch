# Security

Agent Notch edits `~/.claude/settings.json` and runs small hook scripts, so we take security seriously.

**Please don't open a public issue for a vulnerability.** Report it privately using GitHub's **[Report a vulnerability](https://github.com/sanjeev-ragunathan/agent-notch/security/advisories/new)** form. You'll get a reply within a few days.

Things in scope include anything that could:

- run unexpected code through the hook or status line scripts
- damage or leak the contents of `~/.claude` or transcripts
- send data off the Mac

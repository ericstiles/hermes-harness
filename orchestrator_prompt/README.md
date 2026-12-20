# Hermes orchestrator prompt

[ORCHESTRATOR_PROMPT.md](ORCHESTRATOR_PROMPT.md) is a prompt for a Claude Code session that keeps
Hermes working through a repo's beads queue and keeps its PRs reviewed. It is the whole file:
there is no fenced block inside it, so paste all of it.

## To run it

1. Open a new herdr tab in the target repo (e.g. `~/repo/organize_music`).
2. Start `claude`, then type `/loop` with no interval, so the session sets its own pace.
3. Paste the contents of `ORCHESTRATOR_PROMPT.md`.

The prompt is written for `organize_music`. For another target repo, change the repo path on the
first line of `ORCHESTRATOR_PROMPT.md`, the sandbox token probe in setup step 3, the gateway restart
command `hermes -p organize_music gateway restart`, and the "restart the organize_music Hermes
gateway" item in the Authority section. Find them by that text, not by line number.

## What it does

- **First tick:** runs `bd dolt pull` and `hermes-status`; starts `hermes-review --watch 300`
  in a tab named `hermes-review`; checks that `GH_TOKEN` is present in the sandbox without
  printing it; runs `hermes-launch --max 10`, which opens the `hermes-run` tab.
- **Later ticks, every 20-30 minutes:** leaves a running Hermes loop alone. When the run ends it
  runs `hermes-supervise` and relaunches, splits beads or restarts the gateway as needed, and
  triages review-fix beads and merged PRs.
- **Stops** when `bd ready` is empty, no run is active and no `bd/*` PRs are open. It also stops
  and notifies you on an auth failure the gateway restart does not fix, the relaunch limit, or
  anything destructive.

## What it may do without asking

It may create, split, supersede and close beads, run `bd dolt pull` and `bd dolt push`, relaunch
runs, and rebase-merge a PR that `hermes-review` approved but did not merge. The last two are
stronger than the "Still ask first" rule in this repository's `CLAUDE.md`, which covers merging a
PR and `bd dolt push`; remove them from the prompt's Authority section (and the "After any bead
change: `bd dolt push`" line) if you want those steps to wait for you.

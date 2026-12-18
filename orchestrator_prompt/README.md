# Hermes orchestrator prompt

[ORCHESTRATOR_PROMPT.md](ORCHESTRATOR_PROMPT.md) is a prompt for a Claude Code session that keeps
Hermes working through a repo's beads queue and keeps its PRs reviewed. It is the whole file:
there is no fenced block inside it, so paste all of it.

## To run it

1. Open a new herdr tab in the target repo (e.g. `~/repo/organize_music`).
2. Start `claude`, then type `/loop` with no interval, so the session sets its own pace.
3. Paste the contents of `ORCHESTRATOR_PROMPT.md`.

The prompt names `organize_music` and its sandbox; edit those lines for another target repo.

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

It may create, split, supersede and close beads, relaunch runs, and rebase-merge a PR that
`hermes-review` approved but did not merge. That last permission is stronger than the
"ask before merging" rule in this repository's `CLAUDE.md`; remove it from the prompt's
Authority section if you want merges to wait for you.

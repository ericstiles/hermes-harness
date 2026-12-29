# Project Instructions for AI Agents

This file provides instructions and context for AI coding agents working on this project.

Project-specific agent rules: @AGENTS_LOCAL.md

## Git profile: branch, commit and PR (opt-in)

This repository opts in to a branch-and-PR workflow for interactive sessions;
it replaces the Conservative "do not commit or push" default below. A current
"do not commit" or "do not push" instruction from the user still wins.

- When a change is ready, without asking first: create a branch from
  `origin/main` (`<type>/<short-topic>`, e.g. `docs/drop-model-filter`, or
  `bd/<id>` for bead work), commit with the conventional-commit wrapper
  scripts, push it with `git push -u`, and open a PR against `main` with
  `gh pr create`. Put the bead id and the quality gate result in the PR body.
- This repo has `push.default=upstream`, so a branch that tracks `origin/main`
  pushes to `main`. Always create it untracked and push with an explicit
  destination: `git switch --no-track -c <branch> origin/main`, then
  `git push -u origin HEAD:refs/heads/<branch>`.
- Before every commit, `tests/run_tests.sh` must pass; if it fails, do not
  commit, report the failure.
- Once the PR is open, without asking first: start the `pr-reviewer` agent on
  it in review-only mode ("review PR #N, post the review, do not merge, do not
  close the bead"), then report its verdict, gate result and nits bead. If the
  review asks for changes, fix them on the same branch and start a new
  review-only run.
- Several related changes may share one branch and PR; unrelated changes get
  their own.
- Merging: once the quality gate has passed and the `pr-reviewer` has approved,
  merge without asking, with the rebase merge command on its own (the only
  form the merge guard hook and `.claude/settings.local.json` allow); then
  close the bead with the merge commit and pull `main`. See `AGENTS_LOCAL.md`,
  "Reviewing PRs", for the rest, including starting the next bead while a
  review runs.
- Still ask first (`bd dolt push` is also enforced by an `ask` rule in
  `.claude/settings.json`): pushing to `main`, force-pushing, `bd dolt push`, any other
  merge form, and anything that writes outside this repository (e.g.
  `bin/hermes-setup` into a target repo).

<!-- BEGIN BEADS INTEGRATION v:1 profile:minimal hash:1105d646 -->
## Beads Issue Tracker

This project uses **bd (beads)** for issue tracking. Run `bd prime` to see full workflow context and commands.

### Quick Reference

```bash
bd ready              # Find available work
bd show <id>          # View issue details
bd update <id> --claim  # Claim work
bd close <id>         # Complete work
```

### Rules

- Use `bd` for ALL task tracking — do NOT use TodoWrite, TaskCreate, or markdown TODO lists
- Run `bd prime` for detailed command reference and session close protocol
- Use `bd remember` for persistent knowledge — do NOT use MEMORY.md files

**Architecture in one line:** issues live in a local Dolt DB; sync uses `refs/dolt/data` on your git remote; `.beads/issues.jsonl` is a passive export. See https://github.com/gastownhall/beads/blob/main/docs/core-concepts/sync-concepts.md for details and anti-patterns.

## Agent Context Profiles

The managed Beads block is task-tracking guidance, not permission to override repository, user, or orchestrator instructions.

- **Conservative (default)**: Use `bd` for task tracking. Do not run git commits, git pushes, or Dolt remote sync unless explicitly asked. At handoff, report changed files, validation, and suggested next commands.
- **Minimal**: Keep tool instruction files as pointers to `bd prime`; use the same conservative git policy unless active instructions say otherwise.
- **Team-maintainer**: Only when the repository explicitly opts in, agents may close beads, run quality gates, commit, and push as part of session close. A current "do not commit" or "do not push" instruction still wins.

## Session Completion

This protocol applies when ending a Beads implementation workflow. It is subordinate to explicit user, repository, and orchestrator instructions.

1. **File issues for remaining work** - Create beads for anything that needs follow-up
2. **Run quality gates** (if code changed) - Tests, linters, builds
3. **Update issue status** - Close finished work, update in-progress items
4. **Handle git/sync by active profile**:
   ```bash
   # Conservative/minimal/default: report status and proposed commands; wait for approval.
   git status

   # Team-maintainer opt-in only, unless current instructions forbid it:
   git pull --rebase
   git push
   git status
   ```
5. **Hand off** - Summarize changes, validation, issue status, and any blocked sync/commit/push step

**Critical rules:**
- Explicit user or orchestrator instructions override this Beads block.
- Do not commit or push without clear authority from the active profile or the current user request.
- If a required sync or push is blocked, stop and report the exact command and error.
<!-- END BEADS INTEGRATION -->


## Build & Test

_Add your build and test commands here_

```bash
# Example:
# npm install
# npm test
```

## Architecture Overview

_Add a brief overview of your project architecture_

## Conventions & Patterns

_Add your project-specific conventions here_

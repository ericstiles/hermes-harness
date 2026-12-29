# Hook changes

Epic: `hermes-harness-uhyu` — Hooks rework: enforce with hooks what prompts only ask for.

## Where this comes from
A Reddit post, "10 things that went wrong when I let Claude Code build on its own", and its repo,
[claude-team-kit](https://github.com/ARPeeketi/claude-team-kit) (MIT), were read against this
harness. The post's rule: when something repeats a third time, it becomes a hook or a tool, because a
sentence in a prompt does not hold. Most of the post is already here (the PR-merge guard, the bd notes
guard, the review-only `pr-reviewer`, worktrees). Five gaps are left. Only the kit's `hooks/` carry
over; its research-project machinery and its "ask on every push and PR merge" rule do not.

## The beads

| Bead | P | Title |
|---|---|---|
| `hermes-harness-uhyu.1` | P2 | Hermes work guard: block commands that destroy uncommitted work and deletes outside scratch |
| `hermes-harness-uhyu.2` | P3 | gh_merge_guard fails closed when it crashes |
| `hermes-harness-uhyu.3` | P3 | Permission rule: ask before bd dolt push in Claude sessions |
| `hermes-harness-uhyu.4` | P3 | Rule: record owner decisions in the bead as DECISION notes |
| `hermes-harness-uhyu.5` | P3 | pr-reviewer: one deliberate-break check on new logic |

**`.1` Hermes work guard.** A new Hermes hook, next to `lib/hooks/bd_notes_guard.py`, refuses commands
that throw away uncommitted work (`git restore`, `git checkout -- <path>`, `git reset --hard`,
`git clean`, `git show REV:file > file`, force pushes) and recursive deletes outside scratch folders.
`git checkout --detach origin/main`, which every run uses, stays allowed. Today `PROMPT_HEAD` in
`bin/hermes-run` only asks the agent in words ("never delete uncommitted work"; it also says to commit
an unclean tree as WIP and push it before starting).

**`.2` gh_merge_guard fails closed.** If `.claude/hooks/gh_merge_guard.py` crashes, Claude Code treats
the error as non-blocking and the command runs, merge forms included. The fix wraps `main()` so a
crash blocks with a reason, and adds a test that forces a crash. No real input that crashes it has
been found; this closes the gap before one is.

**`.3` Ask before `bd dolt push`.** `CLAUDE.md` asks for approval in words only. An `ask` rule in
`.claude/settings.json` makes Claude Code stop every time, with a test that pins the rule. `hermes-run`
pushes from a script, so it is not affected.

**`.4` Decisions in the bead.** When the owner decides something about a bead, the session appends a
`DECISION (owner, <date>, '<their words>'): ...` note in the same turn. A decision made only in the
conversation can be lost when it is compacted; `hermes-harness-66y` already carries one in this form.
The rule goes in `AGENTS_LOCAL.md`, not `AGENTS.md`.

**`.5` Reviewer mutation check.** For new non-trivial logic, `pr-reviewer` changes one line in its
throwaway worktree, shows that a new test fails, and restores it. This catches tests that stay green
whatever the code does. Running the new tests against the old code is a related check some reviews
have done by hand; neither check is a written step today.

## Overall impact
- **Safer unattended runs:** a Hermes agent can no longer discard its own uncommitted work or delete
  outside scratch by a command the guard reads, and the guard also blocks the known workaround
  (`git show REV:file > file`).
- **No silent hole in the merge guard:** a crash blocks instead of letting commands through.
- **Pushes of beads data are approved each time** in Claude sessions, by a rule and not by memory.
- **Decisions survive compaction** in the bead, where later sessions and the user can read them.
- **Weak tests are found at review,** not after they have stayed green for weeks.
- **Costs:** one more approval prompt per `bd dolt push`; a slightly longer review; a new test file and
  a few added tests in the gate; and a guard that could block a legitimate command, which is why `.1`
  lists the allowed forms and tests each one.

## Changes to existing work
- `bin/hermes-run` (`.1`, last step): the "never delete uncommitted work" wording in `PROMPT_HEAD` is cut to a pointer to the hook (the WIP rule stays).
  Do not edit it while a `hermes-run` loop is running (`AGENTS_LOCAL.md`).
- `README.md` (`.1`): how to register the new hook in the Hermes config, the same way as the notes guard.
- `.claude/hooks/gh_merge_guard.py` and `tests/merge_guard_tests.sh` (`.2`): crash handling and one test.
  Which commands are allowed does not change.
- `.claude/settings.json` and `CLAUDE.md` (`.3`): an `ask` list with one rule, and one line saying it is enforced.
- `AGENTS_LOCAL.md` (`.4`): a new "Decisions" rule. `AGENTS.md` is unchanged, so no `bin/hermes-setup`
  run into target repos is needed for this epic.
- `.claude/agents/pr-reviewer.md` (`.5`): one new step in the diff review.
- `tests/run_tests.sh` (`.1`): registers the new test file.
- Not changed: `lib/hooks/bd_notes_guard.py` (it fails open on purpose), the rebase-only merge rule, the
  deny list, the kit (not installed).

## Needs from the owner
- **After `.1` lands:** add the new hook to the Hermes config (outside this repo).
- **Unverified for `.1`:** whether the `pi` runtime (`HERMES_RUNTIME=pi`, runs on the host) supports hooks
  at all. If it does not, the README will say that guard does not apply there.
- **Open question:** your global `~/.local/bin/claude-bash-hook` may already block destructive git or `rm`
  commands in interactive sessions. It has not been read; do that before adding any Claude-side
  destructive guard.

## Suggested order
`.2`, `.3` and `.4` are small and independent: do them first. `.5` can go at any time. `.1` is the
largest and needs the `pi` question answered; its last step edits `bin/hermes-run`, so start that
step only when no loop is running.

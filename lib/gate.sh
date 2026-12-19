#!/usr/bin/env bash
# lib/gate.sh — sourced by hermes-run: the target repo's quality gate, run in the Hermes sandbox
# after a run opens its PR (bead hermes-harness-27z). Needs lib/sandbox.sh (hh_sandbox_container).
# bash 3.2 compatible.

# hh_gate_command <repo-root> -> the gate command on stdout: the first fenced block under
# "## Quality gate" in AGENTS_LOCAL.md, comment and blank lines dropped. Exit 1 when there is no
# such file or block, or the block is still the template placeholder (starts with "<"). Only ``` fences
# are recognised, not ~~~.
hh_gate_command() {
  local f="$1/AGENTS_LOCAL.md" cmd
  [ -r "$f" ] || return 1
  cmd=$(awk '
    /^## Quality gate/ { s = 1; next }
    s && /^## /        { exit }
    s && /^```/        { if (inb) exit; inb = 1; next }
    s && inb           { print }' "$f" | sed -e '/^[[:space:]]*#/d' -e '/^[[:space:]]*$/d')
  [ -n "$cmd" ] || return 1
  case $cmd in '<'*) return 1 ;; esac
  printf '%s\n' "$cmd"
}

# hh_gate_run <image> <repo-name> <command> <limit> <outfile> -> the gate's exit status; 2 when it
# could not run at all (no single sandbox container, one that will not start, no clone of the repo in
# it), so the caller skips instead of mistaking docker's error for a failing gate; 124 when it ran
# past <limit>.
hh_gate_run() {
  local c
  c=$(hh_sandbox_container "$1" 2>/dev/null) || return 2
  if [ "$(docker inspect -f '{{.State.Running}}' "$c" 2>/dev/null)" != true ]; then
    docker start "$c" >/dev/null 2>&1 || return 2
  fi
  docker exec "$c" test -d "/workspace/$2/.git" >/dev/null 2>&1 || return 2
  python3 "$WATCHDOG" --limit "$4" --extend 0 --grace 2s --log /dev/null -- \
    docker exec -w "/workspace/$2" "$c" bash -lc "$3" > "$5" 2>&1
}

# hh_gate_prompt <outfile> <exit status> -> the prompt that resumes a session whose PR fails the gate.
hh_gate_prompt() {
  printf '%s' "No human is present; never ask a question. Your PR is open, but the repository's quality gate fails (exit $2). \
Fix it on the PR's branch, run the gate again until it passes, push to the same branch (never main, \
never force-push), and print the PR URL on its own line. Do not open another PR or start another issue. \
The end of the gate output:
$(tail -n 40 "$1")"
}

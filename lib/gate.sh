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

# hh_filelimit_enabled <repo-root>: 0 when AGENTS_LOCAL.md has a "## File limit" section with at least one
# glob (a line starting with "<" is the template placeholder). Mirrors bin/hermes-file-limit.
HH_FILELIMIT_TIMEOUT=5m # a few git calls; a hung docker exec must not hang the loop (exit 124 = could not run)

hh_filelimit_enabled() {
  [ -r "$1/AGENTS_LOCAL.md" ] || return 1
  awk '
    /^## File limit/ { s = 1; next }
    s && /^## /      { exit }
    s && /^```/      { if (inb) exit; inb = 1; next }
    s && inb && $0 !~ /^[[:space:]]*(#|<|$)/ { found = 1 }
    END { exit !found }' "$1/AGENTS_LOCAL.md"
}

# hh_gate_all <image> <repo-name> <command> <limit> <outfile> <repo-root> -> the gate's exit status, else 1 when
# the file limit (bin/hermes-file-limit, piped into the sandbox clone) reports a violation; 2 when the
# gate could not run. Both outputs go to <outfile>. A file-limit check that cannot run is noted there
# and does not fail the gate. Only for a repo whose AGENTS_LOCAL.md opts in (hh_filelimit_enabled).
hh_gate_all() {
  local rc c flrc=0
  hh_gate_run "$1" "$2" "$3" "$4" "$5"; rc=$?
  [ "$rc" != 2 ] || return 2
  if hh_filelimit_enabled "$6"; then
    c=$(hh_sandbox_container "$1" 2>/dev/null) || c=""
    {
      printf '== hermes-file-limit\n'
      if [ -n "$c" ]; then
        python3 "$WATCHDOG" --limit "$HH_FILELIMIT_TIMEOUT" --extend 0 --grace 2s --log /dev/null -- \
          docker exec -i -w "/workspace/$2" "$c" bash -s -- . < "$HARNESS_HOME/bin/hermes-file-limit" 2>&1; flrc=$?
      else flrc=125; fi
      case $flrc in
        0 | 1) ;;
        *) printf 'file limit: could not run (exit %s); not counted\n' "$flrc"; flrc=0 ;;
      esac
    } >> "$5"
  fi
  [ "$rc" != 0 ] || rc=$flrc
  return "$rc"
}

# hh_gate_prompt <outfile> <exit status> -> the prompt that resumes a session whose PR fails the gate.
hh_gate_prompt() {
  printf '%s' "No human is present; never ask a question. Your PR is open, but the repository's quality gate fails (exit $2). \
Fix it on the PR's branch, run the gate again until it passes, push to the same branch (never main, \
never force-push), and print the PR URL on its own line. Do not open another PR or start another issue. \
The end of the gate output:
$(tail -n 40 "$1")"
}

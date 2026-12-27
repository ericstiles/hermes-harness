#!/usr/bin/env bash
# lib/classify.sh — sourced library: classify one Hermes run log.
#
#   . "$HARNESS_HOME/lib/classify.sh"
#   hermes_classify <logfile> [exit_code]   -> prints ONE class name
#
# Classes: OK_DONE QUEUE_EMPTY BLOCKED REQUEUED TIMEOUT MODEL_OOM MODEL_API_ERROR SANDBOX_DOWN
#          AUTH_ERROR TOKEN_MISSING BEADS_SYNC_ERROR TURN_LIMIT AGENT_STOPPED AGENT_CRASHED NOTES_LOST WIP_SAVE_FAILED HOST_SLEPT UNKNOWN
# REQUEUED: the issue is blocked by another bead; the agent added the edge, released its claim and
# printed RUN_REQUEUED (bead 35r). With RUN_BLOCKED as well, BLOCKED wins.
# TURN_LIMIT: the session used its whole tool-call budget without a PR or sentinel: Hermes'
# "Reached maximum iterations" banner, or the `STOP_REASON:` line hermes-run copies from
# agent.log (lib/stop_reason.sh) says max_iterations_reached / budget_exhausted / api_calls n/n.
# MODEL_OOM: a MODEL_API_ERROR whose log says "insufficient memory" (the MLX server ran out of memory
# during prefill). A relaunch hits the same wall, so a human frees memory or shrinks the context.
# TOKEN_MISSING is written by hermes-run itself (lib/token_check.sh), before any claim: the sandbox has no
# usable GH_TOKEN. Nothing was claimed or changed.
# NOTES_LOST is never inferred from Hermes output: hermes-run writes RUN_RESULT=NOTES_LOST
# when an OK_DONE run's bead lost its PR link (lib/notes_check.sh), and step 1 reads it back.
# WIP_SAVE_FAILED likewise (lib/wipsave.sh): a stopped run's uncommitted work could not be committed and pushed.
# HOST_SLEPT: hermes-run found the host slept during the run (lib/host_slept.sh) and wrote a `HOST_SLEPT: <N>s` line.
# Patterns are anchored to the formats seen in real logs so agent narration or
# test output (e.g. "assert status == 404", "Request timed out" from the title
# generator) cannot trigger a false match. bash 3.2 compatible; read-only.

_hc_turn_limit() { # <logfile> -> true when the session ran out of its tool-call budget
  local stop n max
  grep -q 'Reached maximum iterations' "$1" && return 0
  stop=$(tr -d '\r' < "$1" | sed -n 's/^STOP_REASON: //p' | tail -n 1)
  case "$stop" in max_iterations_reached*|budget_exhausted*) return 0 ;; esac
  n=$(printf '%s\n' "$stop" | sed -n 's/.*api_calls=\([0-9]*\)\/[0-9]*.*/\1/p')
  max=$(printf '%s\n' "$stop" | sed -n 's/.*api_calls=[0-9]*\/\([0-9]*\).*/\1/p')
  [ -n "$n" ] && [ -n "$max" ] && [ "$max" -gt 0 ] && [ "$n" -ge "$max" ]
}

_hc_tool_calls() { # last "(N user, M tool calls)" -> M, empty if no footer
  sed -n 's/.*([0-9]* user, \([0-9]*\) tool calls).*/\1/p' "$1" | tail -n 1
}

hermes_classify() {
  local f=$1 ec=${2:-} tail30 tail60 tools prev
  [ -r "$f" ] || { echo UNKNOWN; return 0; }

  # 1. An explicit result line written by hermes-run wins.
  prev=$(tr -d '\r' < "$f" | grep -E '^RUN_RESULT=[A-Z_]+$' | tail -n 1 | cut -d= -f2)
  if [ -n "$prev" ]; then echo "$prev"; return 0; fi

  # 2. Time-limit exit status (lib/watchdog.py exits 124, like timeout(1)).
  if [ "$ec" = "124" ]; then echo TIMEOUT; return 0; fi

  # The host slept and Hermes lost its session turn lease (bead 1kn): hermes-run found the pair and wrote this line.
  if tr -d '\r' < "$f" | grep -qE '^HOST_SLEPT: [0-9]+s$'; then echo HOST_SLEPT; return 0; fi

  # Logs are tee'd from a pty: strip CR so whole-line sentinels match.
  tail30=$(tail -n 30 "$f" | tr -d '\r'); tail60=$(tail -n 60 "$f" | tr -d '\r')
  tools=$(_hc_tool_calls "$f")

  if printf '%s\n' "$tail60" | grep -qiE 'Cannot connect to the Docker daemon|Docker daemon not running'; then
    echo SANDBOX_DOWN; return 0
  fi
  # Model/API failure: Hermes' own retry banner, and no real work done.
  if grep -qE 'API call failed \(attempt [0-9]+/[0-9]+\)' "$f" && { [ -z "$tools" ] || [ "$tools" = "0" ]; }; then
    if grep -qi 'insufficient memory' "$f"; then echo MODEL_OOM; else echo MODEL_API_ERROR; fi
    return 0
  fi
  # Sentinels must be a whole line (the prompt/AGENTS text mentions them inline).
  if printf '%s\n' "$tail30" | grep -qE '^RUN_BLOCKED$'; then echo BLOCKED; return 0; fi
  if printf '%s\n' "$tail30" | grep -qE '^RUN_REQUEUED$'; then echo REQUEUED; return 0; fi
  if printf '%s\n' "$tail30" | grep -qE '^NO_READY_WORK$'; then echo QUEUE_EMPTY; return 0; fi
  # Hermes itself died on an exception: its traceback, no session footer, and an exit that is
  # neither the timeout kill (124, caught above) nor Ctrl-C (130). Before AGENT_CRASHED existed
  # this fell through to TIMEOUT below.
  if [ -n "$ec" ] && [ "$ec" != 0 ] && [ "$ec" != 130 ] && ! grep -q '^Resume this session with:' "$f" \
     && printf '%s\n' "$tail60" | grep -qE '^Traceback \(most recent call last\):$'; then
    echo AGENT_CRASHED; return 0
  fi
  # A killed run never prints Hermes' session footer.
  if ! grep -q '^Resume this session with:' "$f"; then echo TIMEOUT; return 0; fi
  # Sync failure = git/dolt's own rejection line, not agent prose that merely
  # mentions it (a real run recovered from one and still opened its PR).
  if printf '%s\n' "$tail60" | grep -qE '^ *! \[rejected\].*non-fast-forward|^error: failed to push some refs|^hint: Updates were rejected'; then
    echo BEADS_SYNC_ERROR; return 0
  fi
  # A PR URL in a clean run means push/auth worked: success wins over any
  # earlier narrated error text.
  if grep -qE 'https://github\.com/[^ ]+/pull/[0-9]+' "$f" && [ "${ec:-0}" = "0" ]; then
    echo OK_DONE; return 0
  fi
  if printf '%s\n' "$tail60" | grep -qE 'Bad credentials|could not read Username|[Aa]uthentication failed|HTTP 40[13]\b|\((401|403)\)'; then
    echo AUTH_ERROR; return 0
  fi
  # It used its whole tool-call budget: more time or a "continue" will not help.
  if _hc_turn_limit "$f"; then echo TURN_LIMIT; return 0; fi
  # The session ended cleanly (footer, exit 0) yet produced no PR, no sentinel and
  # no known error: the agent ended its turn mid-issue, e.g. by asking a question
  # nobody will answer (2026-11-19 incident). hermes-run resumes such a session once.
  if [ "${ec:-0}" = "0" ]; then echo AGENT_STOPPED; return 0; fi
  echo UNKNOWN
}

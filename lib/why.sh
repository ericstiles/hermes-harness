#!/usr/bin/env bash
# hh_why_line <log> <session id> [timed log]: one plain line for a run the watchdog stopped (bead r8d): the watchdog's own
# cause (NO_PROGRESS since <time> / TIME_LIMIT (<elapsed>) / CAP_REACHED (<cap>) ...) and what was lost.
# For NO_PROGRESS it adds the last line Hermes printed and its time (from the timed log). Prints nothing when the
# log has no watchdog stop. bash 3.2 compatible.
hh_why_last_output() { # <timed log> -> "[HH:MM:SS] <text>" of the last Hermes line before the watchdog stop, or empty
  [ -r "${1:-}" ] || return 0
  tr -d '\r' < "$1" | awk '
    index($0, "WATCHDOG: ") { exit }
    !match($0, /^\[[0-9:]+(,[^]]*)?\] /) { next }
    { t = substr($0, 2, 8); body = substr($0, RLENGTH + 1) }
    body ~ /^ *$/ || body ~ /^\(\+/ || body ~ /^(RUN_PROVIDER|RUN_MODEL|BASELINE|CONTEXT|BEADS|PICK|OPENING|REQUEUE CHAIN)/ { next }
    { last = t ": " body }
    END { if (last != "") print substr(last, 1, 110) }'
}
hh_why_line() {
  local cause lost last
  cause=$(tr -d '\r' < "$1" | grep -E '^WATCHDOG: (NO_PROGRESS|TIME_LIMIT|CAP_REACHED)' | tail -n 1)
  [ -n "$cause" ] || return 0
  cause=${cause#WATCHDOG: }; cause=${cause%; stopping}
  if [ -z "${2:-}" ]; then lost="no session found, so no wrap-up ran and no progress was saved by the model"
  else lost="session $2 can be resumed"; fi
  last=$(hh_why_last_output "${3:-}")
  printf 'WHY: %s%s; %s\n' "$cause" "${last:+ (last output $last)}" "$lost"
}

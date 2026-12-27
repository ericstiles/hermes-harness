#!/usr/bin/env bash
# hh_why_line <log> <session id>: one plain line for a run the watchdog stopped (bead r8d): the watchdog's own
# cause (NO_PROGRESS since <time> / TIME_LIMIT (<elapsed>) / CAP_REACHED (<cap>) ...) and what was lost.
# Prints nothing when the log has no watchdog stop. bash 3.2 compatible.
hh_why_line() {
  local cause lost
  cause=$(tr -d '\r' < "$1" | grep -E '^WATCHDOG: (NO_PROGRESS|TIME_LIMIT|CAP_REACHED)' | tail -n 1)
  [ -n "$cause" ] || return 0
  cause=${cause#WATCHDOG: }; cause=${cause%; stopping}
  if [ -z "${2:-}" ]; then lost="no session found, so no wrap-up ran and no progress was saved by the model"
  else lost="session $2 can be resumed"; fi
  printf 'WHY: %s; %s\n' "$cause" "$lost"
}

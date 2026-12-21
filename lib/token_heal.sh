#!/usr/bin/env bash
# lib/token_heal.sh — sourced by bin/hermes-supervise (bead hermes-harness-bau): heal a TOKEN_MISSING run.
# The known cause is a stale gateway: it loads the profile's 1Password secrets once and never retries a failed
# load, so one that started while the network was down keeps running sandbox commands with no GH_TOKEN until
# it restarts. `hermes gateway restart` clears that. Needs lib/token_check.sh and WATCHDOG. bash 3.2 compatible.
#
# `hermes gateway restart` runs WITHOUT --yes on purpose: it refuses while other live sessions (other profiles
# and projects share the gateway) would be interrupted, so this retries once an INTERVAL until it is accepted,
# at most ATTEMPTS times (default 60 s x 30 = 30 minutes). The gateway's /reload verb would re-pull one profile's
# secrets without a restart, but only an interactive TUI session can send it, so restart is the scriptable way.

# hh_token_heal <interval seconds> <attempts> <limit for the check chat> -> one line:
#   healed          the gateway restarted and the sandbox token now works
#   busy            no restart was accepted in <attempts> tries (a busy shared gateway)
#   still-missing   it restarted, but the token check still fails or gave no answer (a real credential problem)
hh_token_heal() {
  local interval=$1 attempts=$2 limit=$3 n=0 restarted=0 out res
  while [ "$n" -lt "$attempts" ]; do
    n=$((n + 1))
    if hermes gateway restart >/dev/null 2>&1; then restarted=1; break; fi
    [ "$n" -ge "$attempts" ] || sleep "$interval"
  done
  [ "$restarted" = 1 ] || { echo busy; return 0; }
  out=$(mktemp "${TMPDIR:-/tmp}/hermes-token-heal.XXXXXX") || { echo still-missing; return 0; }
  hh_token_check_run "$out" "$limit"
  res=$(hh_token_check_result "$out"); rm -f "$out"
  if [ "${res%%$'\n'*}" = ok ]; then echo healed; else echo still-missing; fi
}

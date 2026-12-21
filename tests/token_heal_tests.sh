#!/usr/bin/env bash
# Bead hermes-harness-bau: hermes-supervise heals a TOKEN_MISSING run by restarting the gateway (never with
# --yes) and re-running the token check. No network: hermes is a stub, the retry interval is 0.
# Self-contained: `bash tests/token_heal_tests.sh`; tests/run_tests.sh runs it as a child.
set -uo pipefail
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd); ROOT=$(cd "$HERE/.." && pwd)
# shellcheck source=loop_fixture.sh
. "$HERE/loop_fixture.sh"
export HERMES_HEAL_INTERVAL=0 HERMES_HEAL_ATTEMPTS=3
# stub hermes: `gateway restart` is refused for the first $STUB_REFUSALS calls (rc 1), then accepted;
# `chat` (the token check) prints $STUB_CHECK, a different line after a restart when $STUB_CHECK_AFTER is set
cat > "$tmp/bin/hermes" <<'S'
#!/bin/sh
echo "hermes $*" >> "$STUB_LOG"
case "$1 $2" in
  "gateway restart")
    n=$(cat "$STUB_COUNT.r" 2>/dev/null || echo 0); n=$((n + 1)); echo "$n" > "$STUB_COUNT.r"
    [ "$n" -gt "${STUB_REFUSALS:-0}" ] && touch "$STUB_COUNT.restarted" && exit 0
    echo "refused: other sessions are live" >&2; exit 1 ;;
esac
[ "$1" = chat ] || exit 0
if [ -f "$STUB_COUNT.restarted" ] && [ -n "${STUB_CHECK_AFTER:-}" ]; then echo "$STUB_CHECK_AFTER"; else echo "${STUB_CHECK:-}"; fi
exit 0
S
chmod +x "$tmp/bin/hermes"
missing_log() { # a run log that ended TOKEN_MISSING, so hermes-supervise heals
  rm -rf "$W/logs" "$STUB_COUNT".r "$STUB_COUNT.restarted"; mkdir -p "$W/logs"; : > "$STUB_LOG"
  printf 'TOKEN_CHECK=missing (GH_TOKEN is empty in the sandbox (len=0))\nRUN_RESULT=TOKEN_MISSING\n' > "$W/logs/run-1.log"
}
restarts() { grep -c '^hermes gateway restart' "$STUB_LOG"; }

# --- restart accepted, check passes: AUTO_RELAUNCH, restart without --yes ---
missing_log; out=$(export STUB_CHECK_AFTER="TOKEN_CHECK len=40 auth=ok" STUB_CHECK="TOKEN_CHECK len=0 auth=fail"; sup 2>&1)
case $out in *CLASS=TOKEN_MISSING*ACTION=AUTO_RELAUNCH*NEXT=hermes-launch\ --reason\ TOKEN_MISSING*) ok "healed: CLASS=TOKEN_MISSING, AUTO_RELAUNCH with the launch command" ;; *) bad "healed: output" "$out" ;; esac
eq "healed: one restart" "$(restarts)" 1
grep -q -e '--yes' "$STUB_LOG" && bad "never --yes" "$(grep yes "$STUB_LOG")" || ok "healed: --yes is never passed to hermes gateway restart"

# --- refused twice (other sessions live), then accepted: retried, then healed ---
missing_log; out=$(export STUB_REFUSALS=2 STUB_CHECK_AFTER="TOKEN_CHECK len=40 auth=ok"; sup 2>&1)
eq "retry: three restart tries" "$(restarts)" 3
case $out in *ACTION=AUTO_RELAUNCH*) ok "retry: accepted on the third try, then AUTO_RELAUNCH" ;; *) bad "retry: output" "$out" ;; esac

# --- never accepted within the cap: ASK_HUMAN, no check, no relaunch ---
missing_log; out=$(export STUB_REFUSALS=99; sup 2>&1)
eq "busy: stops at the attempt cap" "$(restarts)" 3
case $out in *ACTION=ASK_HUMAN*refused*) ok "busy: ASK_HUMAN says the restart was refused" ;; *) bad "busy: output" "$out" ;; esac
grep -q '^hermes chat' "$STUB_LOG" && bad "busy: the check ran without a restart" || ok "busy: no check without a restart"

# --- restarted but the check still fails: ASK_HUMAN ---
missing_log; out=$(export STUB_CHECK_AFTER="TOKEN_CHECK len=0 auth=fail"; sup 2>&1)
case $out in *ACTION=ASK_HUMAN*credential\ problem*) ok "still failing: ASK_HUMAN names a real credential problem" ;; *) bad "still: output" "$out" ;; esac
case $out in *NEXT=*) bad "still failing: a NEXT command was given" ;; *) ok "still failing: no NEXT command" ;; esac

# --- restart then no answer from the check: also ASK_HUMAN ---
missing_log; out=$(export STUB_CHECK_AFTER="nothing useful"; sup 2>&1)
case $out in *ACTION=ASK_HUMAN*) ok "no answer: ASK_HUMAN" ;; *) bad "no answer: output" "$out" ;; esac

# --- the daily limit counts TOKEN_MISSING relaunches and stops the restarts ---
missing_log; d=$(date +%Y%m%d)
printf '%s TOKEN_MISSING unknown\n%s TOKEN_MISSING unknown\n%s TOKEN_MISSING unknown\n' "$d" "$d" "$d" > "$W/logs/.relaunches"
out=$(sup 2>&1)
case $out in *ACTION=ASK_HUMAN*limit*) ok "limit: three TOKEN_MISSING relaunches today stop the healing" ;; *) bad "limit: output" "$out" ;; esac
eq "limit: no restart past the limit" "$(restarts)" 0

echo "passed=$pass failed=$fail"; [ "$fail" -eq 0 ]

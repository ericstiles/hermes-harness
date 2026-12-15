#!/usr/bin/env bash
# hermes-status --pull / HERMES_STATUS_PULL=1: pull beads before the beads section, so the
# snapshot is not a stale local copy. Off by default: plain hermes-status still never pulls.
# Self-contained: `bash tests/status_pull_tests.sh`; tests/run_tests.sh runs it as a child.
set -uo pipefail
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd); ROOT=$(cd "$HERE/.." && pwd)
# shellcheck source=loop_fixture.sh
. "$HERE/loop_fixture.sh"
unset HERMES_STATUS_PULL

status() { : > "$STUB_LOG"; (cd "$W" && GIT_SSH_COMMAND=false "$BIN/hermes-status" "$@" 2>&1); }
pulls() { grep -c '^bd dolt pull' "$STUB_LOG"; }
reset_db; bead om-a 1 open

# --- default: read-only, no pull ---
s=$(status)
[ "$(pulls)" = 0 ] && say "$s" | grep -qx '== beads (local copy; not synced by this script) ==' \
  && ok "status pull: off by default, the header says the copy is local" || bad "status pull: default" "pulls=$(pulls)"

# --- --pull: pulls once, before bd ready, and says so ---
s=$(status --pull)
[ "$(pulls)" = 1 ] && say "$s" | grep -qx '== beads (pulled from the Dolt remote just now) ==' \
  && [ "$(grep -n '^bd ' "$STUB_LOG" | grep -m1 -n 'dolt pull' | cut -d: -f1)" = 1 ] \
  && ok "status pull: --pull pulls before reading beads" || bad "status pull: --pull" "pulls=$(pulls) $(head -3 "$STUB_LOG")"

# --- the env setting does the same, and --tests may come first ---
s=$(HERMES_STATUS_PULL=1 status)
[ "$(pulls)" = 1 ] && ok "status pull: HERMES_STATUS_PULL=1 pulls" || bad "status pull: env" "pulls=$(pulls)"
s=$(HERMES_TEST_CMD=true status --tests --pull)
[ "$(pulls)" = 1 ] && say "$s" | grep -q '^== tests on origin/main' \
  && ok "status pull: --tests --pull does both" || bad "status pull: both flags" "pulls=$(pulls)"

# --- a failed pull is reported and the local copy is still shown ---
s=$(STUB_PULL_FAIL=1 status --pull)
say "$s" | grep -qx 'warning: bd dolt pull failed; showing the local copy' && say "$s" | grep -q '^-- ready' \
  && say "$s" | grep -qx '== beads (local copy; not synced by this script) ==' \
  && ok "status pull: a failed pull warns and falls back to the local copy" || bad "status pull: failure" "$(say "$s" | sed -n '/beads/,/ready/p')"

echo "passed=$pass failed=$fail"; [ "$fail" -eq 0 ]

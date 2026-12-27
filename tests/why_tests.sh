#!/usr/bin/env bash
# Bead hermes-harness-r8d: when a run is stopped, hermes-run prints one WHY line (the watchdog's cause, and
# what the harness could not save) and shows bd's own error when `bd unclaim` fails. Stubbed hermes/bd/docker.
# Self-contained: `bash tests/why_tests.sh`; tests/run_tests.sh runs it as a child.
set -uo pipefail
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd); ROOT=$(cd "$HERE/.." && pwd)
# shellcheck source=loop_fixture.sh
. "$HERE/loop_fixture.sh"
unset HERMES_EXCLUDE_LABELS HERMES_OPENING HERMES_WIP_SAVE
export HERMES_GATE=0 HERMES_OPENING=0 HERMES_WIP_SAVE=0
db() { reset_db; bead om-a 1 open; agent_run 1 om-a "Working on it"; echo 'bd update om-a --claim' > "$STUB_PLAN/1.sh"; }
tohung() { STUB_HANG_FIRST=1 STUB_SESSIONS=0 RUN_TIMEOUT=1s hrun 1; }

db; tohung
echo "$out" | grep -q '^WHY: NO_PROGRESS since [0-9:]*' && echo "$out" | grep -q '^WHY: .*no session found, so no wrap-up ran and no progress was saved' \
  && ok "WHY: a NO_PROGRESS stop names the cause and the since-time, and says nothing was saved (no session)" || bad "WHY: no progress" "$(echo "$out" | tail -9)"
grep -q '^WHY: NO_PROGRESS' "$(first_log)" && ok "WHY: the line is in the run log too" || bad "WHY: not in the log" "$(tail -5 "$(first_log)")"
[ "$(sed -n 's/^RUN_RESULT=//p' "$(first_log)" | tail -n 1)" = TIMEOUT ] && echo "$out" | grep -q '^FINAL_RESULT=TIMEOUT$' \
  && ok "WHY: RUN_RESULT=TIMEOUT and FINAL_RESULT=TIMEOUT are unchanged" || bad "WHY: result changed" "$(echo "$out" | tail -4)"

db; hrun 1
echo "$out" | grep -q '^WHY:' && bad "WHY: printed for a run that was not stopped" "$(echo "$out" | grep WHY)" || ok "WHY: a run that ends normally prints none"

db; STUB_UNCLAIM_FAIL=1 tohung
echo "$out" | grep -q '^warning: bd unclaim om-a failed: Error: claim is held by another lease' \
  && ok "unclaim: the warning carries bd's own error text" || bad "unclaim: error text" "$(echo "$out" | grep -i unclaim)"

echo "passed=$pass failed=$fail"; [ "$fail" -eq 0 ]

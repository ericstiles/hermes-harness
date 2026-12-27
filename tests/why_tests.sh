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

db; STUB_UNCLAIM_FAIL=1 tohung
echo "$out" | grep -q '^WHY: the claim on om-a was not released (bd unclaim failed: Error: claim is held by another lease)' \
  && ok "unclaim: a WHY line says the claim was not released, with bd's error" || bad "unclaim: WHY line" "$(echo "$out" | grep -i 'unclaim\|WHY')"

# --- NO_PROGRESS: the last thing Hermes printed, and when ---
db; tohung
echo "$out" | grep -q '^WHY: NO_PROGRESS since [0-9:]* (last output [0-9:]*: .' \
  && ok "WHY: a NO_PROGRESS stop shows the last Hermes line and its time" || bad "WHY: last output" "$(echo "$out" | grep WHY)"

# --- the other watchdog causes, from fixture logs (hermes-run's own stub cannot make the watchdog extend) ---
. "$ROOT/lib/why.sh"
printf 'x\nWATCHDOG: TIME_LIMIT (1h30m); stopping\n' > "$tmp/w1.log"
printf 'x\nWATCHDOG: EXTENDED +15m: 3 progress lines since 10:00:00; new limit 10:30:00\nWATCHDOG: CAP_REACHED (2h) with 3 progress lines since 10:00:00; stopping\n' > "$tmp/w2.log"
eq "WHY: TIME_LIMIT names the elapsed time" "$(hh_why_line "$tmp/w1.log" "")" "WHY: TIME_LIMIT (1h30m); no session found, so no wrap-up ran and no progress was saved by the model"
eq "WHY: CAP_REACHED names the cap and the progress seen" "$(hh_why_line "$tmp/w2.log" sid1)" "WHY: CAP_REACHED (2h) with 3 progress lines since 10:00:00; session sid1 can be resumed"
eq "WHY: an EXTENDED line alone is not a stop" "$(printf 'WATCHDOG: EXTENDED +15m: 3 progress lines since 1:00; new limit 2:00\n' > "$tmp/w3.log"; hh_why_line "$tmp/w3.log" "")" ""

# --- the KeyboardInterrupt traceback after a stop is one line on the terminal; the raw log keeps it ---
db; agent_run 1 om-a "$(printf 'Interrupted during API call.\nTraceback (most recent call last):\n  File "/x/y.py", line 9, in get\n    q.get()\nKeyboardInterrupt\nRUN_DONE')"; hrun 1
echo "$out" | grep -q 'KeyboardInterrupt traceback folded (4 lines)' && ! echo "$out" | grep -q 'File "/x/y.py"' && grep -q 'File "/x/y.py"' "$(first_log)" \
  && ok "traceback: folded to one line on the terminal, whole in the raw log" || bad "traceback: fold" "$(echo "$out" | head -12)"

echo "passed=$pass failed=$fail"; [ "$fail" -eq 0 ]

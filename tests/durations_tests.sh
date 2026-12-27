#!/usr/bin/env bash
# Bead hermes-harness-d5u: after each run hermes-run appends one JSON line to <log dir>/bead-durations.jsonl
# (dated ISO times, result, PR, model), and hermes-durations sums the lines per bead. Stubbed hermes/bd/docker.
# Self-contained: `bash tests/durations_tests.sh`; tests/run_tests.sh runs it as a child.
set -uo pipefail
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd); ROOT=$(cd "$HERE/.." && pwd)
# shellcheck source=loop_fixture.sh
. "$HERE/loop_fixture.sh"
unset HERMES_EXCLUDE_LABELS HERMES_OPENING HERMES_WIP_SAVE
export HERMES_GATE=0 HERMES_OPENING=0 HERMES_WIP_SAVE=0
F() { echo "$W/logs/bead-durations.jsonl"; }
jget() { python3 -c 'import json,sys; print(json.loads(sys.stdin.readline()).get(sys.argv[1]))' "$1"; } # field of line 1
ISO='^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}[+-][0-9]{2}:[0-9]{2}$'

# --- a finished bead: exactly one valid line, dated ISO times with a zone, result and PR ---
reset_db; bead om-a 1 open; agent_run 1 om-a "$(printf 'PR: https://github.com/o/r/pull/7\nRUN_DONE')"; hrun 1
n=$(wc -l < "$(F)" 2>/dev/null | tr -d ' ')
l=$(head -n 1 "$(F)" 2>/dev/null)
[ "$n" = 1 ] && [ "$(echo "$l" | jget issue)" = om-a ] && [ "$(echo "$l" | jget result)" = OK_DONE ] && [ "$(echo "$l" | jget pr)" = 7 ] \
  && ok "record: one line per run with issue, result OK_DONE and pr 7" || bad "record: fields" "n=$n $l"
echo "$l" | jget start | grep -Eq "$ISO" && echo "$l" | jget end | grep -Eq "$ISO" \
  && ok "record: start and end are ISO-8601 with the date and a zone" || bad "record: times" "$l"
case $(echo "$l" | jget run_log) in logs/run-*.log) ok "record: run_log is the run's log path" ;; *) bad "record: run_log" "$l" ;; esac
echo "$out" | grep -q '^RUN_TIME start=[0-9:]* end=[0-9:]* elapsed=[^ ]* issue=om-a$' \
  && ok "record: the RUN_TIME line keeps its old form" || bad "record: RUN_TIME changed" "$(echo "$out" | grep RUN_TIME)"

# --- a TIMEOUT run: result TIMEOUT, pr null ---
reset_db; bead om-a 1 open; agent_run 1 om-a "Working on it"; echo 'bd update om-a --claim' > "$STUB_PLAN/1.sh"
STUB_HANG_FIRST=1 STUB_SESSIONS=0 RUN_TIMEOUT=1s hrun 1
l=$(head -n 1 "$(F)" 2>/dev/null)
[ "$(echo "$l" | jget result)" = TIMEOUT ] && [ "$(echo "$l" | jget pr)" = None ] \
  && ok "record: a timed-out run says TIMEOUT and pr null" || bad "record: timeout" "$l"

# --- the agent never names an issue, but hermes-run told it which one: that issue, not unknown ---
reset_db; bead om-a 1 open; agent_run 1 om-a x; printf 'nothing claimed\nResume this session with:\n' > "$STUB_PLAN/1"; hrun 1
l=$(head -n 1 "$(F)" 2>/dev/null)
[ "$(echo "$l" | jget issue)" = om-a ] && ok "record: the forced issue is recorded when the agent claims nothing" || bad "record: forced issue" "$l | $(echo "$out" | grep RUN_TIME)"

# --- a run that crosses midnight: dates come from the epoch, not the clock time ---
. "$ROOT/lib/runtime.sh"; . "$ROOT/lib/durations.sh"
a=$(TZ=UTC hh_iso 1735689599); b=$(TZ=UTC hh_iso 1735689602)
[ "$a" = 2024-12-31T23:59:59+00:00 ] && [ "$b" = 2025-01-01T00:00:02+00:00 ] \
  && ok "iso: a run over midnight gets two different dates" || bad "iso: midnight" "$a $b"

# --- hermes-durations: two records of one bead are one row, summed ---
d="$tmp/dur.jsonl"
printf '%s\n' \
  '{"issue":"om-a","start":"2026-12-27T10:00:00+00:00","end":"2026-12-27T10:10:00+00:00","elapsed_s":600,"result":"TIMEOUT","pr":null}' \
  '{"issue":"om-b","start":"2026-12-27T11:00:00+00:00","end":"2026-12-27T11:01:00+00:00","elapsed_s":60,"result":"OK_DONE","pr":3}' \
  '{"issue":"om-a","start":"2026-12-27T12:00:00+00:00","end":"2026-12-27T12:05:00+00:00","elapsed_s":300,"result":"OK_DONE","pr":4}' > "$d"
s=$("$BIN/hermes-durations" "$d" 2>&1)
echo "$s" | grep -E '^om-a ' | grep -q ' 2 .*OK_DONE' && echo "$s" | grep -E '^om-a ' | grep -q '15m00s' && [ "$(echo "$s" | grep -c '^om-')" = 2 ] \
  && ok "durations: om-a is one row (2 runs, 15m00s, last result OK_DONE); sorted by total" || bad "durations: rows" "$s"
[ "$(echo "$s" | grep '^om-' | head -n 1 | cut -d' ' -f1)" = om-a ] && ok "durations: the biggest total comes first" || bad "durations: order" "$s"
s=$("$BIN/hermes-durations" --since 2026-12-27T11:30 "$d" 2>&1)
echo "$s" | grep -q '^om-a ' && ! echo "$s" | grep -q '^om-b ' && echo "$s" | grep -E '^om-a ' | grep -q ' 1 ' \
  && ok "durations: --since keeps only later records" || bad "durations: since" "$s"

echo "passed=$pass failed=$fail"; [ "$fail" -eq 0 ]

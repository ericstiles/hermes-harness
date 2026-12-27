#!/usr/bin/env bash
# Bead hermes-harness-1kn: a run lost to host sleep ("Computer slept for <N>s", then the session turn lease could
# not be refreshed) is HOST_SLEPT and is relaunched, not UNKNOWN / ASK_HUMAN. Fixture logs only: the wording of the
# two Hermes lines comes from the owner's report (agent_feedback/BEADS_2026-12-21_070554.md), not from a live run.
# Self-contained: `bash tests/host_slept_tests.sh`; tests/run_tests.sh runs it as a child.
set -uo pipefail
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd); ROOT=$(cd "$HERE/.." && pwd)
# shellcheck source=loop_fixture.sh
. "$HERE/loop_fixture.sh"
. "$ROOT/lib/classify.sh"; . "$ROOT/lib/stop_reason.sh"; . "$ROOT/lib/host_slept.sh"
unset HERMES_EXCLUDE_LABELS HERMES_OPENING HERMES_WIP_SAVE
mkdir -p "$W/logs"
LEASE='Session turn lease could not be refreshed; stopping to protect the transcript.'
agent_log() { # <with sleep: 1|0> -> an agent.log fixture in $tmp/agent.log
  { echo "2026-12-21 06:50:00,100 INFO run_agent: Turn started session=abc"
    [ "$1" != 1 ] || echo "2026-12-21 06:55:12,345 WARNING run_agent: Computer slept for 300s during a model request"
    echo "2026-12-21 06:55:14,001 ERROR run_agent: Session turn lease refresh stayed locked through its lifetime"; } > "$tmp/agent.log"
  export HERMES_AGENT_LOG="$tmp/agent.log"
}
mklog() { # <name> <extra lines...> -> a run log for om-a, path in $LOGF
  LOGF="$W/logs/run-$1.log"; shift
  { printf '  ┊ 💻 $ bd update om-a --claim --json\n'; printf '%s\n' "$@"; printf '\nResume this session with:\n  hermes --resume x\n'; } > "$LOGF"
}

# --- finding the sleep: the lease loss in the run log, the sleep line just before it in agent.log ---
agent_log 1; mklog a "$LEASE"
eq "slept: the run log's lease loss plus a sleep line before it in agent.log" "$(hh_host_slept "$LOGF")" 300
agent_log 0
eq "slept: a lease loss with no sleep line in agent.log is not a sleep" "$(hh_host_slept "$LOGF")" ""
agent_log 1; mklog b "just a normal run"
eq "slept: a sleep line but no lease loss in the run log is not a lost run" "$(hh_host_slept "$LOGF")" ""
agent_log 0; mklog c "Computer slept for 120s during a model request" "$LEASE"
eq "slept: both lines in the run log itself work without agent.log" "$(hh_host_slept "$LOGF")" 120

# an older sleep+lease pair in agent.log must not be blamed for a later, bare lease loss (review of PR #93)
{ echo "2026-12-20 01:00:00,100 WARNING run_agent: Computer slept for 300s during a model request"
  echo "2026-12-20 01:00:02,001 ERROR run_agent: Session turn lease refresh stayed locked through its lifetime"
  echo "2026-12-21 06:50:00,100 INFO run_agent: Turn started session=abc"
  echo "2026-12-21 06:55:14,001 ERROR run_agent: Session turn lease refresh stayed locked through its lifetime"; } > "$tmp/agent.log"
export HERMES_AGENT_LOG="$tmp/agent.log"; mklog s1 "$LEASE"
eq "slept: an old sleep+lease pair does not explain a later lease loss with no sleep of its own" "$(hh_host_slept "$LOGF")" ""
# the sleep line is too far before the lease line (more than 30 lines): not the same event
{ echo "2026-12-21 06:00:00,100 WARNING run_agent: Computer slept for 300s during a model request"
  for i in $(seq 1 40); do echo "2026-12-21 06:10:$i INFO run_agent: busy"; done
  echo "2026-12-21 06:55:14,001 ERROR run_agent: Session turn lease refresh stayed locked through its lifetime"; } > "$tmp/agent.log"
eq "slept: a sleep line more than 30 lines before the lease line is not paired with it" "$(hh_host_slept "$LOGF")" ""

# --- the class: only the marker hermes-run writes makes it HOST_SLEPT ---
mklog d "$LEASE" "HOST_SLEPT: 300s"
eq "classify: the HOST_SLEPT marker line gives HOST_SLEPT" "$(hermes_classify "$LOGF" 1)" HOST_SLEPT
mklog e "$LEASE"
[ "$(hermes_classify "$LOGF" 1)" != HOST_SLEPT ] && ok "classify: a lease message without the marker keeps today's class ($(hermes_classify "$LOGF" 1))" || bad "classify: no marker"

# --- hermes-run writes the marker and the result ---
agent_log 1; reset_db; bead om-a 1 open; agent_run 1 om-a "$LEASE"; hrun 1
grep -q '^HOST_SLEPT: 300s$' "$(first_log)" && [ "$(sed -n 's/^RUN_RESULT=//p' "$(first_log)" | tail -n 1)" = HOST_SLEPT ] \
  && ok "run: hermes-run logs 'HOST_SLEPT: 300s' and ends RUN_RESULT=HOST_SLEPT" || bad "run: marker" "$(tail -6 "$(first_log)")"

# --- the supervisor ---
STATE="$W/logs/.relaunches"; today=$(date +%Y%m%d)
mklog f "$LEASE" "HOST_SLEPT: 300s" "KEEP_AWAKE=caffeinate -i pid=1"; : > "$STATE"
o=$(sup "$LOGF")
echo "$o" | grep -q '^CLASS=HOST_SLEPT$' && echo "$o" | grep -q '^ACTION=AUTO_RELAUNCH$' && echo "$o" | grep -q '^NEXT=hermes-launch --reason HOST_SLEPT --issue om-a' \
  && echo "$o" | grep -q 'slept 300s' && ok "supervise: HOST_SLEPT is relaunched, and WHY names the sleep" || bad "supervise: first" "$o"
echo "$today HOST_SLEPT om-a" > "$STATE"
o=$(sup "$LOGF")
echo "$o" | grep -q '^ACTION=ASK_HUMAN$' && echo "$o" | grep -q 'inhibitor' \
  && ok "supervise: a second HOST_SLEPT on the bead with the inhibitor active asks a human" || bad "supervise: second, inhibitor on" "$o"
mklog g "$LEASE" "HOST_SLEPT: 300s" "KEEP_AWAKE=off (HERMES_KEEP_AWAKE=0)"
o=$(sup "$LOGF")
echo "$o" | grep -q '^ACTION=AUTO_RELAUNCH$' \
  && ok "supervise: a second HOST_SLEPT with the inhibitor off is relaunched (idle sleep was not prevented)" || bad "supervise: second, inhibitor off" "$o"
printf '%s HOST_SLEPT om-a\n%s HOST_SLEPT om-a\n%s HOST_SLEPT om-a\n' "$today" "$today" "$today" > "$STATE"
o=$(sup "$LOGF")
echo "$o" | grep -q '^ACTION=ASK_HUMAN$' && echo "$o" | grep -q 'relaunch limit' \
  && ok "supervise: three relaunches today: the limit applies" || bad "supervise: limit" "$o"

echo "passed=$pass failed=$fail"; [ "$fail" -eq 0 ]

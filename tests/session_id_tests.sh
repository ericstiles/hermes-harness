#!/usr/bin/env bash
# Bead hermes-harness-ouj: STOP_REASON and CONTEXT were "unknown" on runs that finished fine. Newer Hermes session
# ids look like local-<hash> (a "-"), and a profiled run logs its "Turn ended" line in the profile's agent.log.
# Self-contained: `bash tests/session_id_tests.sh`; tests/run_tests.sh runs it as a child.
set -uo pipefail
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd); ROOT=$(cd "$HERE/.." && pwd)
pass=0; fail=0
ok()  { pass=$((pass+1)); echo "ok   - $1"; }
bad() { fail=$((fail+1)); echo "FAIL - $1 (got: ${2:-})"; }
eq()  { [ "$2" = "$3" ] && ok "$1" || bad "$1" "$2 != $3"; }
tmp=$(mktemp -d "${TMPDIR:-/tmp}/hermes-harness-test.XXXXXX"); trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin"; export PATH="$tmp/bin:$PATH"
# shellcheck source=../lib/wrapup.sh
. "$ROOT/lib/wrapup.sh"
# shellcheck source=../lib/stop_reason.sh
. "$ROOT/lib/stop_reason.sh"
unset HERMES_AGENT_LOG HERMES_ARGS

# --- the footer id, both shapes ---
printf 'work\n\nResume this session with:\nSession:  local-3f9a1c7e\n' > "$tmp/new.log"
printf 'work\nSession:  20261220_101500_ab12cd\n' > "$tmp/old.log"
printf 'work, no footer\n' > "$tmp/none.log"
eq "footer: an id with '-' (local-<hash>)" "$(hh_footer_session_id "$tmp/new.log")" local-3f9a1c7e
eq "footer: the old id shape still works" "$(hh_footer_session_id "$tmp/old.log")" 20261220_101500_ab12cd
eq "footer: no footer gives an empty id" "$(hh_footer_session_id "$tmp/none.log")" ""

# --- the fallback through `hermes sessions list` ---
cat > "$tmp/bin/hermes" <<'S'
#!/bin/sh
[ "$1 $2" = "sessions list" ] && cat "$STUB_SESSIONS_FILE"
exit 0
S
chmod +x "$tmp/bin/hermes"; export STUB_SESSIONS_FILE="$tmp/sessions.txt"
printf 'Follow AGENTS.md "Autonomous Beads workflow" for the repo   local-newest1\nFollow AGENTS.md "Autonomous Beads workflow" for the repo   local-older22\nsomething else   local-other33\n' > "$tmp/sessions.txt"
eq "find: a local-<hash> session is found (the newest listed harness one)" "$(hh_find_session 20261220_101500)" local-newest1
eq "find: the previous run's session is not handed back" "$(hh_find_session 20261220_101500 local-newest1)" local-older22
printf 'Follow AGENTS.md "Autonomous Beads workflow" x   20261220_101700_aa11bb\nFollow AGENTS.md "Autonomous Beads workflow" x   20261220_090000_cc22dd\nFollow AGENTS.md "Autonomous Beads workflow" x   local-zz\n' > "$tmp/sessions.txt"
eq "find: an old-shape id at or after the start still wins, by its timestamp" "$(hh_find_session 20261220_101500)" 20261220_101700_aa11bb
printf 'Follow AGENTS.md "Autonomous Beads workflow" x   local-prev0001\n' > "$tmp/sessions.txt"
eq "find: only the previous run's session listed -> no id" "$(hh_find_session 20261220_101500 local-prev0001)" ""
printf 'Follow AGENTS.md "Autonomous Beads workflow" x   local-aaa\nFollow AGENTS.md "Autonomous Beads workflow" x   local-bbb\nFollow AGENTS.md "Autonomous Beads workflow" x   local-ccc\n' > "$tmp/sessions.txt"
eq "find: a seen id that is not the newest is skipped too" "$(hh_find_session 20261220_101500 local-bbb)" local-aaa
eq "find: every seen id is skipped, so an older run's session is not returned" "$(hh_find_session 20261220_101500 'local-aaa local-bbb')" local-ccc
eq "find: all listed ids seen -> no id" "$(hh_find_session 20261220_101500 'local-aaa local-bbb local-ccc')" ""
printf 'Follow AGENTS.md "Autonomous Beads workflow" x   local-prev0001\n' > "$tmp/sessions.txt"
eq "find: an empty previous id excludes nothing" "$(hh_find_session 20261220_101500 '')" local-prev0001

# --- the agent log of a profiled run ---
H="$tmp/home"; mkdir -p "$H/logs" "$H/profiles/proj/logs"
echo "x Turn ended: reason=text_response(finish_reason=stop) model=m api_calls=12/150 session=local-3f9a1c7e" > "$H/profiles/proj/logs/agent.log"
echo "unrelated line" > "$H/logs/agent.log"
eq "agent log: no profile -> the default log" "$(HERMES_HOME=$H hh_agent_log)" "$H/logs/agent.log"
eq "agent log: -p <profile> in HERMES_ARGS -> the profile's log" "$(HERMES_HOME=$H HERMES_ARGS='-m x -p proj' hh_agent_log)" "$H/profiles/proj/logs/agent.log"
eq "agent log: --profile=<profile> too" "$(HERMES_HOME=$H HERMES_ARGS='--profile=proj' hh_agent_log)" "$H/profiles/proj/logs/agent.log"
eq "agent log: a profile with no log falls back to the default" "$(HERMES_HOME=$H HERMES_ARGS='-p nope' hh_agent_log)" "$H/logs/agent.log"
eq "agent log: HERMES_AGENT_LOG still overrides" "$(HERMES_AGENT_LOG=/x/y HERMES_HOME=$H HERMES_ARGS='-p proj' hh_agent_log)" /x/y
eq "stop reason: the real reason and api_calls from the profile log, not unknown" \
  "$(HERMES_HOME=$H HERMES_ARGS='-p proj' hh_stop_reason local-3f9a1c7e)" "text_response(finish_reason=stop) api_calls=12/150"
eq "stop reason: without the profile it is unknown (the old behaviour)" "$(HERMES_HOME=$H hh_stop_reason local-3f9a1c7e)" unknown

echo "passed=$pass failed=$fail"; [ "$fail" -eq 0 ]

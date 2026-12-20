#!/usr/bin/env bash
# Sourced by tests/run_tests.sh inside the hermes-run block (uses ok/bad/eq/say, runit, $tmp $W $FX $BIN
# $STUB_LOG $STUB_COUNT $ROOT). After a run opens its PR, hermes-run runs the target repo's quality gate
# in the sandbox, resumes the session once if it fails, and logs GATE_RESULT= (bead hermes-harness-27z).
. "$ROOT/lib/gate.sh"

# --- the gate command comes from the fenced block under "## Quality gate" in AGENTS_LOCAL.md ---
g="$tmp/gate-repo"; mkdir -p "$g"
printf '%s\n' '# Rules' '' '## Quality gate' '' 'Must pass:' '' '```bash' '# a comment' 'ruff check . && pytest -q' '```' '' '## Other' '```' 'not this' '```' > "$g/AGENTS_LOCAL.md"
eq "gate: the command is the first fenced block under Quality gate, comments dropped" "$(hh_gate_command "$g")" "ruff check . && pytest -q"
printf '%s\n' '## Quality gate' '```bash' '<e.g. ruff check . && pytest -q>' '```' > "$g/AGENTS_LOCAL.md"
hh_gate_command "$g" >/dev/null && bad "gate: a placeholder gate" "accepted" || ok "gate: a placeholder gate is not a command"
printf '%s\n' '## Environment' '- x' > "$g/AGENTS_LOCAL.md"
hh_gate_command "$g" >/dev/null && bad "gate: no gate block" "accepted" || ok "gate: no Quality gate block means no command"
hh_gate_command "$tmp/no-such-dir" >/dev/null && bad "gate: no AGENTS_LOCAL.md" "accepted" || ok "gate: no AGENTS_LOCAL.md means no command"

# --- hermes-run: stub docker runs the gate; STUB_GATE_RC / STUB_GATE_RC_2 are its exit codes ---
cat > "$tmp/bin/docker" <<'S'
#!/bin/sh
echo "docker $*" >> "${STUB_LOG:-/dev/null}"
case "$1" in
  ps) printf '%s\n' abc123; exit 0 ;;
  inspect) echo "${STUB_RUNNING:-true}"; exit 0 ;;
  exec)
    case "$*" in
      *"test -d"*) [ "${STUB_WS:-1}" = 1 ]; exit $? ;;
      *"bash -s"*) # hermes-file-limit piped into the sandbox
        echo "file-limit call" >> "$STUB_COUNT.fl"; [ -z "${STUB_FL_OUT:-}" ] || printf '%s\n' "$STUB_FL_OUT"; exit "${STUB_FL_RC:-0}" ;;
      *"-w /workspace/"*)
        n=$(cat "$STUB_COUNT.gate" 2>/dev/null || echo 0); n=$((n + 1)); echo "$n" > "$STUB_COUNT.gate"
        [ "$n" -ge 2 ] && rc=${STUB_GATE_RC_2:-${STUB_GATE_RC:-0}} || rc=${STUB_GATE_RC:-0}
        echo "gate output line (call $n)"; exit "$rc" ;;
    esac ;;
esac
exit 0
S
chmod +x "$tmp/bin/docker"
printf '%s\n' '## Quality gate' '```bash' 'make check' '```' > "$W/AGENTS_LOCAL.md"
gate_run() { # <env assignments...>: one run; Hermes calls all finish with the ok_done fixture
  rm -rf "$W/logs"; : > "$STUB_LOG"; rm -f "$STUB_COUNT" "$STUB_COUNT.gate" "$STUB_COUNT.fl"
  out=$(runit env "$@" STUB_FIXTURE="$FX/ok_done.log" STUB_FIXTURE_2="$FX/ok_done.log" "$BIN/hermes-run" 1 2>&1); rc=$?
}

gate_run STUB_GATE_RC=0
[ "$(grep -c '^hermes chat' "$STUB_LOG")" = 1 ] && say "$out" | grep -q '^GATE_RESULT=pass$' && [ $rc -eq 0 ] \
  && grep -q '^GATE_RESULT=pass$' "$W"/logs/run-*.log \
  && ok "gate: a passing gate adds GATE_RESULT=pass and no resume" || bad "gate: pass" "$rc $(grep -c '^hermes chat' "$STUB_LOG") $(say "$out" | tail -5)"
grep -q 'docker exec -w /workspace/widgets abc123 bash -lc make check' "$STUB_LOG" \
  && ok "gate: the command runs in the sandbox clone of the repo" || bad "gate: sandbox command" "$(grep docker "$STUB_LOG")"

gate_run STUB_GATE_RC=1 STUB_GATE_RC_2=0
second=$(awk '/^hermes chat/{n++} n==2' "$STUB_LOG")
[ "$(grep -c '^hermes chat' "$STUB_LOG")" = 2 ] && say "$second" | grep -q -- '--resume' && say "$second" | grep -q 'gate output line (call 1)' \
  && say "$second" | grep -q 'No human is present' \
  && ok "gate: a failing gate resumes the session once, with the gate output in the prompt" || bad "gate: resume" "$(grep -c '^hermes chat' "$STUB_LOG") $second"
say "$out" | grep -q '^GATE_RESULT=fail' && say "$out" | grep -q '^GATE_RESULT=pass$' && [ $rc -eq 0 ] \
  && ok "gate: fail then pass after the resume is logged and the run stays OK_DONE" || bad "gate: fail then pass" "$rc $(say "$out" | grep GATE)"

gate_run STUB_GATE_RC=1
[ "$(grep -c '^hermes chat' "$STUB_LOG")" = 2 ] && [ "$(grep -c 'bash -lc make check' "$STUB_LOG")" = 2 ] && [ $rc -eq 0 ] \
  && ok "gate: a second failure does not resume again and does not stop the loop" || bad "gate: second failure" "$rc $(grep -c '^hermes chat' "$STUB_LOG")"
[ "$(say "$out" | grep -c '^GATE_RESULT=fail')" = 2 ] && ok "gate: both failures are logged" || bad "gate: two fail lines" "$(say "$out" | grep GATE)"

printf '%s\n' '## Environment' '- x' > "$W/AGENTS_LOCAL.md"
gate_run STUB_GATE_RC=1
[ "$(grep -c '^hermes chat' "$STUB_LOG")" = 1 ] && say "$out" | grep -q '^GATE_RESULT=skipped' \
  && ok "gate: no gate block logs GATE_RESULT=skipped and runs nothing" || bad "gate: skipped" "$(say "$out" | grep GATE)"

printf '%s\n' '## Quality gate' '```bash' 'make check' '```' > "$W/AGENTS_LOCAL.md"
gate_run STUB_GATE_RC=1 HERMES_GATE=0
[ "$(grep -c '^hermes chat' "$STUB_LOG")" = 1 ] && say "$out" | grep -q '^GATE_RESULT=skipped' && ! grep -q 'bash -lc' "$STUB_LOG" \
  && ok "gate: HERMES_GATE=0 turns it off" || bad "gate: off" "$(say "$out" | grep GATE)"
printf '%s\n' '## Quality gate' '```bash' 'make check' '```' > "$W/AGENTS_LOCAL.md"

# every log ends with RUN_RESULT=, the first log of a gate resume too (the failure is written before the resume)
gate_run STUB_GATE_RC=1 STUB_GATE_RC_2=0
bad_end=0
for f in "$W"/logs/run-*.log; do [ "$(tail -n 1 "$f" | cut -c1-11)" = "RUN_RESULT=" ] || bad_end=$((bad_end + 1)); done
for f in "$W"/logs/run-*.timed.txt; do tail -n 1 "$f" | grep -q 'RUN_RESULT=' || bad_end=$((bad_end + 1)); done
[ "$bad_end" = 0 ] && ok "gate: every run log and timed log still ends with RUN_RESULT=, the first one of a gate resume too" \
  || bad "gate: logs end with RUN_RESULT" "$bad_end $(tail -n 2 "$W"/logs/run-*.log | cut -c1-60)"

# no running clone: the gate is skipped and LOGGED, and no session is resumed for docker's error
gate_run STUB_GATE_RC=1 STUB_WS=0
[ "$(grep -c '^hermes chat' "$STUB_LOG")" = 1 ] && grep -q '^GATE_RESULT=skipped: the sandbox has no running container' "$W"/logs/run-*.log \
  && [ "$(tail -n 1 "$W"/logs/run-*.log | cut -c1-11)" != "" ] && ! grep -q 'bash -lc' "$STUB_LOG" \
  && ok "gate: no clone in the sandbox logs GATE_RESULT=skipped and resumes nothing" || bad "gate: no clone" "$(grep -c '^hermes chat' "$STUB_LOG") $(grep GATE "$W"/logs/run-*.log)"

# a stopped sandbox container is started, as --clean does, and the gate runs
gate_run STUB_GATE_RC=0 STUB_RUNNING=false
grep -q '^docker start abc123' "$STUB_LOG" && say "$out" | grep -q '^GATE_RESULT=pass$' \
  && ok "gate: a stopped sandbox container is started and the gate runs" || bad "gate: stopped container" "$(grep docker "$STUB_LOG" | head -5)"

# AGENT_STOPPED, resumed to a PR, then a failing gate: the claim in the FIRST log still reaches notes_check
rm -rf "$W/logs"; : > "$STUB_LOG"; rm -f "$STUB_COUNT" "$STUB_COUNT.gate"
# the resumed sessions' logs hold no claim of their own (a resume does not claim again): strip it from the fixture
sed '/--claim/d' "$FX/ok_done.log" > "$tmp/ok_done_resumed.log"
out=$(runit env STUB_GATE_RC=1 STUB_GATE_RC_2=0 STUB_FIXTURE="$FX/agent_stopped.log" STUB_FIXTURE_2="$tmp/ok_done_resumed.log" "$BIN/hermes-run" 1 2>&1); rc=$?
[ "$(grep -c '^hermes chat' "$STUB_LOG")" = 3 ] && [ $rc -eq 0 ] && grep -q '^bd show organize_music-6ut.10' "$STUB_LOG" \
  && ok "gate: after an AGENT_STOPPED resume and a failing gate, the run is OK_DONE and the claimed bead is still checked" \
  || bad "gate: agent_stopped then gate" "$rc $(grep -c '^hermes chat' "$STUB_LOG") $(grep '^bd show' "$STUB_LOG" | head -3) $(say "$out" | tail -4)"
rm -f "$W/AGENTS_LOCAL.md"

# --- the file limit (bead 5z7) runs after the repo's gate when AGENTS_LOCAL.md has a File limit section ---
printf '%s\n' '## Quality gate' '```bash' 'make check' '```' '' '## File limit' '```' 'src/**/*.py' '```' > "$W/AGENTS_LOCAL.md"
FLV='src/a.py: 250 lines, max allowed 200 (new file)'
gate_run STUB_GATE_RC=0 STUB_FL_RC=0
[ -f "$STUB_COUNT.fl" ] && say "$out" | grep -q '^GATE_RESULT=pass$' && [ "$(grep -c '^hermes chat' "$STUB_LOG")" = 1 ] \
  && ok "file limit: a passing gate and a passing file limit is GATE_RESULT=pass" || bad "file limit: both pass" "$(say "$out" | grep GATE)"
gate_run STUB_GATE_RC=0 STUB_FL_RC=1 STUB_FL_OUT="$FLV"
second=$(awk '/^hermes chat/{n++} n==2' "$STUB_LOG")
say "$out" | grep -q '^GATE_RESULT=fail' && [ "$(grep -c '^hermes chat' "$STUB_LOG")" = 2 ] && say "$second" | grep -qF "$FLV" \
  && ok "file limit: a violation fails the gate and the resume prompt names the file and its maximum" || bad "file limit: violation" "$(say "$out" | grep GATE) $second"
gate_run STUB_GATE_RC=1 STUB_FL_RC=1 STUB_FL_OUT="$FLV"
second=$(awk '/^hermes chat/{n++} n==2' "$STUB_LOG")
say "$second" | grep -q 'gate output line' && say "$second" | grep -qF "$FLV" \
  && ok "file limit: when the gate also fails, the prompt carries both outputs" || bad "file limit: both fail" "$second"
gate_run STUB_GATE_RC=0 STUB_FL_RC=3
say "$out" | grep -q '^GATE_RESULT=pass$' && cat "$W"/logs/gate-*.txt | grep -q 'file limit: could not run' \
  && ok "file limit: a check that cannot run is noted and does not fail the gate" || bad "file limit: cannot run" "$(say "$out" | grep -E 'GATE|file limit')"
printf '%s\n' '## Quality gate' '```bash' 'make check' '```' > "$W/AGENTS_LOCAL.md"
gate_run STUB_GATE_RC=0 STUB_FL_RC=1 STUB_FL_OUT="$FLV"
say "$out" | grep -q '^GATE_RESULT=pass$' && [ ! -f "$STUB_COUNT.fl" ] \
  && ok "file limit: a repo without a File limit section is not checked at all" || bad "file limit: no opt-in" "$(say "$out" | grep GATE)"
printf '%s\n' '## Quality gate' '```bash' 'make check' '```' '' '## File limit' '```' '<e.g. src/**/*.py>' '```' > "$W/AGENTS_LOCAL.md"
gate_run STUB_GATE_RC=0 STUB_FL_RC=1 STUB_FL_OUT="$FLV"
say "$out" | grep -q '^GATE_RESULT=pass$' && [ ! -f "$STUB_COUNT.fl" ] \
  && ok "file limit: the template placeholder is not an opt-in" || bad "file limit: placeholder" "$(say "$out" | grep GATE)"

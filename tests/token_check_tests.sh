#!/usr/bin/env bash
# Bead hermes-harness-a0s: before it claims anything, hermes-run checks through Hermes that the sandbox has a
# usable GH_TOKEN, and ends RUN_RESULT=TOKEN_MISSING when it has not. No network: hermes/docker/gh are stubs.
# Self-contained: `bash tests/token_check_tests.sh`; tests/run_tests.sh runs it as a child.
set -uo pipefail
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd); ROOT=$(cd "$HERE/.." && pwd)
# shellcheck source=loop_fixture.sh
. "$HERE/loop_fixture.sh"
unset HERMES_EXCLUDE_LABELS HERMES_OPENING
export HERMES_GATE=0 HERMES_OPENING=0 HERMES_TOKEN_CHECK=1
export GH_TOKEN=s3cret-token-value # must never reach a log
db() { reset_db; bead om-a 1 open; }
# chat 1 is the token check: what the sandbox command printed
check_says() { printf '  ┊ 💻 $ printf "TOKEN_CHECK len=%%s auth=%%s\\n" ...\n%s\n\nResume this session with:\n' "$1" > "$STUB_PLAN/1"; }
# the whole prompt of chat N (`prompt` shows only its first line)
full_prompt() { awk -v n="$1" '/^PROMPT: /{k++} k==n' "$STUB_LOG"; }
all_logs() { cat "$W"/logs/* 2>/dev/null; }

# --- the check's prompt names the command and never the token ---
db; check_says "TOKEN_CHECK len=40 auth=ok"; hrun 1
full_prompt 1 | grep -q 'TOKEN_CHECK len=%s auth=%s' && full_prompt 1 | grep -q 'gh auth status' \
  && ok "check: chat 1 is the token check and runs the length and gh auth status command" || bad "check: prompt" "$(full_prompt 1)"
case $(full_prompt 1) in *s3cret-token-value*) bad "check: the prompt leaks the token" ;; *) ok "check: the prompt does not contain the token" ;; esac
prompt 2 | grep -q 'Work issue om-a ' && ok "ok: a passing check goes on to the real run, which names the issue" || bad "ok: second chat" "$(prompt 2)"
echo "$out" | grep -q 'TOKEN_CHECK=ok' && ok "ok: the check result is printed" || bad "ok: result line" "$out"

# --- length 0: nothing claimed, RUN_RESULT=TOKEN_MISSING, loop stops, no bead changes ---
db; check_says "TOKEN_CHECK len=0 auth=fail"; hrun 3
eq "missing: only the check chat ran" "$(chats)" 1
grep -q '^bd update' "$STUB_LOG" && bad "missing: a bead was changed" "$(grep '^bd update' "$STUB_LOG")" || ok "missing: no bead was claimed or changed"
echo "$out" | grep -q 'FINAL_RESULT=TOKEN_MISSING' && ok "missing: FINAL_RESULT=TOKEN_MISSING" || bad "missing: final result" "$out"
[ "$rc" = 1 ] && ok "missing: exit status 1" || bad "missing: exit status" "$rc"
[ "$(tail -n 1 "$(first_log)")" = "RUN_RESULT=TOKEN_MISSING" ] && ok "missing: the run log ends RUN_RESULT=TOKEN_MISSING" || bad "missing: log" "$(cat "$(first_log)")"
grep -q 'GH_TOKEN is empty' "$(first_log)" && ok "missing: the log says which check failed" || bad "missing: reason" "$(cat "$(first_log)")"
case "$out$(all_logs)" in *s3cret-token-value*) bad "missing: the token value is in the output or a log" ;; *) ok "missing: no secret value in the output or the logs" ;; esac
# (hermes-supervise tries a gateway restart first; the fixture's hermes refuses it, so: busy, ASK_HUMAN; bead bau)
sup_out=$(export HERMES_HEAL_INTERVAL=0 HERMES_HEAL_ATTEMPTS=1; sup 2>&1); case $sup_out in *CLASS=TOKEN_MISSING*ACTION=ASK_HUMAN*) ok "missing: hermes-supervise reads CLASS=TOKEN_MISSING" ;; *) bad "missing: supervise" "$sup_out" ;; esac

# --- a token that is set but rejected by gh also stops ---
db; check_says "TOKEN_CHECK len=40 auth=fail"; hrun 1
grep -q 'gh auth status fails' "$(first_log)" && eq "rejected: only the check ran" "$(chats)" 1 || bad "rejected: log" "$(cat "$(first_log)" 2>&1)"

# --- no answer (model failed): a warning, the run goes on ---
db; printf 'something unrelated\n\nResume this session with:\n' > "$STUB_PLAN/1"; hrun 1
echo "$out" | grep -q 'TOKEN_CHECK=unknown' && prompt 2 | grep -q 'Work issue om-a ' \
  && ok "unknown: no result line warns and the run goes on" || bad "unknown: out" "$out"

# --- checked once per launch, not before every run ---
db; bead om-b 2 open; check_says "TOKEN_CHECK len=40 auth=ok"; hrun 2
eq "once: one check chat plus two runs" "$(chats)" 3

# --- HERMES_TOKEN_CHECK=0 turns it off ---
db; HERMES_TOKEN_CHECK=0 hrun 1
eq "off: only the run chat" "$(chats)" 1

echo "passed=$pass failed=$fail"; [ "$fail" -eq 0 ]

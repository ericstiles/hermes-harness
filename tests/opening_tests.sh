#!/usr/bin/env bash
# Bead hermes-harness-vv3: before Hermes starts, hermes-run does the fixed opening (sync, claim, branch,
# status, bd show) in the sandbox clone and puts the result in the prompt, so the agent skips those turns.
# Self-contained: `bash tests/opening_tests.sh`; tests/run_tests.sh runs it as a child.
set -uo pipefail
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd); ROOT=$(cd "$HERE/.." && pwd)
# shellcheck source=loop_fixture.sh
. "$HERE/loop_fixture.sh"
unset HERMES_EXCLUDE_LABELS HERMES_OPENING
export HERMES_GATE=0 # these tests are about the opening, not the gate

# stub docker: one running container; the opening call (`bash -lc <script> opening <id>`) prints
# $STUB_OPENING_OUT and exits $STUB_OPENING_RC (default: a clean opening)
cat > "$tmp/bin/docker" <<'S'
#!/bin/sh
echo "docker $*" | tr '\n' ' ' >> "$STUB_LOG"; echo >> "$STUB_LOG" # the script argument spans lines
case "$1" in
  ps) printf '%s\n' abc123; exit 0 ;;
  inspect) echo true; exit 0 ;;
  exec)
    case "$*" in
      *"test -d"*) [ "${STUB_WS:-1}" = 1 ]; exit $? ;;
      *" opening "*)
        printf '%s\n' "${STUB_OPENING_OUT:-== git status
## bd/om-a
OPENING_CLAIMED=1
OPENING_BRANCH=bd/om-a (new, from origin/main)
OPENING_STEP=done}"
        exit "${STUB_OPENING_RC:-0}" ;;
    esac ;;
esac
exit 0
S
chmod +x "$tmp/bin/docker"
db() { reset_db; bead om-a 1 open; }
log1() { cat "$(first_log)"; }
# the whole prompt of chat N: the hermes stub logs it with its newlines, `prompt` shows only the first line
full_prompt() { awk -v n="$1" '/^PROMPT: /{k++} k==n' "$STUB_LOG"; }

# --- the prompt carries the opening section with the branch and the issue ---
db; hrun 1
full_prompt 1 | grep -q 'Work issue om-a ' && full_prompt 1 | grep -q 'hermes-run already did' \
  && full_prompt 1 | grep -q 'bd/om-a (new, from origin/main)' && full_prompt 1 | grep -q 'OPENING_CLAIMED=1' \
  && ok "opening: the prompt says what hermes-run did, with the branch and the claim" || bad "opening: prompt" "$(full_prompt 1)"
grep -q 'docker exec -w /workspace/widgets abc123 bash -lc .* opening om-a' "$STUB_LOG" \
  && ok "opening: the steps run in the sandbox clone of the repo, for the picked issue" || bad "opening: sandbox command" "$(grep docker "$STUB_LOG")"

# --- the claim happens before Hermes starts, and is in the run log so the run's bead is known ---
n_open=$(grep -n 'docker exec.* opening om-a' "$STUB_LOG" | head -n 1 | cut -d: -f1)
n_chat=$(grep -n '^PROMPT: ' "$STUB_LOG" | head -n 1 | cut -d: -f1)
[ -n "$n_open" ] && [ -n "$n_chat" ] && [ "$n_open" -lt "$n_chat" ] \
  && ok "opening: it runs before Hermes starts" || bad "opening: order" "$n_open $n_chat"
log1 | grep -q '^OPENING: bd update om-a --claim' && say "$out" | grep -q 'BEADS: worked om-a' \
  && ok "opening: the claim is logged in the form the run's bead is read from" || bad "opening: claim line" "$(log1 | grep OPENING) $(say "$out" | grep BEADS)"

# --- a step that fails: logged, and Hermes still starts and is told to do the opening itself ---
db; STUB_OPENING_RC=13 STUB_OPENING_OUT='== git fetch origin
fatal: could not read from remote
OPENING_STEP=fetch' hrun 1
[ "$(chats)" = 1 ] && prompt 1 | grep -q 'stopped at fetch' && prompt 1 | grep -q 'AGENTS.md steps 1 to 5' \
  && log1 | grep -q '^OPENING: stopped at fetch' && ! log1 | grep -q '^OPENING: bd update' \
  && ok "opening: a failed fetch is logged and Hermes still starts, told to do the steps itself" || bad "opening: failed fetch" "$(chats) $(prompt 1) $(log1 | grep OPENING)"
db; STUB_OPENING_RC=14 STUB_OPENING_OUT='OPENING_CLAIMED=1
fatal: your local changes would be overwritten
OPENING_STEP=branch' hrun 1
log1 | grep -q '^OPENING: bd update om-a --claim' && log1 | grep -q '^OPENING: stopped at branch' && prompt 1 | grep -q 'already claimed' \
  && ok "opening: a failure after the claim still logs the claim and says so in the prompt" || bad "opening: branch failure" "$(log1 | grep OPENING) $(prompt 1)"

# --- a review-fix issue keeps the agent's own flow ---
db; STUB_OPENING_RC=11 STUB_OPENING_OUT='OPENING_STEP=review-fix' hrun 1
! prompt 1 | grep -q 'hermes-run already did' && prompt 1 | grep -q 'Work issue om-a ' \
  && ok "opening: a review-fix issue gets no opening section and is still named" || bad "opening: review-fix" "$(prompt 1)"

# --- switches: HERMES_OPENING=0, no clone in the sandbox ---
db; HERMES_OPENING=0 hrun 1
! grep -q ' opening ' "$STUB_LOG" && ! prompt 1 | grep -q 'hermes-run already did' \
  && ok "opening: HERMES_OPENING=0 turns it off" || bad "opening: off" "$(grep docker "$STUB_LOG")"
db; STUB_WS=0 hrun 1
[ "$(chats)" = 1 ] && ! prompt 1 | grep -q 'hermes-run already did' \
  && ok "opening: no clone in the sandbox means no opening, and Hermes clones it itself" || bad "opening: no clone" "$(prompt 1)"

# --- a resumed session does not repeat it ---
db; printf '  ┊ 💻 $ bd update om-a --claim --json\nI have a question for you\n\nResume this session with:\n  hermes --resume 20261220_000000_abc\nSession:  20261220_000000_abc\n' > "$STUB_PLAN/1"
hrun 1
if [ "$(chats)" = 2 ]; then
  [ "$(grep -c ' opening om-a' "$STUB_LOG")" = 1 ] && ! prompt 2 | grep -q 'hermes-run already did' \
    && ok "opening: a resumed session does not repeat the opening" || bad "opening: resume" "$(grep -c ' opening om-a' "$STUB_LOG") $(prompt 2)"
else bad "opening: the stopped session was not resumed" "chats=$(chats)"; fi

echo "passed=$pass failed=$fail"; [ "$fail" = 0 ]

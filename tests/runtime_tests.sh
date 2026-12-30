#!/usr/bin/env bash
# Bead hermes-harness-n9t7: HERMES_RUNTIME picks the agent behind hermes-run (lib/worker.sh, lib/worker/<name>.sh).
# Stubs only: `pi` here is a fake that records its command line and directory; nothing says how real pi behaves.
# Self-contained: `bash tests/runtime_tests.sh`; tests/run_tests.sh runs it as a child.
set -uo pipefail
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd); ROOT=$(cd "$HERE/.." && pwd)
# shellcheck source=loop_fixture.sh
. "$HERE/loop_fixture.sh"
unset HERMES_EXCLUDE_LABELS HERMES_WIP_SAVE HERMES_RUNTIME HERMES_ARGS
cat > "$tmp/bin/pi" <<'S'
#!/bin/sh
for last; do :; done
echo "PI_ARGS: $*" >> "$STUB_LOG"; echo "PI_PWD: $(pwd -P)" >> "$STUB_LOG"; echo "PI_PROMPT: $last" >> "$STUB_LOG"
echo "PR https://github.com/o/r/pull/1"
S
chmod +x "$tmp/bin/pi"
logline() { grep "^$1: " "$STUB_LOG" | head -n 1; }

# --- a runtime that does not exist is refused before anything runs, naming the ones that do ---
reset_db; bead om-a 1 open
HERMES_RUNTIME=nope hrun 1
[ "$rc" = 2 ] && say "$out" | grep -q "HERMES_RUNTIME='nope' is not a runtime; available: hermes pi" && [ "$(chats)" = 0 ] \
  && ok "unknown runtime: exit 2, the available runtimes are named, nothing started" || bad "unknown runtime" "$rc $out"
HERMES_RUNTIME='../x' hrun 1
[ "$rc" = 2 ] && ok "a runtime name with a slash is refused" || bad "runtime slash" "$rc $out"

# --- the default is the Hermes runtime, with the command line and prompt it always had ---
reset_db; bead om-a 1 open; agent_run 1 om-a "PR https://github.com/o/r/pull/1"
HERMES_ARGS="--provider p -m m1" hrun 1
[ "$(chats)" = 1 ] && prompt 1 | grep -q 'for the repo in /workspace/widgets (clone acme/widgets with gh if missing; otherwise run:' \
  && ! say "$out" | grep -q '^runtime:' \
  && ok "default runtime: hermes chat runs, the prompt names /workspace/<repo>, no runtime line" || bad "default runtime" "$(chats) $(prompt 1 | head -c 300) $out"

# --- HERMES_RUNTIME=pi: pi -p in its own clone dir on this host; no docker, no token check, no session ---
reset_db; bead om-a 1 open; printf '#!/bin/sh\nexit 1\n' > "$tmp/bin/docker"
HERMES_RUNTIME=pi HERMES_TOKEN_CHECK=1 HERMES_ARGS="--provider ollama --model qwen3-coder:latest" hrun 1
args=$(logline PI_ARGS); pwd_=$(logline PI_PWD)
[ "$(chats)" = 0 ] && [ -n "$args" ] \
  && ok "pi runtime: pi ran and hermes chat did not" || bad "pi ran" "$(chats) $args $out"
case $args in "PI_ARGS: -p --no-session --provider ollama --model qwen3-coder:latest -- "*) ok "pi runtime: -p, --no-session, then HERMES_ARGS, then the prompt after --" ;; *) bad "pi argv" "$args" ;; esac
[ "$pwd_" = "PI_PWD: $W/logs/workspace/widgets" ] && ok "pi runtime: pi starts in <logs>/workspace/<repo>, not in the checkout" || bad "pi cwd" "$pwd_ (want $W/logs/workspace/widgets)"
logline PI_PROMPT | grep -q "for the repo in $W/logs/workspace/widgets (clone acme/widgets with gh into $W/logs/workspace/widgets if $W/logs/workspace/widgets/.git is missing; otherwise run:" \
  && ok "pi runtime: the prompt names that directory and says to clone into it" || bad "pi prompt" "$(logline PI_PROMPT | head -c 400)"
say "$out" | grep -q '^runtime: pi on this host' && say "$out" | grep -q 'model: qwen3-coder:latest | provider: ollama' \
  && ! say "$out" | grep -q 'Docker daemon not running' && ! say "$out" | grep -q 'TOKEN_CHECK' \
  && ok "pi runtime: the runtime and its skipped steps are said once; model and provider come from HERMES_ARGS; docker is not needed" || bad "pi banner" "$out"
grep -q '^RUN_RESULT=' "$(first_log)" && ok "pi runtime: the run is classified (RUN_RESULT in the log)" || bad "pi RUN_RESULT" "$(tail -n 5 "$(first_log)")"
say "$out" | grep -q 'CONTEXT: unavailable (runtime pi has no sessions)' && ok "pi runtime: no session, so the context line says why" || bad "pi context" "$out"
say "$out" | grep -q 'CONTEXT: baseline' && bad "pi runtime: no hermes prompt-size baseline" "$out" || ok "pi runtime: no hermes prompt-size baseline line (i9yt)"
say "$out" | grep -q 'no session id' && bad "pi runtime: no 'no session id' note" "$out" || ok "pi runtime: no 'no session id' note, the runtime has no sessions (i9yt)"

# --- --clean resets the Hermes sandbox clone; a runtime with no sandbox refuses it ---
reset_db; bead om-a 1 open
HERMES_RUNTIME=pi hrun --clean 1
[ "$rc" = 2 ] && [ -z "$(logline PI_ARGS)" ] && ok "pi runtime: --clean is refused (exit 2) and nothing runs" || bad "pi --clean" "$rc $out"

echo "passed=$pass failed=$fail"; [ "$fail" -eq 0 ]

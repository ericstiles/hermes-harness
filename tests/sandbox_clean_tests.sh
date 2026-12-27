#!/usr/bin/env bash
# Sourced by tests/run_tests.sh inside the hermes-run block (uses ok/bad/eq, runit, $tmp $W $FX $BIN
# $STUB_LOG $STUB_COUNT). The stub docker answers: STUB_CONTAINERS (ids from `ps`),
# STUB_RUNNING (true|false), STUB_WS=0 (no /workspace/<name>), STUB_DIRTY (diff output),
# STUB_RESET_RC (exit of the reset).
# hermes-run --clean resets /workspace/<name> in the sandbox to origin/main, saving uncommitted work first.
fresh() { rm -rf "$W/logs"; : > "$STUB_LOG"; rm -f "$STUB_COUNT"; }
execs() { grep '^docker exec' "$STUB_LOG"; }
chats() { grep -c '^hermes chat' "$STUB_LOG"; }

fresh; STUB_FIXTURE="$FX/ok_done.log" STUB_CONTAINERS=c1 runit "$BIN/hermes-run" 1 >/dev/null 2>&1
[ -z "$(execs)" ] && ok "clean: without --clean the sandbox is not touched" || bad "clean: untouched" "$(execs)"

# dirty workspace: saved as a patch BEFORE the reset, then the run goes ahead
fresh
out=$(STUB_FIXTURE="$FX/ok_done.log" STUB_CONTAINERS=c1 STUB_DIRTY='diff --git a/t.py b/t.py' runit "$BIN/hermes-run" --clean 1 2>&1); rc=$?
p=$(ls "$W"/logs/sandbox-dirty-*.patch 2>/dev/null)
[ -n "$p" ] && grep -q '^diff --git a/t.py' "$p" && say "$out" | grep -q "saved uncommitted work" \
  && ok "clean: uncommitted sandbox work is saved to logs/sandbox-dirty-*.patch" || bad "clean: patch" "$(ls "$W/logs") $out"
grep -q '^docker ps -a --filter ancestor=stub' "$STUB_LOG" && ok "clean: the container is found by the configured sandbox image" || bad "clean: image filter" "$(grep '^docker ps' "$STUB_LOG")"
first=$(execs | grep -n 'git diff HEAD' | cut -d: -f1); reset=$(execs | grep -n 'origin/main' | cut -d: -f1)
[ -n "$first" ] && [ -n "$reset" ] && [ "$first" -lt "$reset" ] && execs | grep -q '/workspace/widgets' \
  && execs | grep 'origin/main' | grep -q 'clean -fd' \
  && ok "clean: the patch is taken before /workspace/<name> is reset to origin/main" || bad "clean: order" "$(execs)"
[ $rc -eq 0 ] && [ "$(chats)" = 1 ] && ok "clean: the run starts after a successful clean" || bad "clean: run after" "$rc $(chats)"

# clean workspace: no empty patch file left behind
fresh; STUB_FIXTURE="$FX/ok_done.log" STUB_CONTAINERS=c1 runit "$BIN/hermes-run" 1 --clean >/dev/null 2>&1
[ -z "$(ls "$W"/logs/sandbox-dirty-*.patch 2>/dev/null)" ] && execs | grep -q 'origin/main' \
  && ok "clean: a clean workspace leaves no patch file (flag after N works too)" || bad "clean: empty patch" "$(ls "$W/logs")"

# a stopped persistent container is started for the clean
fresh; STUB_FIXTURE="$FX/ok_done.log" STUB_CONTAINERS=c1 STUB_RUNNING=false runit "$BIN/hermes-run" --clean 1 >/dev/null 2>&1
grep -q '^docker start c1' "$STUB_LOG" && ok "clean: a stopped sandbox container is started first" || bad "clean: start" "$(cat "$STUB_LOG")"

# no workspace yet: nothing to reset, not an error
fresh
out=$(STUB_FIXTURE="$FX/ok_done.log" STUB_CONTAINERS=c1 STUB_WS=0 runit "$BIN/hermes-run" --clean 1 2>&1); rc=$?
[ $rc -eq 0 ] && ! execs | grep -q 'origin/main' && say "$out" | grep -q 'clone it fresh' \
  && ok "clean: a missing workspace is reported and the run continues" || bad "clean: no workspace" "$rc $out"

# refusals: never guess which container, never run on a failed reset
for case_ in "none::0" "two:c1 c2:2"; do
  label=${case_%%:*}; rest=${case_#*:}; ids=${rest%:*}
  fresh; out=$(STUB_FIXTURE="$FX/ok_done.log" STUB_CONTAINERS="$ids" runit "$BIN/hermes-run" --clean 1 2>&1); rc=$?
  [ $rc -eq 2 ] && [ "$(chats)" = 0 ] && say "$out" | grep -q 'expected one sandbox container' && [ -z "$(execs)" ] \
    && ok "clean: $label matching containers -> exit 2, nothing reset, no run" || bad "clean: $label containers" "$rc $out"
done
fresh
out=$(STUB_FIXTURE="$FX/ok_done.log" STUB_CONTAINERS=c1 STUB_DIRTY='diff --git a/x b/x' STUB_RESET_RC=1 runit "$BIN/hermes-run" --clean 1 2>&1); rc=$?
[ $rc -eq 2 ] && [ "$(chats)" = 0 ] && [ -n "$(ls "$W"/logs/sandbox-dirty-*.patch 2>/dev/null)" ] \
  && ok "clean: a failed reset stops before any run, the patch is kept" || bad "clean: reset failure" "$rc $out"

# argument checks
fresh; out=$(runit "$BIN/hermes-run" --clena 2>&1); rc=$?
[ $rc -eq 2 ] && [ "$(chats)" = 0 ] && ok "hermes-run rejects an unknown argument" || bad "hermes-run bad arg" "$rc $out"

# hermes-launch passes --clean through
out=$(cd "$W" && GH_TOKEN=x "$BIN/hermes-launch" --clean --dry-run 2>&1)
say "$out" | grep -q "hermes-run' --clean 10" && ok "launch --clean passes the flag to hermes-run" || bad "launch --clean" "$out"
out=$(cd "$W" && GH_TOKEN=x "$BIN/hermes-launch" --help 2>&1)
say "$out" | grep -q -- '--clean' && ok "launch --help documents --clean" || bad "launch help --clean" "$out"
rm -rf "$W/logs"

# --- HERMES_WORKER (bead oqn): a second loop in the same repo, with its own lock, logs and sandbox clone ---
other_clone() { execs | grep -E "/workspace/widgets([^-a-z0-9]|$)"; } # a path of the DEFAULT clone
fresh
out=$(HERMES_WORKER=b STUB_FIXTURE="$FX/ok_done.log" STUB_CONTAINERS=c1 runit "$BIN/hermes-run" --clean 1 2>&1); rc=$?
execs | grep -q '/workspace/widgets-b' && [ -z "$(other_clone)" ] \
  && ok "worker: --clean resets /workspace/<name>-b only, never the default clone" || bad "worker: clone path" "$(execs)"
[ "$rc" = 0 ] && ls "$W"/logs/worker-b/run-*.log >/dev/null 2>&1 && [ -z "$(ls "$W"/logs/run-*.log 2>/dev/null)" ] && [ ! -e "$W/logs/worker-b/.run-beads.lock" ] \
  && ok "worker: its logs are under logs/worker-b/ and its lock is removed on exit" || bad "worker: logs or lock" "$rc $(ls -a "$W/logs" "$W/logs/worker-b" 2>&1)"
fresh; STUB_FIXTURE="$FX/ok_done.log" STUB_CONTAINERS=c1 runit "$BIN/hermes-run" --clean 1 >/dev/null 2>&1
execs | grep -q '/workspace/widgets' && ! execs | grep -q 'widgets-' && ls "$W"/logs/run-*.log >/dev/null 2>&1 \
  && ok "worker: with HERMES_WORKER unset the default clone and logs are unchanged" || bad "worker: default regression" "$(execs)"

fresh; sleep 60 & holder=$!; mkdir -p "$W/logs/worker-a/.run-beads.lock"; echo "$holder" > "$W/logs/worker-a/.run-beads.lock/pid"
out=$(HERMES_WORKER=a STUB_FIXTURE="$FX/ok_done.log" runit "$BIN/hermes-run" 1 2>&1); rc=$?
[ "$rc" = 3 ] && say "$out" | grep -q "pid $holder" && [ "$(chats)" = 0 ] \
  && ok "worker: a second launch with the same id is refused (exit 3) and names the pid" || bad "worker: same id" "$rc $out"
out=$(HERMES_WORKER=b STUB_FIXTURE="$FX/ok_done.log" runit "$BIN/hermes-run" 1 2>&1); rc=$?
[ "$rc" = 0 ] && [ "$(chats)" = 1 ] && ok "worker: another id starts while worker a is running" || bad "worker: second worker" "$rc $out"
out=$(STUB_FIXTURE="$FX/ok_done.log" runit "$BIN/hermes-run" 1 2>&1); rc=$?
[ "$rc" = 0 ] && ok "worker: the default loop starts while a worker is running" || bad "worker: default beside worker" "$rc $out"
mkdir -p "$W/logs/.run-beads.lock"; echo "$holder" > "$W/logs/.run-beads.lock/pid"
out=$(cd "$W" && "$BIN/hermes-status" 2>&1)
say "$out" | grep -q "^default: running (pid $holder)" && say "$out" | grep -q "^worker a: running (pid $holder)" && say "$out" | grep -q '^worker b: not running' \
  && ok "worker: hermes-status lists the default loop and each worker" || bad "worker: status" "$(say "$out" | sed -n '/== loops/,/== latest/p')"
kill "$holder" 2>/dev/null; wait "$holder" 2>/dev/null

for id in A a/b a.b ''; do
  fresh; out=$(HERMES_WORKER="$id" STUB_FIXTURE="$FX/ok_done.log" runit "$BIN/hermes-run" 1 2>&1); rc=$?
  [ "$rc" = 2 ] && [ "$(chats)" = 0 ] && say "$out" | grep -q 'HERMES_WORKER=' \
    && ok "worker: HERMES_WORKER='$id' is rejected (exit 2, no run)" || bad "worker: invalid '$id'" "$rc $out"
done
rm -rf "$W/logs"

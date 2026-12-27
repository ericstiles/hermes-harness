#!/usr/bin/env bash
# Bead hermes-harness-y09: after a run ends by timeout, crash or watchdog stop, hermes-run commits and pushes the
# sandbox clone's uncommitted work itself, with no model call. Part 1 runs the REAL script (lib/wipsave.sh) in a
# throwaway clone with a bare remote; part 2 runs hermes-run with a stub docker. No network, no model.
# Self-contained: `bash tests/wip_save_tests.sh`; tests/run_tests.sh runs it as a child.
set -uo pipefail
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd); ROOT=$(cd "$HERE/.." && pwd)
# shellcheck source=loop_fixture.sh
. "$HERE/loop_fixture.sh"
unset HERMES_EXCLUDE_LABELS HERMES_OPENING HERMES_WIP_SAVE
export HERMES_GATE=0 HERMES_OPENING=0 GIT_CONFIG_GLOBAL=/dev/null
. "$ROOT/lib/wipsave.sh"
SCRIPT=$(hh_wipsave_script)
R="$tmp/repo"; O="$tmp/o.git"

fresh() { # a bare origin with main, and a clone of it in $R
  rm -rf "$O" "$R" "$tmp/seed"
  git init -q --bare -b main "$O"
  git clone -q "$O" "$tmp/seed" 2>/dev/null; echo base > "$tmp/seed/f"
  git -C "$tmp/seed" -c user.name=t -c user.email=t@t add f; git -C "$tmp/seed" -c user.name=t -c user.email=t@t commit -q -m base
  git -C "$tmp/seed" push -q origin HEAD:main; git clone -q "$O" "$R"
}
save() { (cd "$R" && bash -c "$SCRIPT" wipsave om-a timeout 2>&1); }
branch() { git -C "$R" rev-parse --abbrev-ref HEAD; }

# --- dirty on bd/om-a: a wip commit on that branch, pushed; the tree is clean afterwards ---
fresh; git -C "$R" switch -q -c bd/om-a; echo new > "$R/new.py"; echo edit >> "$R/f"
out=$(save); rc=$?
[ "$rc" = 0 ] && [ "$(branch)" = bd/om-a ] && [ -z "$(git -C "$R" status --porcelain)" ] \
  && ok "dirty on bd/om-a: committed there, tree clean" || bad "bd branch: state" "rc=$rc $(branch) $out"
git -C "$O" show bd/om-a:new.py 2>/dev/null | grep -q new && git -C "$O" log -1 --format=%s bd/om-a | grep -q '^wip(om-a): carried over from an unfinished run' \
  && ok "dirty on bd/om-a: pushed, subject 'wip(om-a): carried over from an unfinished run'" || bad "bd branch: pushed" "$(git -C "$O" log --oneline bd/om-a 2>&1)"
echo "$out" | grep -q '^WIPSAVE_BRANCH=bd/om-a$' && echo "$out" | grep -q '^WIPSAVE_PATHS=2$' && echo "$out" | grep -q '^WIPSAVE_FILES=.*new.py' \
  && ok "dirty on bd/om-a: reports branch, commit, path count and the paths" || bad "bd branch: report" "$out"

# --- on main or a detached HEAD or another bead's branch: wip/<UTC timestamp>, never that branch ---
for setup in "true" "git -C $R checkout -q --detach origin/main" "git -C $R switch -q -c bd/om-other"; do
  fresh; eval "$setup"; echo new > "$R/new.py"; before=$(git -C "$R" rev-parse --abbrev-ref HEAD)
  out=$(save); rc=$?; b=$(branch)
  case $b in wip/[0-9]*Z) w=1 ;; *) w=0 ;; esac
  [ "$rc" = 0 ] && [ "$w" = 1 ] && git -C "$O" show "$b:new.py" 2>/dev/null | grep -q new && [ -z "$(git -C "$R" status --porcelain)" ] \
    && ok "dirty on $before: saved on $b and pushed" || bad "wip branch from $before" "rc=$rc $b $out"
  if [ "$before" = bd/om-other ]; then
    git -C "$O" rev-parse -q --verify refs/heads/bd/om-other >/dev/null \
      && bad "another bead's branch got the work" "$out" || ok "dirty on bd/om-other: that branch is not touched or pushed"
  fi
done

# --- clean tree: nothing happens ---
fresh; out=$(save); rc=$?
[ "$rc" = 0 ] && echo "$out" | grep -q '^WIPSAVE=clean$' && [ -z "$(git -C "$O" branch --list 'wip/*')" ] \
  && ok "clean tree: WIPSAVE=clean, no branch, no commit" || bad "clean" "rc=$rc $out"

# --- the push fails: exit 20, nothing deleted ---
fresh; git -C "$R" switch -q -c bd/om-a; echo mine > "$R/new.py"; echo edit >> "$R/f"; git -C "$R" remote set-url --push origin "$tmp/nowhere.git"
out=$(save); rc=$?
[ "$rc" = 20 ] && echo "$out" | grep -q '^WIPSAVE=failed$' && grep -q mine "$R/new.py" && grep -q edit "$R/f" \
  && ok "push fails: exit 20, WIPSAVE=failed, every file and edit is still there" || bad "push fails" "rc=$rc $out"

# --- hermes-run: stub docker; the wipsave call prints $STUB_WIPSAVE_OUT and exits $STUB_WIPSAVE_RC ---
cat > "$tmp/bin/docker" <<'S'
#!/bin/sh
echo "docker $*" | tr '\n' ' ' >> "$STUB_LOG"; echo >> "$STUB_LOG"
case "$1" in
  ps) printf '%s\n' abc123; exit 0 ;;
  inspect) echo true; exit 0 ;;
  exec)
    case "$*" in
      *"test -d"*) exit 0 ;;
      *" wipsave "*) printf '%s\n' "${STUB_WIPSAVE_OUT:-WIPSAVE=clean}"; exit "${STUB_WIPSAVE_RC:-0}" ;;
    esac ;;
esac
exit 0
S
chmod +x "$tmp/bin/docker"
SAVED='WIPSAVE_BRANCH=bd/om-a
WIPSAVE_COMMIT=abc1234
WIPSAVE_PATHS=3
WIPSAVE_FILES=src/a.py tests/t.py new.py'
db() { reset_db; bead om-a 1 open; agent_run 1 om-a "Working on it"; echo 'bd update om-a --claim' > "$STUB_PLAN/1.sh"; }
tohung() { STUB_HANG_FIRST=1 STUB_SESSIONS=0 RUN_TIMEOUT=1s hrun 1; }
wipcalls() { grep -c 'docker exec .* wipsave ' "$STUB_LOG"; }

db; STUB_WIPSAVE_OUT=$SAVED tohung
echo "$out" | grep -q '^WIP_SAVED: bd/om-a abc1234 3 paths' && [ "$(wipcalls)" = 1 ] \
  && ok "run: a timed-out run's dirty tree is saved by hermes-run (WIP_SAVED line), once" || bad "run: saved" "calls=$(wipcalls) $(echo "$out" | tail -8)"
grep -q 'bd update om-a --append-notes WIP: bd/om-a - saved by hermes-run after TIMEOUT: src/a.py tests/t.py new.py' "$STUB_LOG" \
  && ok "run: the issue gets a 'WIP: bd/om-a - saved by hermes-run after TIMEOUT' note listing the paths" || bad "run: note" "$(grep 'bd update' "$STUB_LOG")"
grep -q 'bd unclaim om-a' "$STUB_LOG" && echo "$out" | grep -q '^FINAL_RESULT=TIMEOUT$' \
  && ok "run: after a good save the claim is released and the result stays TIMEOUT" || bad "run: release" "$(echo "$out" | tail -4)"
grep -q 'docker exec .* wipsave om-a TIMEOUT' "$STUB_LOG" && ok "run: the script gets the issue id and the reason" || bad "run: args" "$(grep wipsave "$STUB_LOG" | cut -c1-120)"

db; STUB_WIPSAVE_RC=20 STUB_WIPSAVE_OUT='WIPSAVE=failed' tohung
echo "$out" | grep -q '^WIP_SAVE_FAILED: ' && echo "$out" | grep -q '^FINAL_RESULT=WIP_SAVE_FAILED$' && [ "$rc" != 0 ] \
  && ok "run: a failed save ends the loop as WIP_SAVE_FAILED" || bad "run: failed" "rc=$rc $(echo "$out" | tail -6)"
grep -q 'bd unclaim' "$STUB_LOG" && bad "run: failed save released the claim" "$(grep 'bd unclaim' "$STUB_LOG")" || ok "run: a failed save keeps the claim (the files are untouched, a person looks)"
[ "$(sed -n 's/^RUN_RESULT=//p' "$(first_log)" | tail -n 1)" = WIP_SAVE_FAILED ] \
  && ok "run: the run log ends RUN_RESULT=WIP_SAVE_FAILED" || bad "run: log result" "$(tail -3 "$(first_log)")"
eq "run: supervise reads it back as WIP_SAVE_FAILED" "$("$BIN/hermes-supervise" --classify "$(first_log)")" WIP_SAVE_FAILED

db; tohung
[ "$(wipcalls)" = 1 ] && ! echo "$out" | grep -q 'WIP_SAVED\|WIP_SAVE_FAILED' && grep -q 'bd unclaim om-a' "$STUB_LOG" \
  && ok "run: nothing uncommitted -> no WIP line, the old flow goes on" || bad "run: clean" "$(echo "$out" | tail -5)"

db; HERMES_WIP_SAVE=0 tohung
[ "$(wipcalls)" = 0 ] && ok "run: HERMES_WIP_SAVE=0 turns the save off" || bad "run: off" "$(wipcalls)"

db; agent_run 1 om-a "$(printf 'PR: https://github.com/o/r/pull/1\nRUN_DONE')"; hrun 1
[ "$(wipcalls)" = 0 ] && ok "run: a run that is not stopped (no timeout or crash) is not touched" || bad "run: ok_done" "$(wipcalls)"

echo "passed=$pass failed=$fail"; [ "$fail" -eq 0 ]

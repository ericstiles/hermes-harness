#!/usr/bin/env bash
# lib/wipsave.sh — sourced by bin/hermes-run (bead y09): save a stopped run's uncommitted work without the model.
#
# After a run ends by timeout, crash or watchdog stop, the sandbox clone may hold files the agent wrote but never
# committed (a run that wrote 5 project files lost them this way). The model-driven wrap-up needs a working
# model, and the model is often what failed. hh_wipsave_run commits and pushes the tree itself, in the sandbox.
# Needs lib/sandbox.sh (hh_sandbox_container) and WATCHDOG. bash 3.2 compatible.
# Never deletes uncommitted work: a failed commit or push leaves every file where it was.

# Run in the sandbox clone: `bash -lc <script> wipsave <issue id> <reason>`. Prints WIPSAVE=clean (nothing to
# save), or WIPSAVE_BRANCH=/WIPSAVE_COMMIT=/WIPSAVE_PATHS=/WIPSAVE_FILES= after a pushed commit, or WIPSAVE=failed
# with exit 20. On bd/<issue> it commits there; on any other branch or a detached HEAD it opens
# wip/<UTC timestamp> from where it stands, so the work never lands on another bead's branch.
hh_wipsave_script() {
  cat <<'EOS'
id=$1
n=$(git status --porcelain 2>/dev/null | wc -l | tr -d ' ')
[ "$n" != 0 ] || { echo "WIPSAVE=clean"; exit 0; }
files=$(git status --porcelain | head -n 20 | cut -c4- | paste -sd ' ' -)
cur=$(git rev-parse --abbrev-ref HEAD 2>/dev/null)
br=$cur
if [ "$cur" != "bd/$id" ]; then
  br="wip/$(date -u +%Y%m%dT%H%M%SZ)"
  git switch -c "$br" 2>&1 || { echo "WIPSAVE=failed"; exit 20; }
fi
{ git add -A \
  && git -c user.name=hermes-run -c user.email=hermes-run@localhost commit -q --no-verify -m "wip($id): carried over from an unfinished run" \
  && git push origin "HEAD:refs/heads/$br"; } 2>&1 || { echo "WIPSAVE=failed"; exit 20; }
echo "WIPSAVE_BRANCH=$br"
echo "WIPSAVE_COMMIT=$(git rev-parse --short HEAD)"
echo "WIPSAVE_PATHS=$n"
echo "WIPSAVE_FILES=$files"
EOS
}

# hh_wipsave_run <image> <repo-name> <issue> <reason> <limit> <outfile> -> 0 saved or nothing to save,
# 20 the commit or push failed, 2 no sandbox to look in, 124 ran past <limit>.
hh_wipsave_run() {
  local c
  c=$(hh_sandbox_container "$1" 2>/dev/null) || return 2
  if [ "$(docker inspect -f '{{.State.Running}}' "$c" 2>/dev/null)" != true ]; then
    docker start "$c" >/dev/null 2>&1 || return 2
  fi
  docker exec "$c" test -d "/workspace/$2/.git" >/dev/null 2>&1 || return 2
  python3 "$WATCHDOG" --limit "$5" --extend 0 --grace 2s --log /dev/null -- \
    docker exec -w "/workspace/$2" "$c" bash -lc "$(hh_wipsave_script)" wipsave "$3" "$4" > "$6" 2>&1
}

# hh_wipsave_field <outfile> <name> -> the value of a WIPSAVE_<name>= line
hh_wipsave_field() { tr -d '\r' < "$1" | sed -n "s/^WIPSAVE_$2=//p" | tail -n 1; }

#!/usr/bin/env bash
# lib/opening.sh — sourced by bin/hermes-run (bead vv3): the fixed opening of a run, done by the wrapper
# in the sandbox clone before Hermes starts, so the agent does not spend its first turns on it
# (AGENTS.md "Main path" steps 1, 3 and 5: sync, claim, branch). The result goes into the prompt.
# Needs lib/sandbox.sh (hh_sandbox_container) and WATCHDOG. bash 3.2 compatible.
# Never fatal: a step that fails stops the opening there, and the prompt tells Hermes to do the
# remaining steps itself.

# The script run in the sandbox clone: `bash -lc <script> opening <issue id>`. Each exit code names
# the step it stopped at (the OPENING_STEP= line says the same); 0 = done. 15 = save: the clone had
# uncommitted work of another bead (or none on a bd/ branch) that could not be saved (bead omd).
hh_opening_script() {
  cat <<'EOS'
id=$1
step() { printf '== %s\n' "$*"; }
step "bd dolt pull"
bd dolt pull 2>&1 || echo "(bd dolt pull failed; going on with the local beads)"
step "bd show $id"
shown=$(bd show "$id" 2>&1) || { printf '%s\n' "$shown"; echo "OPENING_STEP=show"; exit 10; }
printf '%s\n' "$shown"
# a review-fix issue follows docs/AGENTS_REVIEW_FIX.md instead of the main path: leave it to the agent
case $shown in *review-fix*) echo "OPENING_STEP=review-fix"; exit 11 ;; esac
step "bd update $id --claim"
bd update "$id" --claim 2>&1 || { echo "OPENING_STEP=claim"; exit 12; }
echo "OPENING_CLAIMED=1"
bd dolt push 2>&1 || echo "(bd dolt push failed; the claim is local until it is pushed)"
step "git fetch origin"
git fetch origin 2>&1 || { echo "OPENING_STEP=fetch"; exit 13; }
# A new bead must never start on top of an earlier bead's leftovers (bead omd): `git switch -c` would carry
# uncommitted changes onto the new branch. Dirty and not already on bd/$id (a resume keeps its own work):
# on another bd/ branch commit it there as wip(<other>) and push it; anywhere else (main, detached) stash it.
cur=$(git rev-parse --abbrev-ref HEAD 2>/dev/null)
if [ "$cur" != "bd/$id" ] && [ -n "$(git status --porcelain 2>/dev/null)" ]; then
  step "save the clone's uncommitted work (on $cur) before bd/$id"
  case $cur in
    bd/*)
      { git add -A \
        && git -c user.name=hermes-run -c user.email=hermes-run@localhost commit -q --no-verify -m "wip(${cur#bd/}): saved by hermes-run before $id" \
        && git push origin "HEAD:refs/heads/$cur"; } 2>&1 || { echo "OPENING_STEP=save"; exit 15; }
      echo "OPENING_SAVED=committed on $cur and pushed (not part of $id)" ;;
    *)
      git stash push -u -m "hermes-run: left on $cur before $id" 2>&1 || { echo "OPENING_STEP=save"; exit 15; }
      echo "OPENING_SAVED=stashed from $cur (not part of $id)" ;;
  esac
fi
if git show-ref --verify --quiet "refs/remotes/origin/bd/$id"; then
  step "git switch bd/$id; git pull --ff-only origin bd/$id"
  { git switch "bd/$id" 2>&1 && git pull --ff-only origin "bd/$id" 2>&1; } || { echo "OPENING_STEP=branch"; exit 14; }
  echo "OPENING_BRANCH=bd/$id (existing, up to date with origin/bd/$id)"
elif git show-ref --verify --quiet "refs/heads/bd/$id"; then
  step "git switch bd/$id"
  git switch "bd/$id" 2>&1 || { echo "OPENING_STEP=branch"; exit 14; }
  echo "OPENING_BRANCH=bd/$id (existing, local only)"
else
  step "git switch --no-track -c bd/$id origin/main"
  git switch --no-track -c "bd/$id" origin/main 2>&1 || { echo "OPENING_STEP=branch"; exit 14; }
  echo "OPENING_BRANCH=bd/$id (new, from origin/main)"
fi
step "git status"
git status --short --branch 2>&1
echo "OPENING_STEP=done"
EOS
}

# hh_opening_run <image> <repo-name> <issue> <limit> <outfile> -> the script's exit status (0 done, 10-14
# the step it stopped at); 2 when it could not run at all (no single sandbox container, one that will
# not start, no clone of the repo in it); 124 when it ran past <limit>.
hh_opening_run() {
  local c
  c=$(hh_sandbox_container "$1" 2>/dev/null) || return 2
  if [ "$(docker inspect -f '{{.State.Running}}' "$c" 2>/dev/null)" != true ]; then
    docker start "$c" >/dev/null 2>&1 || return 2
  fi
  docker exec "$c" test -d "/workspace/$2/.git" >/dev/null 2>&1 || return 2
  python3 "$WATCHDOG" --limit "$4" --extend 0 --grace 2s --log /dev/null -- \
    docker exec -w "/workspace/$2" "$c" bash -lc "$(hh_opening_script)" opening "$3" > "$5" 2>&1
}

# hh_opening_step <outfile> <exit status> -> the step the opening ended at (done, claim, fetch, ...)
hh_opening_step() {
  local s
  s=$(tr -d '\r' < "$1" | sed -n 's/^OPENING_STEP=//p' | tail -n 1)
  [ -n "$s" ] || { [ "$2" = 124 ] && s=timeout || s=unknown; }
  printf '%s\n' "$s"
}

# hh_opening_log <issue> <outfile> <exit status> -> the OPENING: lines for the top of the run log. The
# claim line has the form lib/runtime.sh reads the run's bead from.
hh_opening_log() {
  local step; step=$(hh_opening_step "$2" "$3")
  printf 'OPENING: done by hermes-run in the sandbox (output kept in %s)\n' "${2##*/}"
  grep -q '^OPENING_CLAIMED=1' "$2" && printf 'OPENING: bd update %s --claim (done by hermes-run)\n' "$1"
  grep -q '^OPENING_SAVED=' "$2" && printf 'OPENING: saved earlier work first: %s\n' "$(tr -d '\r' < "$2" | sed -n 's/^OPENING_SAVED=//p' | tail -n 1)"
  if [ "$step" = done ]; then
    printf 'OPENING: %s\n' "$(tr -d '\r' < "$2" | sed -n 's/^OPENING_BRANCH=//p' | tail -n 1)"
  else
    printf 'OPENING: stopped at %s; Hermes does the remaining steps\n' "$step"
  fi
}

# hh_opening_prompt <issue> <outfile> <exit status> -> text appended to the run's prompt; empty for a
# review-fix issue (its own flow) so the prompt is the usual one.
hh_opening_prompt() {
  local step claimed=""; step=$(hh_opening_step "$2" "$3")
  [ "$step" != review-fix ] || return 0
  grep -q '^OPENING_CLAIMED=1' "$2" && claimed=1
  if [ "$step" = done ]; then
    printf ' OPENING (hermes-run already did AGENTS.md steps 1, 3 and 5 in /workspace/%s before you started: synced beads, claimed %s, and put the clone on its branch). Skip those steps and start at step 4. What it printed:\n%s' \
      "$NAME" "$1" "$(tail -n 40 "$2")"
  else
    printf ' OPENING (hermes-run tried the opening in /workspace/%s and stopped at %s%s). Do AGENTS.md steps 1 to 5 yourself where it did not finish. What it printed:\n%s' \
      "$NAME" "$step" "${claimed:+; $1 is already claimed by you, so do not claim it again}" "$(tail -n 40 "$2")"
  fi
}

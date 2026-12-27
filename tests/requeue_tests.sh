#!/usr/bin/env bash
# Bead hermes-harness-35r: a picked issue blocked by another bead is requeued (RUN_REQUEUED) and the
# loop works the blocker chain before returning to it. Self-contained: `bash tests/requeue_tests.sh`
# runs it alone; tests/run_tests.sh runs it as a child and adds up its ok/FAIL lines.
# No network: bd is a small fixture beads DB, hermes/docker/gh/ps are stubs.
set -uo pipefail
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd); ROOT=$(cd "$HERE/.." && pwd)
# shellcheck source=loop_fixture.sh
. "$HERE/loop_fixture.sh"

# --- test_classify_run_requeued_marker ---
. "$ROOT/lib/classify.sh"
mark() { agent_run 1 om-a "$1"; hermes_classify "$STUB_PLAN/1" 0; }
reset_db
eq "requeue: classify RUN_REQUEUED" "$(mark RUN_REQUEUED)" REQUEUED
eq "requeue: classify RUN_BLOCKED is still BLOCKED" "$(mark RUN_BLOCKED)" BLOCKED
eq "requeue: both markers are BLOCKED" "$(mark "$(printf 'RUN_REQUEUED\nRUN_BLOCKED')")" BLOCKED
eq "requeue: RUN_REQUEUED inside a sentence is not the marker" "$(mark 'then print RUN_REQUEUED and stop')" AGENT_STOPPED

# --- test_requeued_continues_loop ---
reset_db; bead om-a 2 open om-b; bead om-b 2 open; bead om-x 1 open
agent_run 1 om-a RUN_REQUEUED; agent_run 2 om-b NO_READY_WORK # any clean second run
hrun 2
[ $rc -eq 0 ] && [ "$(chats)" = 2 ] && ! say "$out" | grep -q 'Issue blocked' \
  && ok "requeue: the loop continues after REQUEUED" || bad "requeue: loop continues" "rc=$rc chats=$(chats) $(say "$out" | tail -5)"
prompt 1 | grep -q 'Work issue om-x ' && ok "requeue: an empty chain takes the first ready issue" \
  || bad "requeue: first pick" "$(prompt 1)"
prompt 2 | grep -q 'Follow AGENTS.md "Autonomous Beads workflow".*Work issue om-b ' \
  && ok "requeue: the next run is told to work the blocker, ahead of a higher priority issue" || bad "requeue: chain prompt" "$(prompt 2)"
grep -q '^RUN_RESULT=REQUEUED$' "$(first_log)" && grep -q '^REQUEUE: om-a blocked by om-b$' "$(first_log)" \
  && ok "requeue: the run log records the requeue" || bad "requeue: run log" "$(tail -4 "$(first_log)")"
say "$out" | grep -qx '== run 1/2 completed: REQUEUED (issue om-a)' \
  && say "$out" | grep -qx '== run 2/2 completed: QUEUE_EMPTY (issue om-b)' \
  && ok "run number: each run's end names its number, result and issue" || bad "run number" "$(say "$out" | grep '== run')"
say "$out" | grep -q 'BEADS: next om-b ' && ok "requeue: the BEADS: start line names the chosen issue" \
  || bad "requeue: BEADS next" "$(say "$out" | grep BEADS)"
say "$out" | grep -q '^BEADS: loop worked 2 issue(s): om-a om-b | requeued om-a -> om-b | ' \
  && ok "requeue: the loop summary shows what was requeued" || bad "requeue: summary" "$(say "$out" | grep 'BEADS: loop')"
dolt_pulls=$(grep -c '^bd dolt pull' "$STUB_LOG")
[ "$dolt_pulls" -ge 2 ] && ok "requeue: beads are pulled before the check and the chain pick" || bad "requeue: pulls" "$dolt_pulls"

# the requeue was the last allowed run: a good end, and supervise relaunches
reset_db; bead om-a 2 open om-b; bead om-b 2 open; agent_run 1 om-a RUN_REQUEUED
hrun 1
[ $rc -eq 0 ] && say "$out" | grep -q '^FINAL_RESULT=REQUEUED$' && ok "requeue: a requeue on the last run ends the loop cleanly" \
  || bad "requeue: last run" "rc=$rc $(say "$out" | tail -4)"

# --- test_supervise_requeued_is_done (owner's decision on PR #47: no relaunch, --max stays the cap) ---
log=$(first_log); sout=$(sup "$log")
say "$sout" | grep -q '^CLASS=REQUEUED$' && say "$sout" | grep -q '^ACTION=DONE$' && ! say "$sout" | grep -q '^NEXT=' \
  && say "$sout" | grep -q '^WHY=.*om-a.*waits on its blocker.*hermes-launch' \
  && ok "requeue: supervise says DONE and starts nothing" || bad "requeue: supervise" "$sout"
echo "LOOP_STOP=HARNESS_CHANGED left=4 files=lib/x.sh" >> "$log"
sout=$(sup "$log")
say "$sout" | grep -q '^NEXT=hermes-launch --reason HARNESS_CHANGED --max 4$' \
  && ok "requeue: a harness change after a requeue keeps the issues that were left" || bad "requeue: harness changed" "$sout"

# --- test_requeued_without_edge_is_blocked ---
refused() { # <label> <expected reason>
  hrun 3
  [ $rc -eq 1 ] && [ "$(chats)" = "${CHATS:-1}" ] && say "$out" | grep -q 'Issue blocked — stopping' \
    && say "$out" | grep -q "^REQUEUE_REFUSED: .*$2" && say "$out" | grep -q '^FINAL_RESULT=BLOCKED$' \
    && ok "requeue refused: $1" || bad "requeue refused: $1" "rc=$rc chats=$(chats) $(say "$out" | tail -6)"
}
reset_db; bead om-a 2 open; agent_run 1 om-a RUN_REQUEUED
refused "no blocker edge" 'no open blocker'
say "$out" | grep -qx '== run 1/3 completed: BLOCKED (issue om-a)' && ok "run number: the final result is shown, not the agent's" \
  || bad "run number: refused" "$(say "$out" | grep '== run')"
say "$(sup)" | grep -q '^ACTION=ASK_HUMAN$' && ok "requeue refused: supervise asks the human" || bad "requeue refused: supervise" "$(sup)"
reset_db; bead om-a 2 open om-b; bead om-b 2 closed; agent_run 1 om-a RUN_REQUEUED
refused "only a closed blocker" 'no open blocker'
reset_db; bead om-e 2 open "" '"issue_type": "epic"'; bead om-a 2 open "" '"parent": "om-e"'; agent_run 1 om-a RUN_REQUEUED
refused "an epic parent is not a blocker" 'no open blocker'
reset_db; bead om-a 2 in_progress om-b '"assignee": "hermes"'; bead om-b 2 open; agent_run 1 om-a RUN_REQUEUED
refused "still claimed" 'in_progress'
reset_db; bead om-a 2 open om-b '"assignee": "hermes"'; bead om-b 2 open; agent_run 1 om-a RUN_REQUEUED
refused "still assigned" 'assigned to hermes'
reset_db; bead om-a 2 open om-b; bead om-b 2 open om-a; agent_run 1 om-a RUN_REQUEUED
refused "a dependency cycle" 'cycle: om-a -> om-b -> om-a'
reset_db; agent_run 1 om-a RUN_REQUEUED
refused "bd cannot show the issue" 'bd show om-a failed'
reset_db; printf '\nRUN_REQUEUED\n\nResume this session with:\n' > "$STUB_PLAN/1"
refused "no claimed issue" 'no claimed issue'
reset_db; bead om-a 2 open om-b; bead om-b 2 open; agent_run 1 om-a RUN_REQUEUED; agent_run 2 om-a RUN_REQUEUED
CHATS=2 refused "the same issue twice in one launch" 'already requeued'

# a failed host pull only warns: the local state still decides
reset_db; bead om-a 2 open om-b; bead om-b 2 open; agent_run 1 om-a RUN_REQUEUED
STUB_PULL_FAIL=1 hrun 1
say "$out" | grep -q 'warning: bd dolt pull failed' && say "$out" | grep -q '^FINAL_RESULT=REQUEUED$' \
  && ok "requeue: a failed bd dolt pull warns and still requeues" || bad "requeue: pull fails" "$(say "$out" | tail -6)"

# --- chain-ordered pick (lib/requeue.sh): rebuilt from beads each time, so it survives launches ---
pick() { # sets picked, why (the explanation lines), rc
  local res
  res=$(HARNESS_HOME="$H" bash -c '. "$HARNESS_HOME/lib/requeue.sh"; hh_chain_pick
    echo "PICKED=$HH_CHAIN_PICK"; printf "%s\n" "$HH_CHAIN_LOG"' 2>"$tmp/pick.err"); rc=$?
  picked=$(say "$res" | sed -n 's/^PICKED=//p'); why=$(say "$res" | sed 1d)
}
chain_check() { # <label> <expected pick> <explanation substrings...>
  local label=$1 want=$2 e missing=""; shift 2
  pick
  for e in "$@"; do say "$why" | grep -qF -- "$e" || missing="$missing [$e]"; done
  [ $rc -eq 0 ] && [ "$picked" = "$want" ] && [ -z "$missing" ] && ok "chain pick: $label" \
    || bad "chain pick: $label" "rc=$rc picked='$picked' missing$missing :: $why $(cat "$tmp/pick.err")"
}
# --- test_chain_pick_deepest_ready_blocker ---
reset_db; rq om-a 2 open om-b; bead om-b 2 open om-c; bead om-c 3 open; bead om-x 1 open
chain_check "the deepest ready blocker, not an unrelated higher priority issue" om-c \
  'REQUEUE CHAIN: 1 requeued issue(s) still to be finished: om-a' 'om-a waits on om-b' 'om-b waits on om-c' \
  'next pick: om-c (a ready blocker; chain om-a -> om-b -> om-c)'
# --- test_chain_pick_returns_down_the_chain ---
set_status om-c closed; chain_check "then the next one down" om-b 'next pick: om-b'
set_status om-b closed
chain_check "then the requeued issue, ahead of higher priority" om-a 'next pick: om-a (it was requeued and its blockers are closed)'
set_status om-a in_progress; chain_check "a claimed issue leaves the chain" ""
[ -z "$why" ] && ok "chain pick: nothing requeued, nothing logged" || bad "chain pick: quiet" "$why"
# --- test_chain_pick_falls_back_when_chain_not_ready ---
reset_db; rq om-a 2 open om-b; bead om-b 2 in_progress "" '"assignee": "hermes"'; bead om-x 1 open
chain_check "nothing ready on the chain: the normal pick, and it says why" "" \
  'om-b is in_progress, claimed by hermes (being worked, or its PR waits for review)' \
  'nothing on these chains is ready: picking as usual' 'taken first once its blockers are closed'
# a review fix of a blocker whose PR was rejected is part of the chain
bead om-f 2 open "" '"labels": ["review-fix"], "origin": "om-b"'; bead om-n 1 open "" '"origin": "om-b"'
chain_check "a blocker's open review fix is worked (not other issues discovered from it)" om-f \
  'next pick: om-f (a review fix of om-b; chain om-a -> om-b -> om-f)'
set_status om-f in_progress; chain_check "a claimed review fix waits like its ticket" "" 'picking as usual'
# several blockers: priority then id; one claimed elsewhere is skipped
reset_db; rq om-a 2 open "om-m om-k om-z"; bead om-m 2 open; bead om-k 2 open; bead om-z 1 in_progress
chain_check "several blockers in priority then id order, a claimed one skipped" om-k
# several requeued issues: a finishable one first; else every chain is looked at
reset_db; rq om-a 2 open om-b; bead om-b 2 closed; rq om-d 1 open om-e; bead om-e 2 open
chain_check "an issue that can be finished comes before another chain's blocker" om-a '2 requeued issue(s) still to be finished: om-d om-a'
reset_db; rq om-a 1 open om-b; bead om-b 2 in_progress; rq om-d 2 open om-e; bead om-e 2 open
chain_check "a waiting chain does not hide a ready one" om-e
reset_db; rq om-a 2 open om-b; bead om-b 2 blocked
chain_check "a blocker marked blocked is named for the human" "" 'om-b is blocked: needs a human (bd show om-b)'
# --- cycles and look-alikes ---
reset_db; rq om-a 1 open om-b; bead om-b 2 open om-a; rq om-d 2 open om-e; bead om-e 2 open
chain_check "a cycle is reported and skipped; other chains go on" om-e 'dependency cycle om-a -> om-b -> om-a: needs a human'
reset_db; bead om-a 1 open "" '"notes": "REQUEUED: blocked by om-b: no edge was ever added"'
bead om-b 2 open om-c '"notes": "see REQUEUED: blocked by in the docs"'; bead om-c 2 open
chain_check "a note without an edge, or a mention in prose, is not a requeue" ""
reset_db; rq om-a 2 open om-b
STUB_LIST_FAIL=1 chain_check "a bd failure says so and falls back" "" 'could not read the requeue chain' 'picking as usual'

# --- across launches: the chain is remembered in beads (owner's requirement: get A done) ---
reset_db; bead om-a 2 open om-b; bead om-b 2 open; bead om-x 1 open; agent_run 1 om-a RUN_REQUEUED
hrun 1
grep -q 'bd update om-a --append-notes REQUEUED: blocked by om-b' "$STUB_LOG" && say "$out" | grep -q 'REQUEUE CHAIN: om-a had no REQUEUED note; added it' \
  && ok "requeue: a missing note is added, so later launches remember" || bad "requeue: note added" "$(say "$out" | grep REQUEUE)"
say "$out" | grep -q 'REQUEUE CHAIN: om-a is open again; it is taken first once om-b is closed' \
  && say "$out" | grep -q 'REQUEUE CHAIN: state at the end of this loop' && say "$out" | grep -q 'REQUEUE CHAIN: next pick: om-b' \
  && grep -q '^REQUEUE CHAIN: next pick: om-b' "$(first_log)" \
  && ok "requeue: the loop's end says what comes next, in the run log too" || bad "requeue: end state" "$(say "$out" | grep REQUEUE)"
agent_run 1 om-b NO_READY_WORK; hrun 1
prompt 1 | grep -q 'Work issue om-b ' && ok "requeue: a new launch starts with the blocker" || bad "requeue: next launch" "$(prompt 1)"
grep -q '^REQUEUE CHAIN: next pick: om-b' "$(first_log)" && grep -q 'REQUEUE CHAIN: next pick: om-b' "$W"/logs/run-*.timed.txt \
  && ok "requeue: the run log and the timed log explain the pick" || bad "requeue: pick log" "$(head -8 "$(first_log)")"
set_status om-b closed; agent_run 1 om-a NO_READY_WORK; hrun 1
prompt 1 | grep -q 'Work issue om-a ' && ok "requeue: once the blocker is closed, a new launch takes the requeued issue first" \
  || bad "requeue: A next" "$(prompt 1) $(say "$out" | grep REQUEUE)"
# the loop itself falls back to the agent's own pick when the chain is not ready
reset_db; bead om-a 2 open om-b; bead om-b 2 in_progress; bead om-x 1 open; agent_run 1 om-a RUN_REQUEUED
hrun 2
[ "$(chats)" = 2 ] && prompt 2 | grep -q 'Work issue om-x ' && say "$out" | grep -q 'nothing on these chains is ready' \
  && ok "requeue: the loop falls back to the normal pick and says why" || bad "requeue: loop fallback" "$(prompt 2) $(say "$out" | grep REQUEUE)"
# a cycle synced in after the requeue (STUB_CYCLE_AT_PULL) is reported; the loop goes on
reset_db; bead om-a 2 open om-b; bead om-b 2 open; agent_run 1 om-a RUN_REQUEUED; agent_run 2 om-x NO_READY_WORK
STUB_CYCLE_AT_PULL=3 hrun 2
[ "$(chats)" = 2 ] && say "$out" | grep -q 'dependency cycle om-a -> om-b -> om-a: needs a human' && ! prompt 2 | grep -q 'Work issue' \
  && ok "requeue: a cycle found at the pick is reported, not worked" || bad "requeue: loop cycle" "rc=$rc chats=$(chats) $(say "$out" | grep REQUEUE)"

# --- the loop counts these files as its own code (bead eyx), and the workflow text says what to do ---
loaded=$(bash -c '. "$1/lib/code_stamp.sh"; hh_loaded_files "$1"' _ "$H")
say "$loaded" | grep -qx 'sourced lib/requeue.sh' && say "$loaded" | grep -qx 'run lib/requeue.py' \
  && ok "requeue: the new files are part of the loaded code" || bad "requeue: loaded files" "$loaded"
for doc in AGENTS.md templates/AGENTS_WORKFLOW.md; do
  missing=""
  for want in 'RUN_REQUEUED' 'RUN_BLOCKED' 'bd dep add <id> <blocker>' 'bd unclaim <id>' 'REQUEUED: blocked by <blocker>' 'Work issue <id>'; do
    grep -qF -- "$want" "$(workflow_doc "$doc")" || missing="$missing [$want]"
  done
  [ -z "$missing" ] && ok "requeue: $doc describes the requeue steps" || bad "requeue: $doc" "missing$missing"
  # review of PR #47: bd refuses `dep add` over another edge type (discovered-from, related)
  grep -qF 'already exists with type' "$(workflow_doc "$doc")" && grep -qF 'bd dep remove <id> <blocker>' "$(workflow_doc "$doc")" \
    && ok "requeue: $doc replaces an edge of another type" || bad "requeue: $doc edge type" "missing"
  # review of PR #47: the next run shares the clone, so nothing may stay uncommitted
  grep -qF 'git add -A && git commit -m "wip(<id>): <summary>"' "$(workflow_doc "$doc")" \
    && [ "$(grep -cF 'git status --porcelain' "$(workflow_doc "$doc")")" -ge 3 ] \
    && grep -qF 'commit and push anything uncommitted to `bd/<T>`' "$(workflow_doc "$doc")" \
    && grep -qF 'git log origin/main..bd/<id>' "$(workflow_doc "$doc")" && [ "$(grep -cF 'git switch --no-track -c bd/<id> origin/main' "$(workflow_doc "$doc")")" -ge 2 ] \
    && grep -qF 'WIP: bd/<T>' "$(workflow_doc "$doc")" \
    && ok "requeue: $doc leaves a clean clone, review-fix too" || bad "requeue: $doc clean clone" "missing"
done

# --- review of PR #47: no push from a branch the workflow creates may reach main, even with
# push.default=upstream (a branch tracking origin/main pushes to main). Runs the documented commands.
G() { GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 git -c user.name=t -c user.email=t@example.invalid \
      -c core.hooksPath=/dev/null -c init.templateDir= -c push.default=upstream "$@" >/dev/null 2>&1; }
oid() { git -C "$tmp/o.git" rev-parse -q --verify "$1" 2>/dev/null; }
for doc in AGENTS.md templates/AGENTS_WORKFLOW.md; do
  make=$(grep -oF -m 1 'git switch --no-track -c bd/<id> origin/main' "$(workflow_doc "$doc")" | head -n 1)
  push=$(grep -oF -m 1 'git push -u origin bd/<id>:refs/heads/bd/<id>' "$(workflow_doc "$doc")" | head -n 1)
  rm -rf "$tmp/o.git" "$tmp/c"; G init -q --bare -b main "$tmp/o.git"; G clone -q "$tmp/o.git" "$tmp/c"
  echo a > "$tmp/c/a"; G -C "$tmp/c" add a; G -C "$tmp/c" commit -q -m a; G -C "$tmp/c" push -q origin HEAD:main
  before=$(oid main); done_ok=0
  if [ -n "$make" ] && [ -n "$push" ]; then
    make=${make//<id>/om-a}; push=${push//<id>/om-a}
    # shellcheck disable=SC2086  # the documented command, split into its arguments
    G -C "$tmp/c" ${make#git } && echo b > "$tmp/c/b" && G -C "$tmp/c" add b && G -C "$tmp/c" commit -q -m b \
      && G -C "$tmp/c" ${push#git } && echo c > "$tmp/c/c" && G -C "$tmp/c" add c && G -C "$tmp/c" commit -q -m c \
      && G -C "$tmp/c" push -q origin bd/om-a && G -C "$tmp/c" push -q && done_ok=1
  fi
  [ $done_ok = 1 ] && [ -n "$before" ] && [ "$(oid main)" = "$before" ] \
    && [ "$(oid bd/om-a)" = "$(git -C "$tmp/c" rev-parse HEAD)" ] \
    && ok "requeue: $doc: the documented branch and pushes never reach main" \
    || bad "requeue: $doc push safety" "make='$make' push='$push' ok=$done_ok main=$before->$(oid main)"
  ! grep -qE 'git checkout -b bd/|push the branch|, push it,' "$(workflow_doc "$doc")" \
    && ok "requeue: $doc leaves no unspecified branch or push step" || bad "requeue: $doc vague push" "$(grep -nE 'git checkout -b bd/|push the branch|, push it,' "$(workflow_doc "$doc")")"
done
wrapup=$(sed -n '/^wrapup_prompt()/,/^}/p' "$ROOT/bin/hermes-run")
say "$wrapup" | grep -qF 'git push origin <branch>:refs/heads/<branch>' && say "$wrapup" | grep -qF 'review-fix' \
  && say "$wrapup" | grep -qF 'bd/<T>' && say "$wrapup" | grep -qF 'bd/$id' \
  && ok "requeue: the wrap-up prompt names the right branch, review-fix too, and its destination" || bad "requeue: wrap-up push" "$wrapup"
# --- review nits of PR #47 (hermes-harness-paf), in both workflow copies ---
for doc in AGENTS.md templates/AGENTS_WORKFLOW.md; do
  loose=$(grep -nE 'git push[^`]*origin bd/<(T|id)>' "$(workflow_doc "$doc")" | grep -v ':refs/heads/bd/')
  [ -z "$loose" ] && [ "$(grep -cF 'git push origin bd/<T>:refs/heads/bd/<T>' "$(workflow_doc "$doc")")" -ge 3 ] \
    && grep -qF 'git push --force-with-lease origin bd/<T>:refs/heads/bd/<T>' "$(workflow_doc "$doc")" \
    && ok "workflow: $doc: every bd push names its destination" || bad "workflow: $doc push destinations" "$loose"
  grep -qF 'git switch bd/<id>' "$(workflow_doc "$doc")" && grep -qF 'git pull --ff-only origin bd/<id>' "$(workflow_doc "$doc")" \
    && ! grep -q 'checkout -B bd/' "$(workflow_doc "$doc")" && [ "$(grep -cF 'do not commit, reset or push' "$(workflow_doc "$doc")")" -ge 2 ] \
    && ok "workflow: $doc: a branch already in the clone is continued, not recreated" || bad "workflow: $doc local branch" "missing"
  grep -qF 'do not apply to these runs' "$(workflow_doc "$doc")" \
    && ok "workflow: $doc: the interactive git steps do not apply to unattended runs" || bad "workflow: $doc unattended" "missing"
done

# --- review of PR #47: the run prompt must refresh the clone from whatever state the last run left it
# in (no branch after an empty requeue, a new untracked branch, a pushed bd branch), where
# `git pull` fails or keeps an old AGENTS.md. Runs the command the prompt gives.
reset_db; bead om-a 2 open om-b; bead om-b 2 open; agent_run 1 om-a RUN_REQUEUED; agent_run 2 om-b NO_READY_WORK
hrun 2
refresh='git fetch origin && git checkout --detach origin/main'
[ "$(prompt 1 | grep -cF "$refresh")" = 1 ] && [ "$(prompt 2 | grep -cF "$refresh")" = 1 ] \
  && ! grep -q '^PROMPT: .*git pull' "$STUB_LOG" \
  && ok "run prompt: the normal and the chain prompt refresh the clone from origin/main" || bad "run prompt: refresh" "$(prompt 1)"
cmd=$(prompt 1 | grep -oF -m 1 "$refresh" | head -n 1)
rm -rf "$tmp/o.git" "$tmp/c" "$tmp/other"
G init -q --bare -b main "$tmp/o.git"; G clone -q "$tmp/o.git" "$tmp/c"; echo v1 > "$tmp/c/AGENTS.md"
G -C "$tmp/c" add -A; G -C "$tmp/c" commit -q -m v1; G -C "$tmp/c" push -q origin HEAD:main; G clone -q "$tmp/o.git" "$tmp/other"
newer() { echo "$1" > "$tmp/other/AGENTS.md"; G -C "$tmp/other" commit -q -a -m "$1"; G -C "$tmp/other" push -q origin HEAD:main; }
refreshes() { # <label> <version> : the command works here and AGENTS.md is origin/main's
  local part ran=1
  [ -n "$cmd" ] || ran=0
  # shellcheck disable=SC2086  # each documented command, split into its arguments
  while [ $ran = 1 ] && IFS= read -r part; do G -C "$tmp/c" ${part#git } || ran=0; done <<EOF
${cmd// && /
}
EOF
  [ $ran = 1 ] && [ "$(cat "$tmp/c/AGENTS.md")" = "$2" ] && ok "run prompt: refresh works $1" \
    || bad "run prompt: refresh $1" "ran=$ran AGENTS=$(cat "$tmp/c/AGENTS.md") cmd='$cmd'"
}
G -C "$tmp/c" checkout -q --detach; newer v2; refreshes "with no branch checked out" v2
G -C "$tmp/c" switch -q --no-track -c bd/om-x; newer v3; refreshes "on a new untracked branch" v3
G -C "$tmp/c" switch -q --no-track -c bd/om-y; G -C "$tmp/c" push -q -u origin bd/om-y:refs/heads/bd/om-y
newer v4; refreshes "on a pushed bd branch" v4
echo mine > "$tmp/c/AGENTS.md"; newer v5
G -C "$tmp/c" fetch -q origin; ! G -C "$tmp/c" checkout --detach origin/main && [ "$(cat "$tmp/c/AGENTS.md")" = mine ] \
  && prompt 1 | grep -qF 'never delete uncommitted work' \
  && ok "run prompt: uncommitted changes are kept, and the prompt says never to delete them" \
  || bad "run prompt: dirty clone" "$(cat "$tmp/c/AGENTS.md")"
# jrn: the prompt says where leftover changes go, not only what not to do with them. Both prompts
# share PROMPT_HEAD, so the run's real prompt and the source are checked.
prompt 1 | grep -qF 'commit it as WIP on the branch it is on' \
  && prompt 1 | grep -qF 'never delete uncommitted work' && ! prompt 1 | grep -qF 'keep them and go on' \
  && ok "run prompt: leftover changes are committed as WIP on their own branch, never carried" \
  || bad "run prompt: leftover changes clause" "$(prompt 1)"
grep -n 'PROMPT_HEAD=' "$ROOT/bin/hermes-run" | grep -q . && ! grep -qF 'keep them and go on' "$ROOT/bin/hermes-run" \
  && ok "run prompt: the old 'keep them and go on' clause is gone from bin/hermes-run" \
  || bad "run prompt: old clause still in bin/hermes-run"

# --- review-fix start (owner's decision on PR #47): get onto the PR branch without ever dropping a
# commit. Runs the documented command from every state the shared clone can hold the branch in.
start='git fetch origin && git switch bd/<T> && git pull --ff-only origin bd/<T>'
for doc in AGENTS.md templates/AGENTS_WORKFLOW.md; do
  cmd=$(grep -oF -m 1 "$start" "$(workflow_doc "$doc")" | head -n 1); cmd=${cmd//<T>/om-t}
  rm -rf "$tmp/o.git" "$tmp/c" "$tmp/pr"
  G init -q --bare -b main "$tmp/o.git"; G clone -q "$tmp/o.git" "$tmp/pr"; echo a > "$tmp/pr/a"
  G -C "$tmp/pr" add -A; G -C "$tmp/pr" commit -q -m a; G -C "$tmp/pr" push -q origin HEAD:main
  G -C "$tmp/pr" switch -q -c bd/om-t
  pushed() { echo "$1" > "$tmp/pr/f"; G -C "$tmp/pr" add f; G -C "$tmp/pr" commit -q -m "$1"; G -C "$tmp/pr" push -q origin bd/om-t:refs/heads/bd/om-t; }
  pushed pr1; G clone -q "$tmp/o.git" "$tmp/c"
  run_start() { # the documented command; fails when any part fails
    local part
    [ -n "$cmd" ] || return 1
    G -C "$tmp/c" checkout -q --detach
    while IFS= read -r part; do
      # shellcheck disable=SC2086  # each documented command, split into its arguments
      G -C "$tmp/c" ${part#git } || return 1
    done <<EOF
${cmd// && /
}
EOF
  }
  at() { git -C "$tmp/c" log -1 --format=%s bd/om-t 2>/dev/null; }
  states=""
  run_start && [ "$(at)" = pr1 ] || states="$states missing-branch($(at))"
  pushed pr2; run_start && [ "$(at)" = pr2 ] || states="$states behind($(at))"
  echo mine > "$tmp/c/g"; G -C "$tmp/c" add g; G -C "$tmp/c" commit -q -m unpushed
  run_start && [ "$(at)" = unpushed ] || states="$states ahead($(at))"
  pushed pr3; ! run_start && [ "$(at)" = unpushed ] || states="$states diverged($(at))"
  [ -z "$states" ] && ok "workflow: $doc: the review-fix start creates, updates and never drops commits" \
    || bad "workflow: $doc review-fix start" "cmd='$cmd' wrong:$states"
done
unset -f pushed run_start at

echo "passed=$pass failed=$fail"; [ "$fail" -eq 0 ]

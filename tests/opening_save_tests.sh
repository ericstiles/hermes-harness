#!/usr/bin/env bash
# Bead hermes-harness-omd: the opening never starts a new bead on another bead's leftovers. This runs the REAL
# opening script (lib/opening.sh) in a throwaway git clone with a stub bd; no network, no docker.
# Self-contained: `bash tests/opening_save_tests.sh`; tests/run_tests.sh runs it as a child.
set -uo pipefail
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd); ROOT=$(cd "$HERE/.." && pwd)
pass=0; fail=0
ok()  { pass=$((pass+1)); echo "ok   - $1"; }
bad() { fail=$((fail+1)); echo "FAIL - $1 (got: ${2:-})"; }
tmp=$(mktemp -d "${TMPDIR:-/tmp}/hermes-harness-test.XXXXXX"); trap 'rm -rf "$tmp"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
mkdir -p "$tmp/bin"; printf '#!/bin/sh\necho "stub bd $*"\nexit 0\n' > "$tmp/bin/bd"; chmod +x "$tmp/bin/bd"; export PATH="$tmp/bin:$PATH"
# shellcheck source=../lib/opening.sh
. "$ROOT/lib/opening.sh"
SCRIPT=$(hh_opening_script)

fresh() { # a bare origin with main, and a clone of it in $tmp/w
  rm -rf "$tmp/o.git" "$tmp/w" "$tmp/seed"
  git init -q --bare -b main "$tmp/o.git"
  git clone -q "$tmp/o.git" "$tmp/seed" 2>/dev/null; echo base > "$tmp/seed/f"
  git -C "$tmp/seed" add f; git -C "$tmp/seed" commit -q -m base; git -C "$tmp/seed" push -q origin HEAD:main
  git clone -q "$tmp/o.git" "$tmp/w"
}
open_new() { (cd "$tmp/w" && bash -c "$SCRIPT" opening om-new 2>&1); }
branch() { git -C "$tmp/w" rev-parse --abbrev-ref HEAD; }

# --- on bd/om-old with uncommitted changes: saved on bd/om-old and pushed; the new branch is clean ---
fresh; git -C "$tmp/w" switch -q -c bd/om-old; echo wip > "$tmp/w/old.txt"; echo edit >> "$tmp/w/f"
out=$(open_new); rc=$?
[ "$rc" = 0 ] && [ "$(branch)" = bd/om-new ] && [ -z "$(git -C "$tmp/w" status --porcelain)" ] \
  && ok "dirty on another bead's branch: ends on bd/om-new with a clean tree" || bad "dirty: state" "rc=$rc $(branch) $out"
git -C "$tmp/o.git" show bd/om-old:old.txt 2>/dev/null | grep -q wip && git -C "$tmp/o.git" log -1 --format=%s bd/om-old | grep -q '^wip(om-old)' \
  && ok "dirty: the old work is committed as wip(om-old) and pushed to origin" || bad "dirty: old work" "$(git -C "$tmp/o.git" log --oneline bd/om-old 2>&1)"
[ "$(git -C "$tmp/w" rev-parse HEAD)" = "$(git -C "$tmp/w" rev-parse origin/main)" ] && [ ! -e "$tmp/w/old.txt" ] \
  && ok "dirty: bd/om-new is origin/main, the old work is not mixed in" || bad "dirty: mixed in" "$out"
echo "$out" | grep -q '^OPENING_SAVED=committed on bd/om-old' && ok "dirty: OPENING_SAVED says what was saved" || bad "dirty: OPENING_SAVED" "$out"

# --- the old work cannot be pushed: the opening stops at the named step and makes no new branch ---
fresh; git -C "$tmp/w" switch -q -c bd/om-old; echo wip > "$tmp/w/old.txt"; git -C "$tmp/w" remote set-url --push origin "$tmp/nowhere.git"
out=$(open_new); rc=$?
[ "$rc" = 15 ] && echo "$out" | grep -q '^OPENING_STEP=save' && [ "$(branch)" = bd/om-old ] \
  && ok "save failure: exit 15, OPENING_STEP=save, still on bd/om-old (nothing mixed in)" || bad "save failure" "rc=$rc $(branch) $out"

# --- dirty on main or detached: stashed, not committed ---
fresh; echo edit >> "$tmp/w/f"
out=$(open_new); rc=$?
[ "$rc" = 0 ] && [ "$(branch)" = bd/om-new ] && [ -n "$(git -C "$tmp/w" stash list)" ] && [ -z "$(git -C "$tmp/w" status --porcelain)" ] \
  && ok "dirty on main: stashed, and bd/om-new is clean" || bad "dirty main" "rc=$rc $(branch) $out"

# --- dirty on a detached HEAD (the prompt's `git checkout --detach origin/main`): stashed too, not committed ---
fresh; git -C "$tmp/w" checkout -q --detach origin/main; echo edit >> "$tmp/w/f"
out=$(open_new); rc=$?
[ "$rc" = 0 ] && [ "$(branch)" = bd/om-new ] && [ -n "$(git -C "$tmp/w" stash list)" ] && [ -z "$(git -C "$tmp/w" status --porcelain)" ] \
  && echo "$out" | grep -q '^OPENING_SAVED=stashed from HEAD' \
  && ok "dirty on a detached HEAD: stashed (not committed), and bd/om-new is clean" || bad "dirty detached" "rc=$rc $(branch) $out"

# --- clean on another bead's branch: no save, the new branch still comes from origin/main ---
fresh; git -C "$tmp/w" switch -q -c bd/om-old; echo more > "$tmp/w/x"; git -C "$tmp/w" add x; git -C "$tmp/w" commit -q -m local
out=$(open_new); rc=$?
echo "$out" | grep -q OPENING_SAVED && bad "clean: nothing to save" "$out" || ok "clean on another branch: nothing is saved"
[ "$rc" = 0 ] && [ "$(git -C "$tmp/w" rev-parse HEAD)" = "$(git -C "$tmp/w" rev-parse origin/main)" ] \
  && ok "clean: the new branch starts at origin/main, not at the old branch's commits" || bad "clean: base" "rc=$rc $out"

# --- a resume: dirty on bd/om-new itself is that bead's own work and is left alone ---
fresh; git -C "$tmp/w" switch -q -c bd/om-new; echo mine > "$tmp/w/mine.txt"
out=$(open_new); rc=$?
[ "$rc" = 0 ] && [ -e "$tmp/w/mine.txt" ] && ! echo "$out" | grep -q OPENING_SAVED \
  && ok "resume: uncommitted work on the bead's own branch is kept, not saved away" || bad "resume" "rc=$rc $out"

echo "passed=$pass failed=$fail"; [ "$fail" -eq 0 ]

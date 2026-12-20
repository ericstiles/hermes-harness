#!/usr/bin/env bash
# Sourced by tests/run_tests.sh (uses ok/bad/eq/say, $tmp $ROOT $BIN). Bead hermes-harness-5z7:
# bin/hermes-file-limit enforces a ratcheting line limit on the files a repo opts in with a
# "## File limit" section in AGENTS_LOCAL.md. New file: at most 200 lines. Existing file: at most
# max(base * 1.10, base + 15) lines, base = its size at origin/main, never above 300 (a file already at
# or over 300 may not grow). Only files the branch adds, changes or renames are checked.
FL="$tmp/filelimit"; mkdir -p "$FL"
G() { git -c user.name=t -c user.email=t@example.invalid -c init.defaultBranch=main -c core.hooksPath=/dev/null \
  -c commit.gpgsign=false -c core.excludesFile=/dev/null "$@"; }
lines() { awk -v n="$1" 'BEGIN { for (i = 1; i <= n; i++) print "line " i }'; } # <n> lines on stdout
fl_repo() { # <name> [globs...]: a repo whose main is origin/main, opted in with the globs (default src/**/*.py)
  local d="$FL/$1"; shift
  rm -rf "$d"; mkdir -p "$d/src"; G init -q "$d"
  { echo "# Rules"; echo; echo "## File limit"; echo; echo '```'; if [ $# -gt 0 ]; then printf '%s\n' "$@"; else echo 'src/**/*.py'; fi; echo '```'; } > "$d/AGENTS_LOCAL.md"
  echo "$d"
}
fl_base() { G -C "$1" add -A && G -C "$1" commit -q -m base && G -C "$1" update-ref refs/remotes/origin/main HEAD && G -C "$1" switch -q -c work; }
fl_commit() { G -C "$1" add -A && G -C "$1" commit -q -m work; }
fl_run() { (cd "$1" && "$BIN/hermes-file-limit" 2>&1); }

# --- a new file: 200 passes, 201 fails with the exact limit in the message ---
d=$(fl_repo new); fl_base "$d"
lines 200 > "$d/src/a.py"; fl_commit "$d"; out=$(fl_run "$d"); rc=$?
[ $rc -eq 0 ] && [ -z "$out" ] && ok "file limit: a new file of 200 lines passes" || bad "file limit: new 200" "$rc $out"
lines 201 > "$d/src/a.py"; fl_commit "$d"; out=$(fl_run "$d"); rc=$?
[ $rc -eq 1 ] && say "$out" | grep -qx 'src/a.py: 201 lines, max allowed 200 (new file)' \
  && ok "file limit: a new file of 201 lines fails, naming the maximum" || bad "file limit: new 201" "$rc $out"

# --- an existing file: base * 1.10, or base + 15 for a small one ---
d=$(fl_repo grow); lines 200 > "$d/src/m.py"; lines 50 > "$d/src/s.py"; fl_base "$d"
lines 220 > "$d/src/m.py"; fl_commit "$d"; out=$(fl_run "$d"); rc=$?
[ $rc -eq 0 ] && ok "file limit: a 200-line file may grow to 220 (base + 10%)" || bad "file limit: grow to max" "$rc $out"
lines 221 > "$d/src/m.py"; fl_commit "$d"; out=$(fl_run "$d"); rc=$?
[ $rc -eq 1 ] && say "$out" | grep -qx 'src/m.py: 221 lines, max allowed 220 (base 200 + 10%)' \
  && ok "file limit: one line over fails with the exact maximum" || bad "file limit: grow over" "$rc $out"
d=$(fl_repo floor); lines 50 > "$d/src/s.py"; fl_base "$d"
lines 65 > "$d/src/s.py"; fl_commit "$d"; out=$(fl_run "$d"); rc=$?
[ $rc -eq 0 ] && ok "file limit: a 50-line file may grow to 65 (the +15 floor beats 10%)" || bad "file limit: floor ok" "$rc $out"
lines 66 > "$d/src/s.py"; fl_commit "$d"; out=$(fl_run "$d"); rc=$?
[ $rc -eq 1 ] && say "$out" | grep -qx 'src/s.py: 66 lines, max allowed 65 (base 50 + 15)' \
  && ok "file limit: 66 lines fails and the message names the +15 floor" || bad "file limit: floor over" "$rc $out"

# --- the hard cap of 300 ---
d=$(fl_repo cap); lines 280 > "$d/src/c.py"; fl_base "$d"
lines 300 > "$d/src/c.py"; fl_commit "$d"; out=$(fl_run "$d"); rc=$?
[ $rc -eq 0 ] && ok "file limit: a file may reach exactly 300 lines" || bad "file limit: cap ok" "$rc $out"
lines 301 > "$d/src/c.py"; fl_commit "$d"; out=$(fl_run "$d"); rc=$?
[ $rc -eq 1 ] && say "$out" | grep -qx 'src/c.py: 301 lines, max allowed 300 (hard cap)' \
  && ok "file limit: past 300 fails even where 10% would allow more" || bad "file limit: cap over" "$rc $out"
d=$(fl_repo legacy); lines 400 > "$d/src/big.py"; lines 40 > "$d/src/ok.py"; fl_base "$d"
lines 399 > "$d/src/big.py"; echo "# edit" >> "$d/src/ok.py"; fl_commit "$d"; out=$(fl_run "$d"); rc=$?
[ $rc -eq 0 ] && ok "file limit: a file already over 300 may shrink" || bad "file limit: legacy shrink" "$rc $out"
lines 401 > "$d/src/big.py"; fl_commit "$d"; out=$(fl_run "$d"); rc=$?
[ $rc -eq 1 ] && say "$out" | grep -qx 'src/big.py: 401 lines, max allowed 400 (already over 300: no growth)' \
  && ok "file limit: a file already over 300 may not grow" || bad "file limit: legacy grow" "$rc $out"

# --- only changed files are checked, and only those the globs name ---
d=$(fl_repo scope); lines 500 > "$d/src/untouched.py"; lines 10 > "$d/src/t.py"; fl_base "$d"
lines 500 > "$d/docs.txt"; echo "# edit" >> "$d/src/t.py"; fl_commit "$d"; out=$(fl_run "$d"); rc=$?
[ $rc -eq 0 ] && ok "file limit: an unchanged big file and a file outside the globs are not checked" || bad "file limit: scope" "$rc $out"

# --- renames use the old file's size; the pieces of a split are new files ---
d=$(fl_repo rename); lines 200 > "$d/src/old.py"; fl_base "$d"
G -C "$d" mv src/old.py src/new.py; echo "# edit" >> "$d/src/new.py"; fl_commit "$d"; out=$(fl_run "$d"); rc=$?
[ $rc -eq 0 ] && ok "file limit: a renamed file is measured against the old file's size" || bad "file limit: rename" "$rc $out"
d=$(fl_repo split); lines 400 > "$d/src/big.py"; fl_base "$d"
lines 190 > "$d/src/part1.py"; lines 150 > "$d/src/part2.py"; G -C "$d" rm -q src/big.py; fl_commit "$d"; out=$(fl_run "$d"); rc=$?
[ $rc -eq 0 ] && ok "file limit: the pieces of a split, each under 200, pass" || bad "file limit: split ok" "$rc $out"
lines 205 > "$d/src/part1.py"; fl_commit "$d"; out=$(fl_run "$d"); rc=$?
[ $rc -eq 1 ] && say "$out" | grep -qx 'src/part1.py: 205 lines, max allowed 200 (new file)' \
  && ok "file limit: a split piece over 200 fails as a new file" || bad "file limit: split over" "$rc $out"

# --- skipped: no history, no section, a placeholder ---
d=$(fl_repo nohist); lines 500 > "$d/src/a.py"; G -C "$d" add -A; G -C "$d" commit -q -m one; out=$(fl_run "$d"); rc=$?
[ $rc -eq 0 ] && say "$out" | grep -q '^hermes-file-limit: skipped' \
  && ok "file limit: without origin/main it skips with a message and exits 0" || bad "file limit: no history" "$rc $out"
d=$(fl_repo nosec); printf '# Rules\n\n## Quality gate\n\n```\nmake\n```\n' > "$d/AGENTS_LOCAL.md"; fl_base "$d"
lines 900 > "$d/src/a.py"; fl_commit "$d"; out=$(fl_run "$d"); rc=$?
[ $rc -eq 0 ] && [ -z "$out" ] && ok "file limit: a repo without a File limit section is skipped silently" || bad "file limit: no section" "$rc $out"
d=$(fl_repo ph '<e.g. src/**/*.py>'); fl_base "$d"
lines 900 > "$d/src/a.py"; fl_commit "$d"; out=$(fl_run "$d"); rc=$?
[ $rc -eq 0 ] && [ -z "$out" ] && ok "file limit: the template placeholder means not configured" || bad "file limit: placeholder" "$rc $out"
d=$(fl_repo noreps); lines 900 > "$d/src/a.py"; fl_base "$d"; out=$(cd "$d" && "$BIN/hermes-file-limit" 2>&1); rc=$?
[ $rc -eq 0 ] && [ -z "$out" ] && ok "file limit: a branch with no change passes" || bad "file limit: no change" "$rc $out"

# --- it runs from stdin too (hermes-run feeds it to the sandbox: bash -s) ---
d=$(fl_repo stdin); fl_base "$d"; lines 250 > "$d/src/a.py"; fl_commit "$d"
out=$(cd "$d" && bash -s < "$BIN/hermes-file-limit" 2>&1); rc=$?
[ $rc -eq 1 ] && say "$out" | grep -q 'src/a.py: 250 lines, max allowed 200' \
  && ok "file limit: the script works when piped to bash -s" || bad "file limit: stdin" "$rc $out"

# --- a git diff that fails is reported, not read as "no violations" (bead a6l) ---
mkdir -p "$FL/gitfail"
printf '#!/bin/sh\nreal=%s\n[ "$1" = diff ] && { echo "fatal: simulated diff failure" >&2; exit 128; }\nexec "$real" "$@"\n' "$(command -v git)" > "$FL/gitfail/git"
chmod +x "$FL/gitfail/git"
d=$(fl_repo difffail); fl_base "$d"; lines 900 > "$d/src/a.py"; fl_commit "$d"
out=$(cd "$d" && PATH="$FL/gitfail:$PATH" "$BIN/hermes-file-limit" 2>&1); rc=$?
[ $rc -eq 2 ] && say "$out" | grep -q '^hermes-file-limit: git diff failed' \
  && ok "file limit: a failing git diff exits 2 with a message, never a silent pass" || bad "file limit: diff failure" "$rc $out"

#!/usr/bin/env bash
# Bead hermes-harness-ztu: bin/hermes-copy-prompt puts the orchestrator prompt on the clipboard.
# Self-contained: `bash tests/copy_prompt_tests.sh`; tests/run_tests.sh runs it as a child.
set -uo pipefail
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd); BIN="$HERE/../bin"
ok() { echo "ok   $*"; }; bad() { echo "FAIL $*"; }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
mkdir -p "$T/stub" "$T/empty"
printf '#!/bin/sh\ncat > "%s/clip"\n' "$T" > "$T/stub/pbcopy"; chmod +x "$T/stub/pbcopy"
# a PATH with the basics but no clipboard tool
for c in bash cat dirname wc tr basename; do ln -s "$(command -v $c)" "$T/empty/$c"; done

out=$("$BIN/hermes-copy-prompt" --help 2>&1); rc=$?
[ $rc -eq 0 ] && echo "$out" | grep -q 'Usage: hermes-copy-prompt' && ok "copy-prompt: --help explains and exits 0" || bad "copy-prompt: --help" "$rc $out"
out=$("$BIN/hermes-copy-prompt" -h 2>&1); rc=$?
[ $rc -eq 0 ] && echo "$out" | grep -q 'ORCHESTRATOR_PROMPT.md' && ok "copy-prompt: -h names the prompt file" || bad "copy-prompt: -h" "$rc $out"
out=$("$BIN/hermes-copy-prompt" --nope 2>&1); rc=$?
[ $rc -eq 2 ] && ok "copy-prompt: an unknown argument exits 2" || bad "copy-prompt: bad arg" "$rc $out"

out=$(cd / && PATH="$T/stub:$PATH" "$BIN/hermes-copy-prompt" 2>&1); rc=$?
[ $rc -eq 0 ] && cmp -s "$T/clip" "$HERE/../orchestrator_prompt/ORCHESTRATOR_PROMPT.md" \
  && ok "copy-prompt: the clipboard gets the whole prompt, from any directory" || bad "copy-prompt: copy" "$rc $out"

out=$(PATH="$T/empty" "$BIN/hermes-copy-prompt" 2>&1); rc=$?
[ $rc -eq 1 ] && echo "$out" | grep -q 'no clipboard tool' && ok "copy-prompt: no clipboard tool exits 1 with a message" || bad "copy-prompt: no tool" "$rc $out"

out=$(HERMES_ORCHESTRATOR_PROMPT="$T/missing.md" PATH="$T/stub:$PATH" "$BIN/hermes-copy-prompt" 2>&1); rc=$?
[ $rc -eq 1 ] && echo "$out" | grep -q 'cannot read' && ok "copy-prompt: a missing prompt file exits 1" || bad "copy-prompt: missing" "$rc $out"

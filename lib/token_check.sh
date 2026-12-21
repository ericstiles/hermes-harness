#!/usr/bin/env bash
# lib/token_check.sh — sourced by bin/hermes-run (bead hermes-harness-a0s): before the first bead is claimed,
# check that the sandbox has GitHub credentials. A missing token otherwise shows only at push time, after a
# whole bead of work. With terminal.backend docker the gateway issues the sandbox's `docker exec`, so only a
# command run through Hermes itself (the path a real run takes) shows the token a run gets; a manual
# `docker exec` or a probe from another shell does not. Needs WATCHDOG. bash 3.2 compatible.
# Never prints the token: the command prints its length and whether `gh auth status` passes.

# The one sandbox command: prints "TOKEN_CHECK len=<n> auth=ok|fail".
hh_token_check_command() {
  printf '%s' 'printf "TOKEN_CHECK len=%s auth=%s\n" "${#GH_TOKEN}" "$(gh auth status >/dev/null 2>&1 && echo ok || echo fail)"'
}

hh_token_check_prompt() {
  printf 'Run exactly this one terminal command, print its output line unchanged, then stop. Do nothing else: no bd, no git, no file changes, and never print the value of any variable.\n%s\n' "$(hh_token_check_command)"
}

# hh_token_check_run <outfile> <limit>: one short Hermes chat that runs the command. Status of Hermes.
hh_token_check_run() {
  local prompt; prompt=$(hh_token_check_prompt)
  # shellcheck disable=SC2086  # HERMES_ARGS is intentionally word-split
  python3 -u "$WATCHDOG" --limit "$2" --extend 0 --grace 2s --log /dev/null -- \
    hermes chat ${HERMES_ARGS:-} -q "$prompt" > "$1" 2>&1
}

# hh_token_check_result <outfile> -> ok | missing | unknown, then the reason on the next line.
# Only a line with digits counts, so the command text in Hermes' tool line (len=%s) never matches.
# unknown: no result line (model or Hermes failed); the real run's own classification covers that.
hh_token_check_result() {
  local line len auth
  line=$(tr -d '\r' < "$1" | grep -E 'TOKEN_CHECK len=[0-9]+ auth=(ok|fail)' | tail -n 1)
  [ -n "$line" ] || { printf 'unknown\nno TOKEN_CHECK line in the output\n'; return 0; }
  len=$(printf '%s\n' "$line" | sed -n 's/.*TOKEN_CHECK len=\([0-9]*\) auth=.*/\1/p')
  auth=$(printf '%s\n' "$line" | sed -n 's/.*auth=\([a-z]*\).*/\1/p')
  if [ "$len" = 0 ]; then printf 'missing\nGH_TOKEN is empty in the sandbox (len=0)\n'
  elif [ "$auth" != ok ]; then printf 'missing\ngh auth status fails in the sandbox (len=%s)\n' "$len"
  else printf 'ok\nlen=%s auth=ok\n' "$len"; fi
}

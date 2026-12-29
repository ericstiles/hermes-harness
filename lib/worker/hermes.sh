#!/usr/bin/env bash
# lib/worker/hermes.sh — the Hermes runtime (the default): `hermes chat` in the docker sandbox Hermes manages.
# See lib/worker.sh for the functions every runtime defines.

hh_rt_cap() { return 0; } # sandbox, sessions and token_check: all of them

hh_rt_config() { # model | provider | image -> Hermes' value; a missing one warns on stderr, never silent
  local key v
  case $1 in
    model) key=model.default ;;
    provider) key=model.provider ;;
    image) key=terminal.docker_image ;;
    *) return 1 ;;
  esac
  v=$(hermes config get "$key" 2>/dev/null | tail -n1)
  [ -n "$v" ] || echo "warning: 'hermes config get $key' returned nothing" >&2
  printf '%s' "$v"
}

# --pass-session-id: Hermes sees its session id and writes `Hermes-Session:` in the PR.
hh_rt_argv() { # <prompt> [session-id-to-resume]
  local -a extra=()
  read -ra extra <<< "${HERMES_ARGS:-}"
  HH_RT_ARGV=(hermes chat --pass-session-id)
  [ -z "${2:-}" ] || HH_RT_ARGV+=(--resume "$2")
  HH_RT_ARGV+=(${extra[@]+"${extra[@]}"} -q "$1")
}

hh_rt_workdir() { printf '/workspace/%s' "$NAME"; }

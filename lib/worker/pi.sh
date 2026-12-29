#!/usr/bin/env bash
# lib/worker/pi.sh — the pi runtime (tracer bullet, bead hermes-harness-n9t7): `pi -p` on this host.
# No docker sandbox, no session id or resume, no token check; model and provider come from HERMES_ARGS
# (e.g. HERMES_ARGS="--provider ollama --model qwen3-coder:latest"), pi's own settings otherwise.
# The agent works in its own clone under <logs>/workspace/<repo>, never in your checkout.
# See lib/worker.sh for the functions every runtime defines.

hh_rt_cap() { return 1; } # none of sandbox, sessions, token_check

hh_rt_config() { printf ''; } # nothing to read: hermes-run takes --model/--provider from HERMES_ARGS

hh_rt_argv() { # <prompt>
  local -a extra=()
  read -ra extra <<< "${HERMES_ARGS:-}"
  HH_RT_ARGV=(pi -p --no-session ${extra[@]+"${extra[@]}"} -- "$1")
}

hh_rt_workdir() { printf '%s/workspace/%s' "$LOG_DIR" "$NAME"; }

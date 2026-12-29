#!/usr/bin/env bash
# lib/worker.sh — sourced by bin/hermes-run (bead hermes-harness-n9t7): which agent does the work.
# HERMES_RUNTIME names a file lib/worker/<name>.sh (default hermes); hh_worker_load sources it. The
# loop never names an agent's command line itself: it asks the runtime. To add an agent, add one file
# that defines these functions (bash 3.2 compatible; nothing else in the harness needs to change):
#   hh_rt_cap <cap>             exit 0 if the runtime has the capability, else 1. Caps:
#                                 sandbox      the agent runs in a docker sandbox the harness resets, gates and saves from
#                                 sessions     it prints a session id, can be resumed, and can export its usage
#                                 token_check  the pre-claim "is GH_TOKEN usable" chat works (needs sandbox)
#   hh_rt_config <key>          print model | provider | image for the banner and RUN_MODEL (empty = unknown)
#   hh_rt_argv <prompt> [sid]   set the array HH_RT_ARGV to the command that runs one session (sid: resume it; only
#                                 given when the runtime has the sessions cap)
#   hh_rt_workdir               the directory the agent works in (a path inside the sandbox, or on this host)
# Extra command-line arguments for the agent come from HERMES_ARGS, whatever the runtime.

hh_worker_load() { # -> 0, or 2 with a message naming the runtimes that exist
  HH_RUNTIME=${HERMES_RUNTIME:-hermes}
  local dir="$HARNESS_HOME/lib/worker" avail
  if [[ ! $HH_RUNTIME =~ ^[a-z0-9_]+$ ]] || [ ! -f "$dir/$HH_RUNTIME.sh" ]; then
    avail=$(cd "$dir" && printf '%s ' *.sh); avail=${avail//.sh/}
    echo "HERMES_RUNTIME='${HERMES_RUNTIME:-}' is not a runtime; available: ${avail% }" >&2
    return 2
  fi
  # shellcheck source=/dev/null
  . "$dir/$HH_RUNTIME.sh"
}

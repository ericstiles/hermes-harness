#!/usr/bin/env bash
# lib/keep_awake.sh — sourced library: keep the host from idle-sleeping while hermes-run runs (bead 9vr).
#
#   . "$HARNESS_HOME/lib/keep_awake.sh"
#   hh_keep_awake <pid>      starts an inhibitor tied to <pid>, prints one KEEP_AWAKE= line
#
# Incident 2026-12-21: macOS idle-slept for 300 s during a model request, the 300 s turn lease could not
# be renewed and the run died ("Session turn lease could not be refreshed"). `caffeinate -i -w <pid>`
# blocks idle sleep until <pid> exits, on every exit path, with no cleanup. -i only: the display may
# sleep, nothing else (no -d/-s/-m/-t, no pmset). Elsewhere systemd-inhibit does the same. No inhibitor,
# or HERMES_KEEP_AWAKE=0, is never an error. HH_KEEP_AWAKE_TOOLS (tests) replaces the tool list.
# bash 3.2 compatible.

hh_keep_awake() { # <pid>
  local pid=$1 tool
  if [ "${HERMES_KEEP_AWAKE:-1}" = 0 ]; then echo "KEEP_AWAKE=off (HERMES_KEEP_AWAKE=0)"; return 0; fi
  for tool in ${HH_KEEP_AWAKE_TOOLS:-caffeinate systemd-inhibit}; do
    command -v "$tool" >/dev/null 2>&1 || continue
    case $tool in
      caffeinate)
        caffeinate -i -w "$pid" >/dev/null 2>&1 &
        echo "KEEP_AWAKE=caffeinate -i pid=$!"; return 0 ;;
      systemd-inhibit)
        systemd-inhibit --what=idle --who=hermes-run --why="hermes-run is working beads" \
          sh -c 'while kill -0 "$1" 2>/dev/null; do sleep 5; done' sh "$pid" >/dev/null 2>&1 &
        echo "KEEP_AWAKE=systemd-inhibit idle pid=$!"; return 0 ;;
    esac
  done
  echo "KEEP_AWAKE=none (no caffeinate or systemd-inhibit found; the host may idle-sleep mid-run)"
}

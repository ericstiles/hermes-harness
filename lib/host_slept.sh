#!/usr/bin/env bash
# lib/host_slept.sh — sourced (bead 1kn): was a run lost because the host went to sleep?
#
#   hh_host_slept <run log>   -> the sleep length in seconds, empty when it was not a sleep
#
# While the Mac sleeps Hermes cannot renew its session turn lease, so on wake it stops the turn:
# "Session turn lease could not be refreshed; stopping to protect the transcript." in the run log, and in agent.log
# "Computer slept for <N>s during a model request" a little before "Session turn lease ...". The sleep line comes
# from the run log itself when it is there, else from the lines just before the last lease line in agent.log
# (the sleep line is not known to carry the session id, so the pair is matched by proximity:
# 30 lines), taking the LAST lease line of agent.log: an older pair never explains a later bare lease loss.
# shortcut: if this run's own lease line never reached agent.log, the last pair there is used, no time compare;
# add one when a real agent.log shows it happens. The wording is from the owner's report, not a live capture. Needs lib/stop_reason.sh (hh_agent_log).
# bash 3.2 compatible; read-only.
hh_host_slept() {
  local n f
  tr -d '\r' < "$1" 2>/dev/null | grep -q 'Session turn lease could not be refreshed' || return 0
  n=$(tr -d '\r' < "$1" | sed -n 's/.*Computer slept for \([0-9][0-9]*\)s.*/\1/p' | tail -n 1)
  if [ -z "$n" ]; then
    f=$(hh_agent_log); [ -r "$f" ] || return 0
    n=$(tail -n "${HH_AGENT_LOG_TAIL:-5000}" "$f" | tr -d '\r' | awk -v near=30 '
      index($0, "Computer slept for ") { s = $0; sub(/.*Computer slept for /, "", s); sub(/[^0-9].*/, "", s); at = NR; secs = s }
      index($0, "Session turn lease") { found = (secs != "" && NR - at <= near) ? secs : ""; secs = "" }
      END { print found }')
  fi
  printf '%s' "$n"
}

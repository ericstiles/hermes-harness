#!/usr/bin/env bash
# lib/wrapup.sh — sourced library: what hermes-run and hermes-supervise need to save the work of a
# run that ended without a PR (TIMEOUT, AGENT_CRASHED). bash 3.2 compatible; read-only.
#
#   hh_footer_session_id <log>         -> the session id in the run log's "Session:" footer
#   hh_find_session <YYYYMMDD_HHMMSS> [seen ids]  -> id of the first harness session started at or
#                                         after it (a newer-shape id: the newest not in the seen list)
#   hh_project_writes <log>            -> number of project files written/patched + git commits
#   hh_wip_saved <log>                 -> exit 0 if the wrap-up printed RUN_WIP_SAVED
#
# A killed or crashed Hermes never prints its "Session:" footer, but the session and its
# messages are already in Hermes' store (checked 2026-11-20: the 90m b8p.37 run had 124 saved
# messages), so it can still be resumed once its id is known.

# The session id in a run log's exit footer ("Session:  <id>"), empty if none. Hermes ids have two shapes:
# YYYYMMDD_HHMMSS_<hex> and, in newer versions, local-<hash> (a "-" in them; bead ouj).
hh_footer_session_id() { # <logfile>
  tr -d '\r' < "$1" | sed -n 's/^Session: *\([0-9A-Za-z_-]*\)$/\1/p' | tail -n 1
}

# Harness sessions are recognised by the run prompt, which `hermes sessions list` shows as the
# preview. An old-shape id starts with the local start time, so the first one at or after the run's
# start time is that run's session. A newer id (local-<hash>) has no time: with no old-shape match the
# NEWEST listed harness session is taken (the list is newest first), unless this loop already saw it
# (the second argument, ids separated by spaces). A run that created no session then gives no id, not
# an older run's (beads g16, 3ow). The footer is preferred over both.
hh_find_session() {
  local start=$1 seen=${2:-} ids found
  ids=$(hermes sessions list --source cli --limit 20 2>/dev/null | tr -d '\r' \
    | grep 'Follow AGENTS.md "Autonomous' | awk '{print $NF}' | grep -E '^[0-9A-Za-z][0-9A-Za-z_-]*$')
  found=$(printf '%s\n' "$ids" | grep -E '^[0-9]{8}_[0-9]{6}_' \
    | awk -v s="$start" 'substr($0, 1, 15) >= s' | sort | head -n 1)
  [ -n "$found" ] || found=$(printf '%s\n' "$ids" | grep -Ev '^[0-9]{8}_[0-9]{6}_' \
    | grep -vxF -f <(printf '%s\n' $seen "-") | head -n 1)
  printf '%s\n' "$found"
}

# Files the agent wrote or patched outside /tmp, plus git commits: zero means the run only
# explored (probe scripts in /tmp, reading, installing) and left nothing to build on.
# A tool line is "<emoji> <verb> <path>" or "<emoji> $ <command>", with a leading "┊" before
# 2026-11-27 and none since (bead 1lc): "✍️ Write /workspace/r/x.py  0.7s", "💻 $ git commit ...".
# Fields, not regexes: the emoji and "┊" are multibyte, and a prose line starts with a word.
# Never `==` on them: macOS awk compares with strcoll, which calls any two symbols equal.
hh_project_writes() {
  tr -d '\r' < "$1" | awk '
    { i = (index($1, "┊") == 1) ? 2 : 1; e = $i; v = tolower($(i + 1)); p = $(i + 2)
      if (e == "" || e ~ /^[A-Za-z0-9$]/) next
      if (v ~ /^(write|patch|edit)$/ && p != "" && p !~ /^\/tmp\//) n++
      else if ($(i + 1) ~ /^[$]$/ && $0 ~ /git commit/) n++ }
    END { print n + 0 }'
}

hh_wip_saved() { tr -d '\r' < "$1" | grep -qE '^RUN_WIP_SAVED$'; }

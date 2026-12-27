#!/usr/bin/env bash
# lib/durations.sh — sourced (bead d5u): one JSON line per run in <log dir>/bead-durations.jsonl.
# Needs lib/runtime.sh (HH_DATE_GNU) and HARNESS_HOME. bash 3.2 compatible.
hh_iso() { # <epoch> -> 2026-12-27T10:00:00+01:00 (local time, with the date and the zone)
  local s z
  if [ "$HH_DATE_GNU" = 1 ]; then s=$(date -d "@$1" +%Y-%m-%dT%H:%M:%S%z); else s=$(date -r "$1" +%Y-%m-%dT%H:%M:%S%z); fi
  z=${s: -5}; printf '%s%s:%s\n' "${s%?????}" "${z%??}" "${z: -2}"
}
hh_duration_record() { # <file> <issue> <start epoch> <end epoch> <result> <run log> <model> <log text for the PR url>
  local pr elapsed=$(( $4 - $3 ))
  [ "$elapsed" -ge 0 ] || elapsed=0
  pr=$(tr -d '\r' < "$8" 2>/dev/null | grep -oE 'github\.com/[^ ]+/pull/[0-9]+' | tail -n 1 | grep -oE '[0-9]+$')
  python3 "$HARNESS_HOME/lib/durations.py" record "$1" "$2" "$(hh_iso "$3")" "$(hh_iso "$4")" "$elapsed" "$5" "$6" "$7" "${pr:-}" \
    || echo "warning: could not append to $1" >&2
}

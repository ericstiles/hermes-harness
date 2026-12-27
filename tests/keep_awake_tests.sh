#!/usr/bin/env bash
# Bead hermes-harness-9vr: hermes-run holds an idle-sleep inhibitor (caffeinate -i -w <its pid>) for its own
# lifetime. A macOS idle sleep of 300 s during a model request lost the 300 s turn lease and killed a run.
# No network, no real sleep assertions: caffeinate is a fake that records its arguments and parent pid.
# Self-contained: `bash tests/keep_awake_tests.sh`; tests/run_tests.sh runs it as a child.
set -uo pipefail
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd); ROOT=$(cd "$HERE/.." && pwd)
# shellcheck source=loop_fixture.sh
. "$HERE/loop_fixture.sh"
unset HERMES_KEEP_AWAKE HH_KEEP_AWAKE_TOOLS
export HERMES_GATE=0 HERMES_OPENING=0
SEEN="$tmp/caffeinate.seen"
# The fake shadows the real caffeinate on PATH. $PPID is the process that started it: hermes-run itself.
cat > "$tmp/bin/caffeinate" <<S
#!/usr/bin/env bash
echo "\$* ppid=\$PPID" >> "$SEEN"
S
chmod +x "$tmp/bin/caffeinate"
run() { rm -f "$SEEN"; reset_db; hrun 1; sleep 0.3; } # the fake runs in the background: give it a moment

# --- on by default: caffeinate -i -w <hermes-run's own pid>, and the log says so ---
run
echo "$out" | grep -q '^KEEP_AWAKE=caffeinate -i pid=[0-9]' && ok "default: KEEP_AWAKE= line names caffeinate -i and its pid" || bad "default: line" "$out"
a=; b=; c=; rest=; read -r a b c rest < "$SEEN" 2>/dev/null; pid=$c
[ "$a $b" = "-i -w" ] && [ -n "$pid" ] && [ "${rest#ppid=}" = "$pid" ] \
  && ok "default: started with -i -w <the pid of hermes-run>, no other flag" || bad "default: arguments" "$(cat "$SEEN" 2>/dev/null)"
[ "$(wc -l < "$SEEN" | tr -d ' ')" = 1 ] && ok "default: started once for the whole run" || bad "default: once" "$(cat "$SEEN")"
good_rc=$rc

# --- off switch ---
HERMES_KEEP_AWAKE=0 run
[ ! -e "$SEEN" ] && echo "$out" | grep -q '^KEEP_AWAKE=off' && ok "off: HERMES_KEEP_AWAKE=0 starts nothing and says so" || bad "off" "$out"

# --- no inhibitor on this host: one line, the run goes on and ends as before ---
HH_KEEP_AWAKE_TOOLS="no-such-inhibitor" run
echo "$out" | grep -q '^KEEP_AWAKE=none' && [ ! -e "$SEEN" ] && [ "$rc" = "$good_rc" ] \
  && ok "missing: no inhibitor -> one KEEP_AWAKE=none line, same exit code, run continues" || bad "missing" "rc=$rc $out"

echo "passed=$pass failed=$fail"; [ "$fail" -eq 0 ]

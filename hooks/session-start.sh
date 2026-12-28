#!/bin/sh
shopt -s execfail 2>/dev/null
root=$(cd "${0%/*}/.." 2>/dev/null && pwd -P) || exit 0
if [ -z "${HEADROOM_NO_FETCH:-}" ] && { [ ! -x "$root/bin/headroom" ] || [ ! -e "$root/.app-fetched" ]; } && [ -f "$root/packaging/fetch-bin.sh" ]; then
  nohup sh "$root/packaging/fetch-bin.sh" >/dev/null 2>&1 &
fi
if [ -z "${HEADROOM_NODE:-}" ]; then
  for b in "${HEADROOM_BIN:-}" "$root/bin/headroom" "$root/native/build/headroom"; do
    [ -f "$b" ] && [ -x "$b" ] && exec "$b" hook session-start.sh 2>/dev/null
  done
fi
[ -t 0 ] || cat >/dev/null
state=${HEADROOM_STATE:-$HOME/Library/Application Support/Headroom}
headroom="node \"$root/headroom.mjs\""
echo "Headroom is active: it tells the agents on this Mac what they can run now and what runs cost, and queues heavy work so memory and disk do not run out."
echo "Other agents on this Mac run builds, tests and benches you can't see; run side by side, they crash the Mac, fail builds and skew test and benchmark results."
echo "Run heavy commands (tests, builds, sweeps, benches) through: $headroom run -- <command> (it reports time, memory, CPU, disk and files left behind)."
echo "Before: $headroom plan -- <command> (cost now). After: $headroom last (what your runs cost). Who runs and waits: $headroom board. What fits now: $headroom room."
echo "Headroom never stops or kills your commands; if your own command timeout hits, the run is stopped with it and recorded (headroom last)."
[ -n "$(find "$state/last.txt" -mmin -10 2>/dev/null)" ] && echo "Last reading: $(head -1 "$state/last.txt")"
grep . "$state/notes.txt" 2>/dev/null | head -5
echo "Warn other agents about a broken folder or a long job: $headroom note \"<text>\""
exit 0

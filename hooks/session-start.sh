#!/bin/sh
case $0 in
  */*) dir=${0%/*} ;;
  *) dir=. ;;
esac
root=$(cd "$dir/.." 2>/dev/null && pwd -P) || exit 0
state=${HEADROOM_STATE:-$HOME/Library/Application Support/Headroom}
headroom="node \"$root/headroom.mjs\""
if [ -z "${HEADROOM_NODE:-}" ]; then
  for b in "${HEADROOM_BIN:-}" "$root/bin/headroom" "$root/native/build/headroom"; do
    if [ -n "$b" ] && [ -x "$b" ]; then
      headroom="\"$b\""
      break
    fi
  done
fi
if [ -z "${HEADROOM_NO_FETCH:-}" ] && { [ ! -x "$root/bin/headroom" ] || [ ! -e "$root/.app-fetched" ]; } && [ -f "$root/packaging/fetch-bin.sh" ]; then
  nohup sh "$root/packaging/fetch-bin.sh" >/dev/null 2>&1 &
fi
echo "Headroom is active: it tells the agents on this Mac what they can run now and what runs cost, and queues heavy work so memory and disk do not run out."
echo "Other agents on this Mac run builds, tests and benches you can't see; run side by side, they crash the Mac, fail builds and skew test and benchmark results."
echo "Run heavy commands (tests, builds, sweeps, benches) through: $headroom run -- <command> (it reports time, memory, CPU, disk and files left behind)."
echo "Before: $headroom plan -- <command> (cost now). After: $headroom last (what your runs cost). Who runs and waits: $headroom board. What fits now: $headroom room."
echo "Headroom never stops or kills your commands; if your own command timeout hits, the run is stopped with it and recorded (headroom last)."
if [ -f "$state/last.txt" ] && [ -n "$(find "$state/last.txt" -mmin -10 2>/dev/null)" ]; then
  IFS= read -r last < "$state/last.txt" && echo "Last reading: $last"
fi
if [ -s "$state/notes.txt" ]; then
  n=0
  while IFS= read -r line || [ -n "$line" ]; do
    [ "$n" -lt 5 ] || break
    [ -n "$line" ] && printf '%s\n' "$line" && n=$((n + 1))
  done < "$state/notes.txt"
fi
input=
[ -t 0 ] || while IFS= read -r line || [ -n "$line" ]; do input="$input$line"; done
sid=${input#*\"session_id\":\"}
sid=${sid%%\"*}
case $input$sid in
  *\"session_id\":\"*) case $sid in ''|*[!A-Za-z0-9_-]*) ;; *)
    tf=$state/tell/$sid
    if [ -s "$tf" ] && mv "$tf" "$tf.$$" 2>/dev/null; then
      while IFS= read -r line || [ -n "$line" ]; do
        case $line in 'headroom: '*) printf '%s\n' "$line" ;; esac
      done < "$tf.$$"
      rm -f "$tf.$$"
    fi ;;
  esac ;;
esac
printf '%s\n' "Warn other agents about a broken folder or a long job: $headroom note \"<text>\""
exit 0

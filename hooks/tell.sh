#!/bin/bash
shopt -s execfail 2>/dev/null
for b in "$HEADROOM_BIN" "${0%/*}/../bin/headroom" "${0%/*}/../native/build/headroom"; do
  [ -f "$b" ] && [ -x "$b" ] && exec "$b" hook tell.sh "$@"
done
cat >/dev/null
exit 0

#!/bin/sh
set -eu
[ $# -eq 1 ] || { echo "usage: packaging/sign.sh <dir with bin/headroom and Headroom.app>" >&2; exit 2; }
dir=$1
cli=$dir/bin/headroom
app=$dir/Headroom.app
[ -x "$cli" ] || { echo "missing $cli" >&2; exit 1; }
[ -d "$app" ] || { echo "missing $app" >&2; exit 1; }
if [ "${HEADROOM_ADHOC:-}" = 1 ]; then
  id=-
  set -- --force --timestamp=none
else
  id=${HEADROOM_SIGN_ID:-$(security find-identity -v -p codesigning | awk '/"Developer ID Application: / { print $2; exit }')}
  [ -n "$id" ] || { echo "no Developer ID Application identity; set HEADROOM_SIGN_ID, or HEADROOM_ADHOC=1 for a local build" >&2; exit 1; }
  set -- --force --timestamp --options runtime
fi
xattr -cr "$app" "$cli"
codesign "$@" -s "$id" -i com.buildbias.headroom.cli "$cli"
codesign "$@" -s "$id" -i com.buildbias.headroom.cli "$app/Contents/Helpers/headroom"
codesign "$@" -s "$id" "$app"
for f in "$cli" "$app/Contents/Helpers/headroom" "$app"; do
  codesign --verify --deep --strict --verbose=1 "$f"
done
codesign -dvv "$app" 2>&1 | grep -E '^(Identifier|Authority|TeamIdentifier|Timestamp)=|^CodeDirectory ' || true

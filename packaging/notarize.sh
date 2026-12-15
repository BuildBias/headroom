#!/bin/sh
set -eu
[ $# -eq 1 ] || { echo "usage: packaging/notarize.sh <file.zip | Headroom.app>" >&2; exit 2; }
target=${1%/}
profile=${HEADROOM_NOTARY_PROFILE:-headroom}
tool() { if command -v "$1" >/dev/null 2>&1; then "$@"; else xcrun "$@"; fi; }
tmp=$(mktemp -d "${TMPDIR:-/tmp}/headroom-notary.XXXXXX")
trap 'rm -rf "$tmp"' EXIT INT TERM
case $target in
  *.app)
    [ -d "$target" ] || { echo "missing $target" >&2; exit 1; }
    zip=$tmp/$(basename "$target" .app).zip
    ditto -c -k --keepParent "$target" "$zip"
    ;;
  *.zip)
    [ -f "$target" ] || { echo "missing $target" >&2; exit 1; }
    zip=$target
    ;;
  *) echo "not a .zip or .app: $target" >&2; exit 2 ;;
esac
echo "notarize: submitting $(basename "$zip") with profile $profile"
tool notarytool submit "$zip" --keychain-profile "$profile" --wait --timeout 30m --output-format json > "$tmp/result.json" || true
status=$(plutil -extract status raw -o - "$tmp/result.json" 2>/dev/null || true)
id=$(plutil -extract id raw -o - "$tmp/result.json" 2>/dev/null || true)
echo "notarize: $id $status"
if [ "$status" != Accepted ]; then
  cat "$tmp/result.json" >&2
  [ -z "$id" ] || tool notarytool log "$id" --keychain-profile "$profile" >&2 || true
  exit 1
fi
case $target in
  *.app)
    tool stapler staple "$target"
    tool stapler validate "$target"
    spctl --assess --type execute --verbose=2 "$target"
    ;;
esac

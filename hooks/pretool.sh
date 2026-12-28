#!/bin/sh
shopt -s execfail 2>/dev/null
dir=${0%/*}
if [ -z "${HEADROOM_NODE:-}" ]; then
  for b in "${HEADROOM_BIN:-}" "$dir/../bin/headroom" "$dir/../native/build/headroom"; do
    [ -f "$b" ] && [ -x "$b" ] && exec "$b" hook pretool.sh 2>/dev/null
  done
fi
input=$(cat)
case $input in
  *npm*|*yarn*|*"bun "*|*--test*|*test.mjs*|*cargo*|*tauri*|*bench*|*xcodebuild*|*"swift "*|*docker*|*playwright*|*cypress*|*vite*|*jest*|*mocha*|*pytest*|*"go test"*|*"deno test"*|*gradle*|*mvn*|*"next build"*) ;;
  *headroom*" run "*) ;;
  *) exit 0 ;;
esac
node=${HEADROOM_NODE:-$(command -v node)}
[ -n "$node" ] || for n in "$HOME"/.nvm/versions/node/*/bin/node /opt/homebrew/bin/node /usr/local/bin/node; do
  [ -x "$n" ] && node=$n
done
printf '%s' "$input" | "${node:-false}" "$dir/../headroom.mjs" hook 2>/dev/null
exit 0

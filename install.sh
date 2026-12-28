#!/bin/sh
set -eu

REPO=BuildBias/headroom
API=${HEADROOM_API:-https://api.github.com}
DEST=$HOME/.headroom
LINK=$HOME/.local/bin/headroom
APP=$HOME/Applications/Headroom.app

say() { printf 'headroom: %s\n' "$*"; }
die() { printf 'headroom: %s\n' "$*" >&2; exit 1; }

uninstall() {
  dry=
  for a in "$@"; do
    case $a in
      --purge|--yes|--force) ;;
      --dry-run) dry=$a ;;
      *) die "usage: install.sh --uninstall [--purge] [--yes] [--dry-run] [--force]" ;;
    esac
  done
  for cli in "$DEST/bin/headroom" "$APP/Contents/Helpers/headroom"; do
    [ -x "$cli" ] || continue
    cp "$cli" "$tmp/headroom"
    all=--all
    "$tmp/headroom" --help 2>/dev/null | grep -q 'uninstall --all' || { all=; set -- $dry; }
    if (: </dev/tty) 2>/dev/null; then exec 3</dev/tty; else exec 3<&0; fi
    HEADROOM_ROOT=$DEST "$tmp/headroom" uninstall $all "$@" <&3 || die "headroom uninstall failed"
    [ -z "$all" ] || exit 0
    break
  done
  [ -z "$dry" ] || exit 0
  case $(readlink "$LINK" || true) in
    "$DEST"/*|*/Headroom.app/*) rm -f "$LINK" && say "removed $LINK" ;;
  esac
  if [ -e "$DEST" ]; then rm -rf "$DEST" && say "removed $DEST"; fi
  if [ -d "$APP" ]; then
    [ -n "${HEADROOM_NO_OPEN:-}" ] || pkill -f "^$APP/Contents/MacOS/Headroom" || true
    rm -rf "$APP" && say "removed $APP"
  fi
  exit 0
}

[ "$(uname -s)" = Darwin ] || die "macOS only"
case $(uname -m) in arm64|x86_64) ;; *) die "unsupported CPU: $(uname -m)" ;; esac

if [ "${1:-}" = --from ]; then
  [ $# -eq 2 ] && [ -d "$2" ] || die "usage: install.sh --from <unpacked release folder>"
  "$2/bin/headroom" place "$2" || die "not installed"
  if "$DEST/bin/headroom" install </dev/null; then
    say "done; start a new agent session"
  else
    say "hooks not set up; run: headroom install"
  fi
  exit 0
fi

tmp=$(mktemp -d "${TMPDIR:-/tmp}/headroom.XXXXXX")
trap 'rm -rf "$tmp"' EXIT INT TERM
case ${1:-} in
  --uninstall) shift; uninstall "$@" ;;
  '') ;;
  *) die "usage: install.sh [--uninstall [--purge] [--yes]]" ;;
esac

curl -fsSL -H 'Accept: application/vnd.github+json' "$API/repos/$REPO/releases/latest" -o "$tmp/release.json" \
  || die "no release found at $API"
url=$(tr ',' '\n' < "$tmp/release.json" | sed -n 's/.*"browser_download_url"[[:space:]]*:[[:space:]]*"\([^"]*-macos\.tar\.gz\)".*/\1/p' | head -1)
[ -n "$url" ] || die "release has no macOS tarball"
name=${url##*/}
say "downloading $name"
curl -fsSL "$url" -o "$tmp/$name" || die "download failed: $url"
curl -fsSL "$url.sha256" -o "$tmp/$name.sha256" || die "download failed: $url.sha256"
want=$(awk '{print $1; exit}' "$tmp/$name.sha256")
got=$(shasum -a 256 "$tmp/$name" | awk '{print $1}')
[ -n "$want" ] && [ "$want" = "$got" ] || die "sha256 mismatch: $got, expected $want"
say "sha256 $got"
mkdir "$tmp/x"
tar -xzf "$tmp/$name" -C "$tmp/x"
src=$tmp/x/${name%-macos.tar.gz}
[ -d "$src" ] || die "tarball has no ${src##*/}"
sh "$src/Headroom.app/Contents/Resources/install.sh" --from "$src"

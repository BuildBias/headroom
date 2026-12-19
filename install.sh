#!/bin/sh
set -eu

REPO=BuildBias/headroom
API=${HEADROOM_API:-https://api.github.com}
DEST=$HOME/.headroom
LINK_DIR=$HOME/.local/bin
APPS=$HOME/Applications
APP_ID=com.buildbias.headroom

say() { printf 'headroom: %s\n' "$*"; }
die() { printf 'headroom: %s\n' "$*" >&2; exit 1; }

run_headroom() {
  if [ -r /dev/tty ] && (: </dev/tty) 2>/dev/null; then
    "$DEST/bin/headroom" "$@" </dev/tty
  else
    "$DEST/bin/headroom" "$@"
  fi
}

quit_app() {
  [ -z "${HEADROOM_NO_OPEN:-}" ] || return 0
  pgrep -x Headroom >/dev/null 2>&1 || return 0
  osascript -e "tell application id \"$APP_ID\" to quit" >/dev/null 2>&1 || true
  n=0
  while pgrep -x Headroom >/dev/null 2>&1 && [ $n -lt 20 ]; do
    sleep 0.5
    n=$((n + 1))
  done
  pkill -x Headroom 2>/dev/null || true
}

uninstall() {
  pass=
  for a in "$@"; do
    case $a in
      --purge|--yes|--dry-run|--force) pass="$pass $a" ;;
      *) die "usage: install.sh --uninstall [--purge] [--yes] [--dry-run] [--force]" ;;
    esac
  done
  cli=
  for c in "$DEST/bin/headroom" "$APPS/Headroom.app/Contents/Helpers/headroom"; do
    if [ -x "$c" ]; then cli=$c; break; fi
  done
  if [ -n "$cli" ]; then
    tmp=$(mktemp -d "${TMPDIR:-/tmp}/headroom.XXXXXX")
    trap 'rm -rf "$tmp"' EXIT INT TERM
    cp "$cli" "$tmp/headroom"
    if "$tmp/headroom" --help 2>/dev/null | grep -q 'uninstall --all'; then
      set -- uninstall --all $pass
    else
      case " $pass " in *" --dry-run "*) set -- uninstall --dry-run ;; *) set -- uninstall ;; esac
      cli=
    fi
    if [ -r /dev/tty ] && (: </dev/tty) 2>/dev/null; then
      HEADROOM_ROOT=$DEST "$tmp/headroom" "$@" </dev/tty || die "headroom uninstall failed"
    else
      HEADROOM_ROOT=$DEST "$tmp/headroom" "$@" || die "headroom uninstall failed"
    fi
  fi
  case " $pass " in *" --dry-run "*) exit 0 ;; esac
  if [ -L "$LINK_DIR/headroom" ]; then
    case $(readlink "$LINK_DIR/headroom") in
      "$DEST"/*|*/Headroom.app/*) rm -f "$LINK_DIR/headroom" && say "removed $LINK_DIR/headroom" ;;
    esac
  fi
  if [ -e "$DEST" ]; then rm -rf "$DEST" && say "removed $DEST"; fi
  if [ -z "$cli" ] && [ -d "$APPS/Headroom.app" ]; then
    quit_app
    rm -rf "$APPS/Headroom.app"
    say "removed $APPS/Headroom.app"
  fi
  exit 0
}

[ "$(uname -s)" = Darwin ] || die "macOS only"
case $(uname -m) in arm64|x86_64) ;; *) die "unsupported CPU: $(uname -m)" ;; esac
command -v curl >/dev/null || die "curl missing"
command -v shasum >/dev/null || die "shasum missing"

from=
case ${1:-} in
  --uninstall) shift; uninstall "$@" ;;
  --from) [ $# -eq 2 ] && [ -d "$2" ] || die "usage: install.sh --from <unpacked release folder>"; from=$(cd "$2" && pwd -P) ;;
  '') ;;
  *) die "usage: install.sh [--uninstall [--purge] [--yes]]" ;;
esac

tmp=$(mktemp -d "${TMPDIR:-/tmp}/headroom.XXXXXX")
trap 'rm -rf "$tmp"' EXIT INT TERM

if [ -n "$from" ]; then
  src=$from
else
  curl -fsSL -H 'Accept: application/vnd.github+json' "$API/repos/$REPO/releases/latest" -o "$tmp/release.json" \
    || die "no release found at $API"
  urls=$(tr ',' '\n' < "$tmp/release.json" | sed -n 's/.*"browser_download_url"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')
  tar_url=$(printf '%s\n' "$urls" | grep -- '-macos\.tar\.gz$' | head -1 || true)
  sum_url=$(printf '%s\n' "$urls" | grep -- '-macos\.tar\.gz\.sha256$' | head -1 || true)
  [ -n "$tar_url" ] && [ -n "$sum_url" ] || die "release has no macOS tarball"
  name=${tar_url##*/}

  say "downloading $name"
  curl -fsSL "$tar_url" -o "$tmp/$name" || die "download failed: $tar_url"
  curl -fsSL "$sum_url" -o "$tmp/$name.sha256" || die "download failed: $sum_url"
  want=$(awk '{print $1; exit}' "$tmp/$name.sha256")
  got=$(shasum -a 256 "$tmp/$name" | awk '{print $1}')
  [ -n "$want" ] && [ "$want" = "$got" ] || die "sha256 mismatch: $got, expected $want"
  say "sha256 $got"

  mkdir "$tmp/x"
  tar -xzf "$tmp/$name" -C "$tmp/x"
  src=$(find "$tmp/x" -mindepth 1 -maxdepth 1 -type d | head -1)
fi
[ -n "$src" ] && [ -x "$src/bin/headroom" ] && [ -d "$src/hooks" ] && [ -d "$src/Headroom.app" ] \
  || die "tarball is missing bin/headroom, hooks/ or Headroom.app"

mkdir -p "$DEST"
for part in bin hooks; do
  rm -rf "$DEST/$part.new"
  cp -R "$src/$part" "$DEST/$part.new"
  rm -rf "$DEST/$part.old"
  if [ -e "$DEST/$part" ]; then mv "$DEST/$part" "$DEST/$part.old"; fi
  mv "$DEST/$part.new" "$DEST/$part"
  rm -rf "$DEST/$part.old"
done
for f in LICENSE README.md; do
  if [ -f "$src/$f" ]; then cp "$src/$f" "$DEST/$f"; fi
done
say "installed $DEST/bin/headroom"

mkdir -p "$LINK_DIR"
if [ -e "$LINK_DIR/headroom" ] && [ ! -L "$LINK_DIR/headroom" ]; then
  say "$LINK_DIR/headroom exists, not linked"
else
  ln -sf "$DEST/bin/headroom" "$LINK_DIR/headroom"
  say "linked $LINK_DIR/headroom"
fi
case ":$PATH:" in
  *":$LINK_DIR:"*) ;;
  *) say "add to PATH: echo 'export PATH=\"\$HOME/.local/bin:\$PATH\"' >> ~/.zshrc" ;;
esac

mkdir -p "$APPS"
rm -rf "$APPS/Headroom.app.new"
ditto "$src/Headroom.app" "$APPS/Headroom.app.new"
quit_app
rm -rf "$APPS/Headroom.app"
mv "$APPS/Headroom.app.new" "$APPS/Headroom.app"
say "installed $APPS/Headroom.app"
if [ -d /Applications/Headroom.app ]; then say "older copy: /Applications/Headroom.app; remove it"; fi
if [ -z "${HEADROOM_NO_OPEN:-}" ]; then
  open "$APPS/Headroom.app" && say "opened Headroom in the menu bar" || say "open failed: $APPS/Headroom.app"
fi

if run_headroom install; then
  say "done; start a new agent session"
else
  say "hooks not set up; run: headroom install"
fi

#!/bin/bash
[ -n "$BASH_VERSION" ] || exit 0
th= tr= ts= te= tz= tl= v=
IFS= read -r -d '' -n 2048 th
if [ $? -eq 0 ]; then
  tr=$(</dev/stdin)
  tr=
fi
xs() {
  v=
  case $th in
    *\"$1\":\"*) v=${th%%\"$1\":\"*}; eval 'v=${th:${#v}+${#1}+4:120}'; v=${v%%\"*} ;;
  esac
}
xs session_id
case $v in ''|*[!A-Za-z0-9_-]*|?????????????????????????????????????????????????????????????????*) exit 0 ;; esac
ts=$v
xs hook_event_name
te=$v
tw=${HEADROOM_STATE:-$HOME/Library/Application Support/Headroom}
tf=$tw/tell/$ts
take() {
  tz=
  [ -s "$tf" ] && mv "$tf" "$tf.$$" 2>/dev/null || return 1
  while IFS= read -r tl || [ -n "$tl" ]; do
    case $tl in *[\"\\[:cntrl:]]*) ;; 'headroom: '*) tz="$tz${tz:+$1}$tl" ;; esac
  done < "$tf.$$"
  rm -f "$tf.$$"
  [ -n "$tz" ]
}
case $te in
  UserPromptSubmit)
    take '\n' && printf '{"hookSpecificOutput":{"hookEventName":"UserPromptSubmit","additionalContext":"%s"}}\n' "$tz"
    exit 0 ;;
  Stop)
    tt=$1
    case $tt in ''|*[!0-9]*) tt=0 ;; esac
    tp=2
    td=$((tt - 2 * tp))
    tk=$tf.wait
    tv=' '
    alive() {
      local f p s e a b c n
      for f in "$tw/owned/$ts".*; do
        [ -f "$f" ] || continue
        p= s=
        IFS=' ' read -r p s < "$f"
        case $p:$s in *[!0-9:]*|:*|*:) rm -f "$f"; continue ;; esac
        if kill -0 "$p" 2>/dev/null; then
          case $tv in *" $p:$s "*) return 0 ;; esac
          e=$(ps -o etime= -p "$p" 2>/dev/null)
          e=${e//[[:space:]]/}
          [ -n "$e" ] || return 0
          n=0
          case $e in *-*) n=$((10#${e%%-*} * 86400)); e=${e#*-} ;; esac
          IFS=: read -r a b c <<< "$e"
          if [ -n "$c" ]; then n=$((n + 10#$a * 3600 + 10#$b * 60 + 10#$c)); elif [ -n "$b" ]; then n=$((n + 10#$a * 60 + 10#$b)); else n=$((n + 10#$a)); fi
          n=$(($(date +%s) - n - s))
          if [ "$n" -ge -2 ] && [ "$n" -le 2 ]; then tv="$tv$p:$s "; return 0; fi
        fi
        rm -f "$f"
      done
      return 1
    }
    mine() {
      local q
      IFS= read -r q 2>/dev/null < "$tk"
      [ "$q" = "$$" ]
    }
    lock() {
      local q
      ( set -C; printf '%s\n' $$ > "$tk" ) 2>/dev/null && return 0
      IFS= read -r q 2>/dev/null < "$tk"
      case $q in ''|*[!0-9]*) return 1 ;; esac
      if kill -0 "$q" 2>/dev/null; then
        case $(ps -o command= -p "$q" 2>/dev/null) in *tell.sh*) return 1 ;; esac
      fi
      rm -f "$tk"
      ( set -C; printf '%s\n' $$ > "$tk" ) 2>/dev/null
    }
    [ -d "$tw/tell" ] || mkdir -p "$tw/tell"
    lock || exit 0
    trap 'mine && rm -f "$tk"' EXIT
    trap 'exit 0' TERM INT HUP
    while :; do
      mine || exit 0
      if take '
'; then
        printf '%s\n' "$tz" >&2
        exit 2
      fi
      alive || exit 0
      kill -0 "$PPID" 2>/dev/null || exit 0
      [ "$SECONDS" -lt "$td" ] || exit 0
      sleep $tp
    done ;;
esac
exit 0

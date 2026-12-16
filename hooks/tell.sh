#!/bin/bash
[ -n "$BASH_VERSION" ] || exit 0
th= tr= ts= te= tz= tl= tq= v=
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
    tk=$tf.wait
    owned() {
      for f in "$tw/owned/$ts".*; do [ -e "$f" ] && return 0; done
      return 1
    }
    while :; do
      if take '
'; then
        printf '%s\n' "$tz" >&2
        exit 2
      fi
      owned || exit 0
      if [ -z "$tq" ]; then
        if IFS= read -r tp 2>/dev/null < "$tk" && [ -n "$tp" ] && kill -0 "$tp" 2>/dev/null; then exit 0; fi
        [ -d "$tw/tell" ] || mkdir -p "$tw/tell"
        printf '%s\n' $$ 2>/dev/null > "$tk" || exit 0
        tq=1
        trap 'rm -f "$tk"' EXIT
        trap 'exit 0' TERM INT HUP
      fi
      sleep 2
    done ;;
esac
exit 0

#!/bin/bash
case $0 in
  */*) dir=${0%/*} ;;
  *) dir=. ;;
esac
if [ -n "$BASH_VERSION" ]; then
  {
    eh= er= et= ev= ex= es= ek= v=
    IFS= read -r -d '' -n 2048 eh
    if [ $? -eq 0 ]; then
      er=$(</dev/stdin)
      et=${er: -8192}
      [ -n "$et" ] || et=$eh$er
      er=
    else
      et=$eh
    fi
    xf() {
      v=
      case $eh in
        *\"$1\":*) v=${eh%%\"$1\":*}; eval 'v=${eh:${#v}+${#1}+3:120}' ;;
        *) case $et in *\"$1\":*) v=${et%%\"$1\":*}; eval 'v=${et:${#v}+${#1}+3:120}' ;; esac ;;
      esac
    }
    xs() {
      xf "$1"
      case $v in \"*\"*) v=${v#\"}; v=${v%%\"*} ;; *) v= ;; esac
    }
    xs session_id
    case $v in
      ''|*[!A-Za-z0-9_-]*|?????????????????????????????????????????????????????????????????*) ;;
      *)
        es=$v
        xs hook_event_name
        case $v in
          PostToolUse|PostToolUseFailure|SubagentStart|SubagentStop|Notification|SessionEnd) ev=$v ;;
        esac
        if [ -n "$ev" ]; then
          for ek in tool_use_id:u agent_id:a agent_type:t notification_type:n; do
            xs "${ek%:*}"
            case $v in
              ''|*[!A-Za-z0-9_.:-]*|?????????????????????????????????????????????????????????????????????????????????*) ;;
              *) ex="$ex ${ek#*:}=$v" ;;
            esac
          done
          xf duration_ms
          case $v in [0-9]*[!0-9]*) v=${v%%[!0-9]*} ;; *) v= ;; esac
          case $v in ''|?????????????*) ;; *) ex="$ex d=$v" ;; esac
          [ "$ev" = PostToolUseFailure ] && ex="$ex f=1"
          eh= et=
          ed=${HEADROOM_STATE:-$dir/../state}/events
          [ -d "$ed" ] || mkdir "$ed"
          ef=$ed/$es
          { PS4='\D{%s} $PPID $ev	'; set -x; : $ex; } 2>>"$ef"
          { set +x; } 2>/dev/null
          case $$ in
            *0)
              en=0 eb=0
              while IFS= read -r el; do en=$((en + 1)); eb=$((eb + ${#el} + 1)); done < "$ef"
              if [ "$eb" -gt 32768 ]; then
                ek= ei=0
                while IFS= read -r el; do
                  ei=$((ei + 1))
                  case $el in
                    *" Subagent"*|*" SessionEnd"*) ek="$ek$el
" ;;
                    *) [ "$ei" -gt $((en - 300)) ] && ek="$ek$el
" ;;
                  esac
                done < "$ef"
                printf '%s' "$ek" > "$ef"
              fi ;;
          esac
        fi ;;
    esac
  } >/dev/null 2>&1
fi
exit 0

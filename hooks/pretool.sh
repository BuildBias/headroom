#!/bin/sh
input=
gz=
while IFS= read -r line || [ -n "$line" ]; do
  input="$input$line
"
done
case $0 in
  */*) dir=${0%/*} ;;
  *) dir=. ;;
esac
if [ -n "$BASH_VERSION" ]; then
  {
    gs= gr= gd= gu=- ga=- gb=0 gt= gc= gl= gf=
    gh=${input%%\"session_id\":\"*}
    [ "$gh" = "$input" ] || eval 'gs=${input:${#gh}+14:80}'
    gs=${gs%%\"*}
    case $gs in
      ''|*[!A-Za-z0-9_-]*|?????????????????????????????????????????????????????????????????*) ;;
      *)
        gh=${input%%[,{]\"description\":\"*}
        [ "$gh" = "$input" ] || eval 'gr=${input:${#gh}+16:400}'
        while [ -n "$gr" ]; do
          gp=${gr%%[\"\\]*}
          gd=$gd$gp
          gr=${gr#"$gp"}
          case $gr in
            \\?*) gd=$gd${gr%"${gr#??}"}; gr=${gr#??} ;;
            *) break ;;
          esac
        done
        while :; do
          case $gd in
            *[[:cntrl:]]*) gp=${gd%%[[:cntrl:]]*}; gd=$gp${gd#"$gp"?} ;;
            *) break ;;
          esac
        done
        gx=${gd#????????????????????????????????????????????????????????????????????????????????}
        [ "$gx" = "$gd" ] || gd=${gd%"$gx"}
        gw=$input
        [ ${#input} -gt 4096 ] && gw=${input: -2048}
        case $gw in
          *\"tool_use_id\":\"*) ;;
          *) gw=$input ;;
        esac
        case $gw in
          *\"tool_use_id\":\"*)
            gh=${gw%\"tool_use_id\":\"*}
            eval 'gu=${gw:${#gh}+15:81}'
            gu=${gu%%\"*}
            case $gu in ''|*[!A-Za-z0-9_-]*|?????????????????????????????????????????????????????????????????????????????????*) gu=- ;; esac ;;
        esac
        case $input in
          *\"agent_id\":\"*)
            gh=${input%%\"agent_id\":\"*}
            eval 'ga=${input:${#gh}+12:81}'
            ga=${ga%%\"*}
            case $ga in ''|*[!A-Za-z0-9_-]*|?????????????????????????????????????????????????????????????????????????????????*) ga=- ;; esac ;;
        esac
        case $input in *\"run_in_background\":true*) gb=1 ;; esac
        case $input in
          *\"command\":\"*)
            gc=${input#*\"command\":\"}
            gc=${gc%%\",\"*}
            gc=${gc%%\"\},\"*}
            gx=$LC_ALL gl=$IFS
            LC_ALL=C
            set -f
            gk=${#gc}
            for gq in acegikmoqsuwy02468BDFHJLNPRTVXZ bcfgjknorsvwz034789ADEHILMPQTUXY defglmnotuvw12349ABEFGHNOPQVWXY hijklmnoxyz01234CDEFGHIJTUVWXYZ pqrstuvwxyz01234KLMNOPQRSTUVWXYZ 56789ABCDEFGHIJKLMNOPQRSTUVWXYZ-; do
              IFS=$gq
              set -- $gc.
              gk=$gk.$#
            done
            set +f
            IFS=$gl LC_ALL=$gx gc= gl= ;;
          *) gk= ;;
        esac
        gw=${HEADROOM_STATE:-$HOME/Library/Application Support/Headroom}
        gf=$gw/now
        [ -d "$gf" ] || mkdir -p "$gf"
        gf=$gf/$gs
        { PS4='\D{%s} $PPID $gd	'; set -x; : =$gu $ga $gb $gk; } 2>>"$gf"
        { set +x; } 2>/dev/null
        gn=$gw/sessions/$gs
        IFS= read -r gl < "$gn" || gl=
        if [ "$ga" = - ] || [ -z "$gl" ]; then
          gh=${input%%\"transcript_path\":\"*}
          [ "$gh" = "$input" ] || eval 'gt=${input:${#gh}+19:401}'
          gt=${gt%%\"*}
          gh=${input%%\"cwd\":\"*}
          [ "$gh" = "$input" ] || eval 'gc=${input:${#gh}+7:401}'
          gc=${gc%%\"*}
          case $gt$gc in *[[:cntrl:]\\]*) gt= ;; esac
          case $gt in /*.jsonl) ;; *) gt= ;; esac
          gx="$PPID	$gt	$gc"
          if [ -n "$gt" ] && [ "$gl" != "$gx" ]; then
            [ -d "$gw/sessions" ] || mkdir "$gw/sessions"
            printf '%s\n' "$gx" > "$gn"
          fi
        fi
        gq=$gw/tell/$gs
        [ "$ga" = - ] || gq=$gq@$ga
        if [ -s "$gq" ] && mv "$gq" "$gq.$$"; then
          while IFS= read -r gm || [ -n "$gm" ]; do
            case $gm in *[\"\\[:cntrl:]]*) ;; 'headroom: '*) gz="$gz${gz:+\\n}$gm" ;; esac
          done < "$gq.$$"
          rm -f "$gq.$$"
        fi
        case $$ in
          *0)
            gn=0 gb=0
            while IFS= read -r gl; do gn=$((gn + 1)); gb=$((gb + ${#gl} + 1)); done < "$gf"
            if [ "$gb" -gt 16384 ]; then
              gk= gi=0
              while IFS= read -r gl; do
                gi=$((gi + 1))
                [ "$gi" -gt $((gn - 100)) ] && gk="$gk$gl
"
              done < "$gf"
              printf '%s' "$gk" > "$gf"
            fi ;;
        esac ;;
    esac
  } 2>/dev/null
fi
c=${input#*\"command\"}
c=${c%%\"description\"*}
c=${c%%\"cwd\"*}
c=${c%%\"transcript_path\"*}
tell() {
  [ -n "$gz" ] && printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","additionalContext":"%s"}}\n' "$gz"
  exit 0
}
case $c in
  *headroom.mjs*|*'headroom\" run '*|*'headroom run '*)
    case $c in
      *[A-Za-z0-9_]=*headroom*" run "*) ;;
      *)
        case $c in *--label*) tell ;; *" run "*) ;; *) tell ;; esac
        case $input in *\"description\"*) ;; *) tell ;; esac ;;
    esac ;;
  *npm*|*yarn*|*"bun "*|*--test*|*test.mjs*|*cargo*|*tauri*|*bench*|*xcodebuild*|*"swift "*|*docker*|*playwright*|*cypress*|*vite*|*jest*|*mocha*|*pytest*|*"go test"*|*"deno test"*|*gradle*|*mvn*|*"next build"*) ;;
  *) tell ;;
esac
if [ -z "${HEADROOM_NODE:-}" ]; then
  for b in "${HEADROOM_BIN:-}" "$dir/../bin/headroom" "$dir/../native/build/headroom"; do
    if [ -n "$b" ] && [ -x "$b" ]; then
      out=$(printf '%s' "$input" | HEADROOM_TELL=$gz "$b" hook 2>/dev/null) && {
        [ -n "$out" ] || tell
        printf '%s\n' "$out"
        exit 0
      }
      break
    fi
  done
fi
node=${HEADROOM_NODE:-}
if [ -z "$node" ]; then
  node=$(command -v node 2>/dev/null)
fi
if [ -z "$node" ]; then
  for n in "$HOME"/.nvm/versions/node/*/bin/node /opt/homebrew/bin/node /usr/local/bin/node; do
    [ -x "$n" ] && node=$n
  done
fi
[ -n "$node" ] || tell
out=$(printf '%s' "$input" | HEADROOM_TELL=$gz "$node" "$dir/../headroom.mjs" hook 2>/dev/null) || tell
[ -n "$out" ] || tell
printf '%s\n' "$out"
exit 0

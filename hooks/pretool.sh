#!/bin/sh
input=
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
    gs= gr= gd= gu=- ga=- gb=0 gt= gc= gl=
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
        gw=${HEADROOM_STATE:-$HOME/Library/Application Support/Headroom}
        gf=$gw/now
        [ -d "$gf" ] || mkdir -p "$gf"
        gf=$gf/$gs
        { PS4='\D{%s} $PPID $gd	'; set -x; : =$gu $ga $gb; } 2>>"$gf"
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
case $c in
  *headroom.mjs*)
    case $c in *--label*) exit 0 ;; *" run "*) ;; *) exit 0 ;; esac
    case $input in *\"description\"*) ;; *) exit 0 ;; esac ;;
  *"npm t"*|*"npm run"*|*"npm exec"*|*--test*|*test.mjs*|*cargo*|*tauri*|*bench*|*xcodebuild*|*"swift "*|*docker*|*colima*|*playwright*|*"npm ci"*|*"npm i"*|*"pnpm "*|*yarn*) ;;
  *) exit 0 ;;
esac
node=${HEADROOM_NODE:-}
if [ -z "$node" ]; then
  node=$(command -v node 2>/dev/null)
fi
if [ -z "$node" ]; then
  for n in "$HOME"/.nvm/versions/node/*/bin/node /opt/homebrew/bin/node /usr/local/bin/node; do
    [ -x "$n" ] && node=$n
  done
fi
[ -n "$node" ] || exit 0
out=$(printf '%s' "$input" | "$node" "$dir/../headroom.mjs" hook 2>/dev/null) || exit 0
[ -n "$out" ] && printf '%s\n' "$out"
exit 0

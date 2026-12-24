#!/bin/sh
# Essais sans prendre la main sur le Mac. L'app de test tourne derrière les autres fenêtres.
#   pilote.sh lance [options…]   ouvre build/debug/Pli.app en arrière-plan
#   pilote.sh dis "consigne"…    envoie des consignes, affiche les réponses
#   pilote.sh photo fichier.png [numéro de fenêtre]
#   pilote.sh stop
cd "$(dirname "$0")/.." || exit 1
dir=.build/pilote; mkdir -p "$dir"
case $1 in
  lance) shift
    "$0" stop; rm -f "$dir/in" "$dir/out" "$dir/fin"; mkfifo "$dir/in"; : > "$dir/out"
    # Un écrivain garde le tuyau ouvert tant que l'app tourne.
    (exec 3<>"$dir/in"; while [ ! -f "$dir/fin" ]; do sleep 1; done) >/dev/null 2>&1 &
    open -g -n -a "$PWD/build/debug/Pli.app" --stdin "$dir/in" --stdout "$dir/out" --stderr "$dir/err" --args -pilote YES "$@"
    sleep 2; pgrep -f "$PWD/build/debug/Pli.app/Contents/MacOS/Pli" > "$dir/pid"; echo "lancé $(cat "$dir/pid")" ;;
  dis) shift
    for line in "$@"; do
      before=$(grep -c '^—$' "$dir/out"); start=$(wc -l < "$dir/out")
      printf '%s\n' "$line" > "$dir/in"
      n=0; while [ "$(grep -c '^—$' "$dir/out")" -le "$before" ]; do
        n=$((n+1)); [ $n -gt 100 ] && { echo "$line → pas de réponse"; exit 1; }
        kill -0 "$(cat "$dir/pid")" 2>/dev/null || { echo "$line → l'app s'est arrêtée"; tail -5 "$dir/err"; exit 1; }
        sleep 0.1; done
      echo "› $line"; tail -n +$((start+1)) "$dir/out" | grep -v '^—$'
    done ;;
  photo)
    id=${3:-$("$0" dis etat | awk '/^fenêtre/ {if (!f) f=$2; if (/clé/) k=$2} END {print k ? k : f}')}
    screencapture -x -o -l"$id" "$2" && echo "$2" ;;
  stop) touch "$dir/fin"; [ -s "$dir/pid" ] && kill "$(cat "$dir/pid")" 2>/dev/null; rm -f "$dir/pid"; true ;;
esac

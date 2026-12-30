#!/bin/sh
# Essais sans prendre la main sur le Mac. L'app de test tourne derrière les autres fenêtres.
#   pilote.sh lance [options…]   ouvre build/debug/Pli.app en arrière-plan
#   pilote.sh dis "consigne"…    envoie des consignes, affiche les réponses
#   pilote.sh photo fichier.png [numéro de fenêtre]
#   pilote.sh stop
cd "$(dirname "$0")/.." || exit 1
app=build/debug/Pli.app
dir=.build/pilote
if [ "$PLI_DEMO" = 1 ]; then app=build/demo-debug/Pli.app; dir=.build/pilote-demo; fi
mkdir -p "$dir"
case $1 in
  lance) shift
    "$0" stop; rm -f "$dir/in" "$dir/out" "$dir/fin"; mkfifo "$dir/in"; : > "$dir/out"
    # Un écrivain garde le tuyau ouvert tant que l'app tourne.
    (exec 3<>"$dir/in"; while [ ! -f "$dir/fin" ]; do sleep 1; done) >/dev/null 2>&1 & echo $! > "$dir/tuyau"
    open -g -n -a "$PWD/$app" --stdin "$dir/in" --stdout "$dir/out" --stderr "$dir/err" --args -pilote YES -NSAppSleepDisabled YES "$@"
    sleep 2; pgrep -f "$PWD/$app/Contents/MacOS/Pli" > "$dir/pid"; echo "lancé $(cat "$dir/pid")" ;;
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
    # Écran verrouillé : l'app dessine sa fenêtre elle-même.
    screencapture -x -o -l"$id" "$2" 2>/dev/null || "$0" dis image | tail -n +2 | base64 -d > "$2"
    echo "$2" ;;
  planche) shift
    # Plusieurs photos côte à côte : planche sortie.png a.png b.png…
    python3 - "$@" <<'P'
import sys
from PIL import Image
images = [Image.open(f).convert("RGB") for f in sys.argv[2:]]
sheet = Image.new("RGB", (sum(i.width for i in images) + 12 * (len(images) - 1), max(i.height for i in images)), "#888")
x = 0
for i in images: sheet.paste(i, (x, 0)); x += i.width + 12
sheet.save(sys.argv[1])
P
    ;;
  stop) touch "$dir/fin"; [ -s "$dir/tuyau" ] && kill "$(cat "$dir/tuyau")" 2>/dev/null; rm -f "$dir/tuyau"; [ -s "$dir/pid" ] && kill "$(cat "$dir/pid")" 2>/dev/null; rm -f "$dir/pid"; true ;;
esac

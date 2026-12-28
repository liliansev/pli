#!/bin/sh
# Prépare une version à donner : build/livraison/Pli.dmg pour la première installation, build/flux/ pour les mises à jour. Ne met rien en ligne.
# Il faut maj.json ({"feed": "https://…/appcast.xml"}) et la clé privée dans ~/.config/pli/maj-cle : sans elle, plus aucune mise à jour ne serait acceptée.
set -e
cd "$(dirname "$0")/.."
key=${PLI_UPDATE_KEY:-$HOME/.config/pli/maj-cle}
[ -f "$key" ] || { echo "Clé absente : $key"; exit 1; }
[ -z "$(git status --porcelain .)" ] || { echo "Des changements ne sont pas enregistrés : le numéro de version ne voudrait rien dire."; exit 1; }
sh scripts/build-app.sh livraison
app=build/livraison/Pli.app
feed=$(plutil -extract SUFeedURL raw "$app/Contents/Info.plist"); number=$(plutil -extract CFBundleVersion raw "$app/Contents/Info.plist")

mkdir -p build/flux
ditto -c -k --keepParent "$app" "build/flux/Pli-$number.zip"
.build/artifacts/sparkle/Sparkle/bin/generate_appcast --ed-key-file "$key" --download-url-prefix "${feed%/*}/" --maximum-versions 3 -o "build/flux/${feed##*/}" build/flux

# L'image disque montre Pli à côté du dossier Applications : c'est de là qu'il faut l'ouvrir pour recevoir la suite.
page=$(mktemp -d); trap 'rm -rf "$page"' EXIT
ditto "$app" "$page/Pli.app"; ln -s /Applications "$page/Applications"
hdiutil create -quiet -ov -volname Pli -srcfolder "$page" -format UDZO build/livraison/Pli.dmg
echo "Version $number prête : build/livraison/Pli.dmg, et build/flux à mettre en ligne en entier."

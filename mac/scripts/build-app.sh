#!/bin/sh
# Assemble build/Pli.app. « build-app.sh debug » garde les outils d'essai, sinon c'est la version à utiliser.
set -e
cd "$(dirname "$0")/.."
mode=${1:-release}
app=build/Pli.app
[ "$mode" = debug ] && app=build/debug/Pli.app
swift build -c "$mode" --product Pli > .build/app.log 2>&1 || { grep -E '(error|warning): ' .build/app.log | sort -u; exit 1; }
bin=$(swift build -c "$mode" --show-bin-path)

# Si cette app est ouverte, l'ancienne version est mise de côté au lieu d'être effacée sous elle : elle tourne jusqu'à ce qu'on la quitte.
if pgrep -f "$PWD/$app/Contents/MacOS/Pli" > /dev/null; then old=.build/anciennes/$(date +%s); mkdir -p "$old"; mv "$app" "$old/"; else rm -rf "$app"; fi
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources/fr.lproj"
cp "$bin/Pli" "$app/Contents/MacOS/Pli"
cp -R "$bin/Pli_Pli.bundle" "$bin/Pli_PliKit.bundle" "$app/Contents/Resources/"
cp Resources/Info.plist "$app/Contents/Info.plist"

# L'icône et la couleur d'accent ne changent presque jamais : on ne les refait que si leur source a bougé.
assets=.build/assets
if [ ! -f "$assets/Assets.car" ] || [ -n "$(find Resources/AppIcon.icon Resources/Assets.xcassets -newer "$assets/Assets.car" -type f)" ]; then
  mkdir -p "$assets"
  xcrun actool Resources/AppIcon.icon Resources/Assets.xcassets --compile "$assets" --platform macosx --minimum-deployment-target 14.0 \
    --app-icon AppIcon --output-partial-info-plist "$assets/partial.plist" > "$assets/actool.log"
fi
cp "$assets/Assets.car" "$assets/AppIcon.icns" "$app/Contents/Resources/"

plist() { /usr/libexec/PlistBuddy -c "$1" "$app/Contents/Info.plist"; }
plist "Set :CFBundleVersion $(git rev-list --count HEAD)"
# L'app d'essai a ses propres réglages, son propre nom, et ne répond pas aux liens mailto: à la place de l'autre.
if [ "$mode" = debug ]; then plist "Set :CFBundleIdentifier app.pli.mac.essai"; plist "Set :CFBundleName Pli essai"; plist "Delete :CFBundleURLTypes"; fi
# L'identifiant Google reste hors du dépôt : {"client_id": "….apps.googleusercontent.com"}
if [ -f google-client.json ]; then plist "Add :PliGoogleClientID string $(plutil -extract client_id raw google-client.json)"
else echo "google-client.json absent : l'app s'ouvre en démo seulement."; fi

identity=${PLI_IDENTITY:-$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')}
codesign --force --options runtime --entitlements Resources/Pli.entitlements --sign "${identity:--}" "$app" 2> .build/codesign.log || { cat .build/codesign.log; exit 1; }
codesign --verify --strict "$app"
echo "$PWD/$app"

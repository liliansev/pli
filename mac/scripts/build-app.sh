#!/bin/sh
# Assemble build/Pli.app. « build-app.sh debug » garde les outils d'essai, « build-app.sh livraison » fait la version à donner : puces Apple et Intel, mises à jour comprises.
set -e
cd "$(dirname "$0")/.."
mode=${1:-release}
app=build/Pli.app
demo=
entitlements=Resources/Pli.entitlements
case "$mode" in
  debug) app=build/debug/Pli.app ;;
  demo) mode=release; app=build/demo-pli.app; demo=app.pli.mac.demo ;;
  demo-debug) mode=debug; app=build/demo-debug/Pli.app; demo=app.pli.mac.demo.test ;;
esac
mkdir -p .build
arch=
feed=
if [ "$mode" = livraison ]; then
  mode=release; app=build/livraison/Pli.app; arch="--arch arm64 --arch x86_64"
  feed=${PLI_FEED:-$(plutil -extract feed raw maj.json 2> /dev/null)} || { echo 'maj.json absent : {"feed": "https://…/appcast.xml"}'; exit 1; }
fi
swift build -c "$mode" $arch --product Pli -j 4 > .build/app.log 2>&1 || { grep -E '(error|warning): ' .build/app.log | sort -u; exit 1; }
bin=$(swift build -c "$mode" $arch --show-bin-path)

# Si cette app est ouverte, l'ancienne version est mise de côté au lieu d'être effacée sous elle : elle tourne jusqu'à ce qu'on la quitte.
if pgrep -f "$PWD/$app/Contents/MacOS/Pli" > /dev/null; then old=.build/anciennes/$(date +%s); mkdir -p "$old"; mv "$app" "$old/"; else rm -rf "$app"; fi
# Une version mise de côté s'efface après deux jours, sauf si elle tourne encore. Seuls les dossiers nommés par une date en secondes sont visés ; lsof, car l'app garde son ancien chemin pour pgrep.
limite=$(($(date +%s) - 172800))
for old in .build/anciennes/[0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9]; do
  [ -d "$old" ] && [ ! -L "$old" ] && [ "${old##*/}" -lt "$limite" ] || continue
  [ -n "$(lsof -t +D "$old" 2> /dev/null)" ] || rm -rf "${old:?}"
done
mkdir -p "$app/Contents/MacOS" "$app/Contents/Frameworks" "$app/Contents/Resources/fr.lproj"
cp "$bin/Pli" "$app/Contents/MacOS/Pli"
install_name_tool -add_rpath @executable_path/../Frameworks "$app/Contents/MacOS/Pli" 2> /dev/null
ditto "$(find .build/artifacts -path '*macos-arm64_x86_64/Sparkle.framework' -type d | head -1)" "$app/Contents/Frameworks/Sparkle.framework"
cp -R "$bin/Pli_PliKit.bundle" "$app/Contents/Resources/"
cp Resources/Info.plist "$app/Contents/Info.plist"

# L'icône et la couleur d'accent ne changent presque jamais : on ne les refait que si leur source a bougé.
assets=.build/assets
icon=Resources/AppIcon.icon
if [ -n "$demo" ]; then
  # Le badge de la démo et ses caches ne doivent jamais passer dans une livraison.
  assets=.build/demo-assets
  icon=$assets/AppIcon.icon
  mkdir -p "$assets"
  ditto Resources/AppIcon.icon "$icon"
  cp Resources/Demo.svg "$icon/Assets/"
  sed '/"image-name" : "cachet.png"/i\
        { "image-name" : "Demo.svg", "name" : "Démo", "glass" : false },
' Resources/AppIcon.icon/icon.json > "$icon/icon.json"
fi
if [ ! -f "$assets/Assets.car" ] || [ -n "$(find "$icon" Resources/Assets.xcassets -newer "$assets/Assets.car" -type f)" ]; then
  mkdir -p "$assets"
  xcrun actool "$PWD/$icon" "$PWD/Resources/Assets.xcassets" --compile "$PWD/$assets" --platform macosx --minimum-deployment-target 14.0 \
    --app-icon AppIcon --output-partial-info-plist "$PWD/$assets/partial.plist" > "$assets/actool.log"
fi
cp "$assets/Assets.car" "$assets/AppIcon.icns" "$app/Contents/Resources/"

plist() { /usr/libexec/PlistBuddy -c "$1" "$app/Contents/Info.plist"; }
plist "Set :CFBundleVersion $(git rev-list --count HEAD)"
[ -z "$feed" ] || plist "Add :SUFeedURL string $feed"
# L'app d'essai a ses propres réglages, son propre nom, et ne répond pas aux liens mailto: à la place de l'autre.
if [ -n "$demo" ]; then
  entitlements=Resources/Demo.entitlements
  plist "Set :CFBundleIdentifier $demo"
  plist "Set :CFBundleName Démo Pli"
  plist "Set :CFBundleDisplayName Démo Pli"
  for key in CFBundleDocumentTypes CFBundleURLTypes NSUserActivityTypes UTExportedTypeDeclarations NSRemindersFullAccessUsageDescription SUPublicEDKey SURequireSignedFeed SUVerifyUpdateBeforeExtraction SUAllowsPackageUpdates SUEnableInstallerLauncherService SUEnableAutomaticChecks SUAutomaticallyUpdate SUScheduledCheckInterval; do
    plist "Delete :$key"
  done
elif [ "$mode" = debug ]; then plist "Set :CFBundleIdentifier app.pli.mac.essai"; plist "Set :CFBundleName Pli essai"; plist "Delete :CFBundleURLTypes"; fi
# L'identifiant Google reste hors du dépôt : {"client_id": "….apps.googleusercontent.com"}
if [ -z "$demo" ]; then
  if [ -f google-client.json ]; then plist "Add :PliGoogleClientID string $(plutil -extract client_id raw google-client.json)"
  else echo "google-client.json absent : l'app s'ouvre en démo seulement."; fi
fi

identity=${PLI_IDENTITY:-$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')}
# De l'intérieur vers l'extérieur, sous la même identité que Pli : macOS n'accepte qu'à cette condition qu'une app en remplace une autre.
sparkle=$app/Contents/Frameworks/Sparkle.framework
for part in Versions/B/XPCServices/Installer.xpc Versions/B/XPCServices/Downloader.xpc Versions/B/Autoupdate Versions/B/Updater.app .; do
  codesign --force --options runtime --preserve-metadata=entitlements --sign "${identity:--}" "$sparkle/$part" 2> .build/codesign.log || { cat .build/codesign.log; exit 1; }
done
codesign --force --options runtime --entitlements "$entitlements" --sign "${identity:--}" "$app" 2> .build/codesign.log || { cat .build/codesign.log; exit 1; }
codesign --verify --strict "$app"
echo "$PWD/$app"

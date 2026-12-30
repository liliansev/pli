#!/bin/sh
# Compile l'app pour le simulateur, en ne montrant que les erreurs et les avertissements du code de Pli. Rend le chemin de l'app.
# « build.sh device » compile et signe pour un vrai iPhone ; PHONE=identifiant vise celui-là, et l'ajoute au profil. « CONFIG=Release » pour la version à utiliser.
cd "$(dirname "$0")/.." || exit 1
# PLI_DEMO=1 choisit la cible isolée, sans configuration Google.
config=${CONFIG:-Debug}
scheme=Pli
[ "$PLI_DEMO" = 1 ] && scheme=DemoPli
place=iphonesimulator; goal='generic/platform=iOS Simulator'; more='ARCHS=arm64'
[ "$1" = device ] && { place=iphoneos; goal='generic/platform=iOS'; more='-allowProvisioningUpdates -allowProvisioningDeviceRegistration'; [ -n "$PHONE" ] && goal="id=$PHONE"; }
mkdir -p build
xcodebuild -jobs 3 -project Pli.xcodeproj -scheme "$scheme" -configuration "$config" -destination "$goal" -derivedDataPath build/DerivedData \
  CURRENT_PROJECT_VERSION="$(git rev-list --count HEAD)" COMPILER_INDEX_STORE_ENABLE=NO $more build > build/build.log 2>&1
status=$?
grep -E '(error|warning): ' build/build.log | grep -v 'appintentsmetadataprocessor' | sed "s#$PWD/##g" | cut -c1-300 | sort -u | head -60
[ $status = 0 ] && echo "$PWD/build/DerivedData/Build/Products/$config-$place/$scheme.app"
exit $status

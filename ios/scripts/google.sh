#!/bin/sh
# Écrit l'identifiant Google dans Config/Google.xcconfig, hors du dépôt. Sans lui, l'app s'ouvre en démo seulement.
# Usage : scripts/google.sh chemin/vers/google-client.json   ({"client_id": "….apps.googleusercontent.com"})
set -e
file=${1:?chemin de google-client.json}
cd "$(dirname "$0")/.."
printf 'PLI_GOOGLE_CLIENT_ID = %s\n' "$(plutil -extract client_id raw "$file")" > Config/Google.xcconfig
echo "Identifiant Google en place."

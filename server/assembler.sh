#!/usr/bin/env bash
# Assemble le zip « Spot web + serveur PHP » à déposer sur un hébergement.
#   server/assembler.sh build/web spot-web-serveur.zip
# Le site construit (flutter build web) + le dossier api/ + la notice.
# Jamais de config.php ni de cache dans le zip : chacun met ses propres clés.
set -euo pipefail
src=$(cd "$1" && pwd)
out=$(realpath -m "$2")
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cp -r "$src/." "$tmp/"
rm -f "$tmp/.nojekyll"
mkdir -p "$tmp/api/data"
cp "$here/api/index.php" "$here/api/verifier.inc.php" "$here/api/config.exemple.php" "$here/api/.htaccess" "$tmp/api/"
cp "$here/api/data/.htaccess" "$tmp/api/data/"
cp "$here/INSTALLER.txt" "$tmp/"
rm -f "$out"
(cd "$tmp" && zip -qr "$out" .)

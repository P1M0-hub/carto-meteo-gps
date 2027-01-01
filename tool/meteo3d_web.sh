#!/usr/bin/env bash
# Ajoute la météo 3D au site Spot web : <site>/meteo3d/index.html.
# La page est la même que dans l'appli (assets/meteo3d/meteo3d.html) ;
# MapLibre est lu dans les fichiers de l'appli web (assets/assets/meteo3d/).
# Usage : tool/meteo3d_web.sh build/web
set -euo pipefail
site="${1:?dossier du site web}"
# Règle pluie ou neige : les nombres de l'appli, lus dans son code.
rule() {
  local v
  v="$(sed -nE "s/^const $1 = ([0-9.]+);$/\1/p" lib/src/rain_snow.dart)"
  [ -n "$v" ] || { echo "$1 introuvable dans rain_snow.dart" >&2; exit 1; }
  echo "\"$1\":$v"
}
cm="$(rule snowCmPerMm)"; snow="$(rule onlySnowUpTo)"; rain="$(rule onlyRainFrom)"
mkdir -p "$site/meteo3d"
sed -e 's#<!--MAPLIBRE_CSS-->#<link rel="stylesheet" href="../assets/assets/meteo3d/maplibre-gl.css">#' \
    -e "s#<!--SPOT_RULES-->#<script>window.SPOT_RAIN_SNOW={$cm,$snow,$rain};</script>#" \
    -e 's#<!--MAPLIBRE_JS-->#<script src="../assets/assets/meteo3d/maplibre-gl.js"></script>#' \
    assets/meteo3d/meteo3d.html > "$site/meteo3d/index.html"
grep -q 'assets/assets/meteo3d/maplibre-gl.js' "$site/meteo3d/index.html"
grep -q 'SPOT_RAIN_SNOW={"snowCmPerMm"' "$site/meteo3d/index.html"

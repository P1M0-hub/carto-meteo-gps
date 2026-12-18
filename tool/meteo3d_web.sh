#!/usr/bin/env bash
# Ajoute la météo 3D au site Spot web : <site>/meteo3d/index.html.
# La page est la même que dans l'appli (assets/meteo3d/meteo3d.html) ;
# MapLibre est lu dans les fichiers de l'appli web (assets/assets/meteo3d/).
# Usage : tool/meteo3d_web.sh build/web
set -euo pipefail
site="${1:?dossier du site web}"
mkdir -p "$site/meteo3d"
sed -e 's#<!--MAPLIBRE_CSS-->#<link rel="stylesheet" href="../assets/assets/meteo3d/maplibre-gl.css">#' \
    -e 's#<!--MAPLIBRE_JS-->#<script src="../assets/assets/meteo3d/maplibre-gl.js"></script>#' \
    assets/meteo3d/meteo3d.html > "$site/meteo3d/index.html"
grep -q 'assets/assets/meteo3d/maplibre-gl.js' "$site/meteo3d/index.html"

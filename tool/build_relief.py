"""Prépare assets/neige/relief.webp : altitude des Alpes, un niveau pour 20 m.

Source : modèle numérique Copernicus GLO-90 (accès libre), réduit à environ
250 m, sur la même étendue Web Mercator que la carte de neige (grille.npz du
dépôt spot-versions, 4 pixels par case). Sert à affiner et à ombrer la carte.

Usage : build_relief.py etendue_ouest sud est nord sortie.webp
Dépendances : numpy pillow rasterio
"""

import os
import sys
from concurrent.futures import ThreadPoolExecutor

import numpy as np
import rasterio
import rasterio.errors
from PIL import Image
from rasterio.transform import from_bounds
from rasterio.warp import Resampling, reproject

L, H = 3840, 2400
os.environ.update(
    AWS_NO_SIGN_REQUEST="YES",
    GDAL_DISABLE_READDIR_ON_OPEN="EMPTY_DIR",
    GDAL_HTTP_MAX_RETRY="3",
)


def lire(case):
    lat, lon = case
    nom = f"Copernicus_DSM_COG_30_N{lat:02d}_00_E{lon:03d}_00_DEM"
    url = f"https://copernicus-dem-90m.s3.eu-central-1.amazonaws.com/{nom}/{nom}.tif"
    try:
        d = rasterio.open(f"/vsicurl/{url}")
    except rasterio.errors.RasterioIOError as e:
        # Cases entièrement en mer : elles n'existent pas.
        if "404" not in str(e):
            raise
        return None
    with d:
        h, l = d.height // 2, d.width // 2
        alt = d.read(1, out_shape=(h, l), resampling=Resampling.average)
        return alt, d.transform * d.transform.scale(d.width / l, d.height / h)


def main(ouest, sud, est, nord, sortie):
    vers = from_bounds(float(ouest), float(sud), float(est), float(nord), L, H)
    relief = np.zeros((H, L), "float32")
    cases = [(lat, lon) for lat in range(43, 49) for lon in range(4, 17)]
    with ThreadPoolExecutor(12) as p:
        for alt, depuis in filter(None, p.map(lire, cases)):
            tuile = np.full((H, L), np.nan, "float32")
            reproject(
                alt,
                tuile,
                src_transform=depuis,
                src_crs=4326,
                dst_transform=vers,
                dst_crs=3857,
                resampling=Resampling.bilinear,
                dst_nodata=np.nan,
            )
            vu = ~np.isnan(tuile)
            relief[vu] = tuile[vu]
    gris = np.clip(relief / 20, 0, 255).astype("uint8")
    Image.fromarray(gris).save(sortie, quality=70, method=6)


if __name__ == "__main__":
    main(*sys.argv[1:])

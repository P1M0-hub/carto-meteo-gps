#!/usr/bin/env python3
"""Construit les contours des stations de ski (assets/stations).

Source : pistes d'OpenSkiMap.org (OpenSkiData), d'après OpenStreetMap et
Skimap.org. Licence ODbL : le fichier produit reste sous cette licence (voir
assets/stations/LICENCE.txt). Au plus un téléchargement par jour.

Le contour d'une station entoure ses pistes de descente en service, à
250 m près : une piste large et ses abords, sans les longues zones vides
d'un domaine étendu.

Sortie : assets/stations/stations.tsv.gz, une ligne par station :
    nom \\t contours (« encoded polyline » à 4 décimales, séparés par un espace)

Usage : python3 tool/build_ski_areas.py runs.geojson
Fichier : https://tiles.openskimap.org/geojson/runs.geojson (900 Mo)
Demande shapely.
"""

import gzip
import json
import math
import os
import sys
from collections import defaultdict

from shapely.affinity import affine_transform
from shapely.geometry import shape
from shapely.ops import unary_union

OUT = os.path.join(os.path.dirname(__file__), '../assets/stations/stations.tsv.gz')
# Ouest, sud, est, nord : montagnes d'Europe, des Pyrénées à l'Autriche.
BOX = (-2, 42, 17, 49)
MARGIN = 250  # m autour des pistes
CLOSE = 150  # m : trous et fentes comblés
SIMPLIFY = 30  # m
LAT_M = 111320


def features(path):
    """Une entité par ligne dans les fichiers d'OpenSkiMap."""
    with open(path, encoding='utf-8') as f:
        for line in f:
            line = line.strip().strip(',')
            if line.startswith('{"geometry"'):
                yield json.loads(line)


def first(c):
    while isinstance(c[0], list):
        c = c[0]
    return c


def polyline(points):
    """« Encoded polyline » de Google, à 4 décimales (environ 10 m)."""
    out, last = [], (0, 0)
    for lat, lon in points:
        p = (round(lat * 1e4), round(lon * 1e4))
        for v in (p[0] - last[0], p[1] - last[1]):
            v = ~(v << 1) if v < 0 else v << 1
            while v >= 32:
                out.append(chr((32 | v & 31) + 63))
                v >>= 5
            out.append(chr(v + 63))
        last = p
    return ''.join(out)


def main(path):
    runs, names = defaultdict(list), {}
    for x in features(path):
        p = x['properties']
        lon, lat = first(x['geometry']['coordinates'])[:2]
        if (not (BOX[0] <= lon <= BOX[2] and BOX[1] <= lat <= BOX[3])
                or 'downhill' not in p.get('uses', [])
                or p.get('status') != 'operating'):
            continue
        for a in p.get('skiAreas') or []:
            a = a['properties']
            if 'downhill' in a.get('activities', []) and a.get('status') == 'operating':
                runs[a['id']].append(shape(x['geometry']))
                names[a['id']] = a.get('name') or ''
    lines = []
    for i, shapes in runs.items():
        lat0 = shapes[0].centroid.y
        kx = LAT_M * math.cos(math.radians(lat0))
        u = unary_union([
            affine_transform(s, [kx, 0, 0, LAT_M, 0, 0])
            .simplify(10).buffer(MARGIN, quad_segs=2) for s in shapes])
        u = u.buffer(CLOSE, quad_segs=2).buffer(-CLOSE, quad_segs=2).simplify(SIMPLIFY)
        # Contour extérieur seul : un trou reste entouré de pistes.
        rings = [polyline([(y / LAT_M, x / kx) for x, y in g.exterior.coords[:-1]])
                 for g in getattr(u, 'geoms', [u])]
        lines.append(names[i].replace('\t', ' ').strip() + '\t' + ' '.join(rings))
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    with open(OUT, 'wb') as f:
        f.write(gzip.compress(('\n'.join(sorted(lines)) + '\n').encode(), 9, mtime=0))
    print(len(lines), 'stations,', sum(1 for l in lines if l[0] == '\t'), 'sans nom,',
          os.path.getsize(OUT), 'octets')


if __name__ == '__main__':
    main(sys.argv[1])

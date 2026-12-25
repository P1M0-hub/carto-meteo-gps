#!/usr/bin/env python3
"""Pays des modes Pimotatique, sur une grille de 0,1° (environ 10 km).

Chaque case prend le pays de la localité la plus proche de son centre, à
moins de 40 km, d'après la base des lieux (assets/places/places.tsv.gz,
voir build_places.py). Écrit lib/src/country_grid.dart.

    python3 tool/build_country_grid.py
"""
import gzip
import math
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
# Petits pays rattachés à un voisin dont les modèles les couvrent.
CODES = {'FR': 'fr', 'MC': 'fr', 'AD': 'fr', 'CH': 'ch', 'LI': 'ch',
         'IT': 'it', 'SM': 'it', 'VA': 'it', 'AT': 'at', 'NO': 'no'}
LAT0, LAT1, LON0, LON1 = 350, 715, -60, 320
MAX_KM = 40

bins = defaultdict(list)
with gzip.open(ROOT / 'assets/places/places.tsv.gz', 'rt', encoding='utf-8') as f:
    for line in f:
        c = line.rstrip('\n').split('\t')
        if len(c) >= 6:
            la, lo = float(c[1]), float(c[2])
            bins[math.floor(la * 2), math.floor(lo * 2)].append((la, lo, c[3]))


def country(la, lo):
    k = math.cos(math.radians(la))
    best, code = MAX_KM, None
    i, j, w = math.floor(la * 2), math.floor(lo * 2), math.ceil(0.36 / k * 2)
    for a in range(i - 1, i + 2):
        for b in range(j - w, j + w + 1):
            for pla, plo, c in bins.get((a, b), ()):
                d = 111.2 * math.hypot(pla - la, (plo - lo) * k)
                if d < best:
                    best, code = d, c
    return CODES.get(code)


rows = []
for i in range(LAT0, LAT1):
    runs = []
    for j in range(LON0, LON1):
        c = country((i + .5) / 10, (j + .5) / 10)
        if c is None:
            continue
        if runs and runs[-1][0] == c and runs[-1][1] + runs[-1][2] == j:
            runs[-1][2] += 1
        else:
            runs.append([c, j, 1])
    if runs:
        rows.append(f"  {i}: '{' '.join(f'{c}{j}+{n}' for c, j, n in runs)}',")

(ROOT / 'lib/src/country_grid.dart').write_text(f'''// Fichier produit par tool/build_country_grid.py : ne pas modifier à la main.

import 'package:latlong2/latlong.dart';

/// Pays d'un point parmi ceux des modes Pimotatique (fr, ch, it, at, no), à
/// environ 10 km près ; null ailleurs. Sans réseau.
String? pimoCountryAt(LatLng p) {{
  final row = _rows[(p.latitude * 10).floor()];
  if (row == null) return null;
  final x = (p.longitude * 10).floor();
  for (final run in row.split(' ')) {{
    final plus = run.indexOf('+');
    final from = int.parse(run.substring(2, plus));
    if (x >= from && x < from + int.parse(run.substring(plus + 1))) {{
      return run.substring(0, 2);
    }}
  }}
  return null;
}}

/// Par dixième de degré de latitude : pays, première case, nombre de cases.
const _rows = {{
{chr(10).join(rows)}
}};
''', encoding='utf-8')

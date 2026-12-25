#!/usr/bin/env python3
"""Construit la liste des sommets Camptocamp de la recherche hors ligne.

Source : points de passage « sommet » de camptocamp.org, lus par son API
publique. Licence CC BY-SA 3.0 : le fichier produit reste sous cette
licence, séparé des autres lieux (voir assets/places/LICENCE-sommets.txt).

Sortie : assets/places/sommets.tsv.gz, une ligne par sommet, triée par
altitude décroissante :
    nom \t lat \t lon \t pays \t région \t altitude \t autres noms (|)

Usage : python3 tool/build_summits.py [dossier_de_cache]
"""

import gzip
import json
import math
import os
import re
import sys
import time
import urllib.parse
import urllib.request

from build_places import cached, fold, log

API = 'https://api.camptocamp.org/waypoints'
PAGE = 100
# L'API ne donne pas plus de 10 000 résultats par recherche : on découpe par
# tranches d'altitude (bornes comprises).
MAX_RESULTS = 10000
LANGS = ['fr', 'it', 'de', 'en', 'es', 'ca', 'eu', 'sl', 'zh']


def ask(**params):
    url = API + '?' + urllib.parse.urlencode({'wtyp': 'summit', **params})
    req = urllib.request.Request(url, headers={'User-Agent': 'Spot'})
    for i in range(4):
        try:
            with urllib.request.urlopen(req, timeout=60) as r:
                return json.load(r)
        except OSError as e:  # réseau capricieux : on réessaie
            if i == 3:
                raise
            log('  nouvel essai', e)
            time.sleep(2 ** (i + 1))


def slim(d):
    """Ce qui sert à la recherche, sans le reste de la fiche."""
    def titles(o):
        return {x['lang']: x['title'] for x in o['locales']}

    geom = (d.get('geometry') or {}).get('geom')
    return {
        'id': d['document_id'],
        'titles': titles(d),
        'xy': json.loads(geom)['coordinates'][:2] if geom else None,
        'ele': d.get('elevation'),
        'areas': [(a['area_type'], titles(a)) for a in d.get('areas') or []],
    }


def fetch():
    total = ask(limit=1)['total']
    log('Camptocamp :', total, 'sommets')
    out = {}

    def walk(lo, hi):
        walt = f'{lo},{hi}'
        first = ask(limit=PAGE, offset=0, walt=walt)
        if first['total'] > MAX_RESULTS:
            mid = (lo + hi) // 2
            walk(lo, mid)
            walk(mid + 1, hi)
            return
        docs = first['documents']
        for d in docs:
            out[d['document_id']] = slim(d)
        for start in range(PAGE, first['total'], PAGE):
            for d in ask(limit=PAGE, offset=start, walt=walt)['documents']:
                out[d['document_id']] = slim(d)
            time.sleep(0.2)  # on ménage l'API
        log(f'  {lo} à {hi} m :', len(out), 'au total')

    walk(-500, 9000)
    if len(out) < total * 0.99:
        raise SystemExit(f'Liste incomplète : {len(out)} sur {total}')
    return json.dumps(list(out.values()), ensure_ascii=False).encode('utf-8')


def best(titles):
    for lang in LANGS:
        if titles.get(lang):
            return titles[lang]
    return next(iter(titles.values()), '')


def main():
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    cache = sys.argv[1] if len(sys.argv) > 1 else os.path.join(
        root, 'build', 'places-cache')
    os.makedirs(cache, exist_ok=True)
    rows = []
    for d in json.loads(cached(cache, 'c2c-sommets.json', fetch)):
        name = best(d['titles']).strip()
        if not name or not d['xy']:
            continue
        x, y = d['xy']  # Mercator (EPSG:3857)
        lon = math.degrees(x / 6378137)
        lat = math.degrees(2 * math.atan(math.exp(y / 6378137)) - math.pi / 2)
        areas = {}
        for kind, titles in d['areas']:
            areas.setdefault(kind, []).append(best(titles))
        region = (areas.get('admin_limits') or areas.get('range') or [''])[0]
        alts, seen = [], {fold(name)}
        for t in d['titles'].values():
            # « Broad Peak / Falchan-Kangri », « K2 - Chogori » : chaque nom
            # compte aussi seul.
            for a in [t, *re.split(r' [/-] ', t)]:
                a = a.strip()
                if a and fold(a) not in seen:
                    seen.add(fold(a))
                    alts.append(a)
        rows.append((name, lat, lon, ' / '.join(areas.get('country', [])),
                     region, d['ele'], alts))
    rows.sort(key=lambda r: (-(r[5] or 0), r[0], r[1], r[2]))

    def clean(s):
        return s.replace('\t', ' ').replace('\n', ' ').replace('|', '/')

    body = ''.join(
        '\t'.join([
            clean(n), f'{lat:.4f}', f'{lon:.4f}', clean(country),
            clean(region), '' if ele is None else str(round(ele)),
            '|'.join(clean(a) for a in alts),
        ]) + '\n'
        for n, lat, lon, country, region, ele, alts in rows
    ).encode('utf-8')
    dest = os.path.join(root, 'assets', 'places', 'sommets.tsv.gz')
    # mtime=0 : mêmes données, même fichier.
    with open(dest, 'wb') as f:
        with gzip.GzipFile(filename='', fileobj=f, mode='wb', compresslevel=9,
                           mtime=0) as g:
            g.write(body)
    log(len(rows), 'sommets,', os.path.getsize(dest) // 1024, 'Ko compressés')


if __name__ == '__main__':
    main()

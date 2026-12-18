#!/usr/bin/env python3
"""Construit la base des lieux de la recherche hors ligne de Spot.

Sources :
- France, détaillée : IGN (Géoplateforme, licence ouverte Etalab 2.0).
  Toutes les communes (ADMIN EXPRESS, chef-lieu et population) et les
  hameaux, lieux-dits habités et quartiers de la BD TOPO d'importance 1 à 3.
- Suisse et Italie, détaillées : GeoNames (licence CC BY 4.0), tous les
  lieux habités (villes, villages, hameaux, quartiers).
- Reste de l'Europe : GeoNames « cities500 », localités de 500 habitants
  ou plus.

Sortie : assets/places/places.tsv.gz, une ligne par lieu, triée par
population décroissante :
    nom \t lat \t lon \t pays (ISO) \t région \t population \t autres noms (|)

Usage : python3 tool/build_places.py [dossier_de_cache]
"""

import csv
import gzip
import io
import math
import os
import re
import sys
import unicodedata
import urllib.parse
import urllib.request
import zipfile
from concurrent.futures import ThreadPoolExecutor

WFS = 'https://data.geopf.fr/wfs/ows'
ADMIN = 'ADMINEXPRESS-COG.2026'
PAGE = 5000

# Pays d'Europe (la France vient de l'IGN). La Russie et la Turquie,
# surtout hors d'Europe, ne sont pas incluses.
EUROPE = set(
    'AD AL AT AX BA BE BG BY CH CY CZ DE DK EE ES FI FO GB GG GI GR HR HU '
    'IE IM IS IT JE LI LT LU LV MC MD ME MK MT NL NO PL PT RO RS SE SI SJ '
    'SK SM UA VA XK'.split()
)

# Régions italiennes (codes admin1 de GeoNames).
IT_REGIONS = {
    '01': 'Abruzzes', '02': 'Basilicate', '03': 'Calabre', '04': 'Campanie',
    '05': 'Émilie-Romagne', '06': 'Frioul-Vénétie julienne', '07': 'Latium',
    '08': 'Ligurie', '09': 'Lombardie', '10': 'Marches', '11': 'Molise',
    '12': 'Piémont', '13': 'Pouilles', '14': 'Sardaigne', '15': 'Sicile',
    '16': 'Toscane', '17': 'Trentin-Haut-Adige', '18': 'Ombrie',
    '19': 'Vallée d\'Aoste', '20': 'Vénétie',
}

# Cantons suisses (codes admin1 de GeoNames).
CH_CANTONS = {
    'AG': 'Argovie', 'AI': 'Appenzell Rhodes-Intérieures',
    'AR': 'Appenzell Rhodes-Extérieures', 'BE': 'Berne',
    'BL': 'Bâle-Campagne', 'BS': 'Bâle-Ville', 'FR': 'Fribourg',
    'GE': 'Genève', 'GL': 'Glaris', 'GR': 'Grisons', 'JU': 'Jura',
    'LU': 'Lucerne', 'NE': 'Neuchâtel', 'NW': 'Nidwald', 'OW': 'Obwald',
    'SG': 'Saint-Gall', 'SH': 'Schaffhouse', 'SO': 'Soleure', 'SZ': 'Schwytz',
    'TG': 'Thurgovie', 'TI': 'Tessin', 'UR': 'Uri', 'VD': 'Vaud',
    'VS': 'Valais', 'ZG': 'Zoug', 'ZH': 'Zurich',
}

DETAILED = ['CH', 'IT']

csv.field_size_limit(1 << 30)


def log(*a):
    print(*a, file=sys.stderr, flush=True)


def get(url, params=None, retries=4):
    if params:
        url += '?' + urllib.parse.urlencode(params)
    for i in range(retries):
        try:
            with urllib.request.urlopen(url, timeout=120) as r:
                return r.read()
        except Exception as e:  # réseau capricieux : on réessaie
            if i == retries - 1:
                raise
            log('  nouvel essai', e)


def cached(cache, name, fetch):
    path = os.path.join(cache, name)
    if not os.path.exists(path):
        data = fetch()
        with open(path + '.tmp', 'wb') as f:
            f.write(data)
        os.replace(path + '.tmp', path)
    with open(path, 'rb') as f:
        return f.read()


def wfs_csv(cache, name, layer, props, cql=None, sort=None):
    """Toute une couche WFS en CSV, par pages de 5000 (4 à la fois)."""

    def page(start):
        p = {
            'service': 'WFS', 'version': '2.0.0', 'request': 'GetFeature',
            'typeNames': layer, 'outputFormat': 'csv', 'count': PAGE,
            'startIndex': start, 'propertyName': ','.join(props),
            'sortBy': sort or props[0],
        }
        if cql:
            p['CQL_FILTER'] = cql
        return get(WFS, p)

    def fetch():
        p = {
            'service': 'WFS', 'version': '2.0.0', 'request': 'GetFeature',
            'typeNames': layer, 'resultType': 'hits',
        }
        if cql:
            p['CQL_FILTER'] = cql
        hits = get(WFS, p).decode()
        n = int(re.search(r'numberMatched="(\d+)"', hits).group(1))
        log(f'IGN {layer} : {n} objets')
        with ThreadPoolExecutor(4) as ex:
            parts = list(ex.map(page, range(0, n, PAGE)))
        out = [parts[0].decode('utf-8')]
        for b in parts[1:]:
            out.append(b.decode('utf-8').split('\n', 1)[1])
        return ''.join(out).encode('utf-8')

    text = cached(cache, name, fetch).decode('utf-8')
    return list(csv.DictReader(io.StringIO(text)))


def point(wkt):
    # « POINT (lat lon) » : ordre des axes d'EPSG:4326 en WFS 2.0.
    a, b = wkt[wkt.index('(') + 1:wkt.index(')')].split()
    return float(a), float(b)


def fold(s):
    s = unicodedata.normalize('NFD', s.lower())
    s = ''.join(c for c in s if unicodedata.category(c) != 'Mn')
    return re.sub(r"[\s\-'’]+", ' ', s).strip()


def km(a, b):
    dy = (a[0] - b[0]) * 111.2
    dx = (a[1] - b[1]) * 111.2 * math.cos(math.radians(a[0]))
    return math.hypot(dx, dy)


def cap(name):
    """« les Praz de Chamonix » → « Les Praz de Chamonix »."""
    return name[:1].upper() + name[1:] if name else name


def france(cache):
    deps = {
        r['code_insee']: r['nom_officiel']
        for r in wfs_csv(cache, 'ign-departements.csv', f'{ADMIN}:departement',
                         ['code_insee', 'nom_officiel'])
    }
    communes = {
        r['code_insee']: r
        for r in wfs_csv(cache, 'ign-communes.csv', f'{ADMIN}:commune',
                         ['code_insee', 'nom_officiel', 'population',
                          'code_insee_du_departement'])
    }
    chefs = wfs_csv(cache, 'ign-chefs-lieux.csv',
                    f'{ADMIN}:chef_lieu_de_commune',
                    ['code_insee_de_la_commune', 'geometrie'])
    out = []
    grid = {}  # case de 0,1° → communes, pour trouver la plus proche
    for r in chefs:
        c = communes.get(r['code_insee_de_la_commune'])
        if not c:
            continue
        lat, lon = point(r['geometrie'])
        dep = deps.get(c['code_insee_du_departement'], '')
        p = {
            'name': c['nom_officiel'], 'lat': lat, 'lon': lon, 'cc': 'FR',
            'region': dep, 'pop': int(c['population'] or 0), 'alts': [],
        }
        out.append(p)
        grid.setdefault((round(lat * 10), round(lon * 10)), []).append(p)
    log('France :', len(out), 'communes')

    zones = wfs_csv(
        cache, 'ign-zones-habitation.csv', 'BDTOPO_V3:zone_d_habitation',
        ['cleabs', 'toponyme', 'nature', 'importance'],
        cql="importance IN ('1','2','3') AND nature IN "
            "('Lieu-dit habité','Quartier') AND toponyme IS NOT NULL",
    )
    zones = {z['cleabs']: z for z in zones}
    pts = wfs_csv(
        cache, 'ign-toponymie-habitation.csv', 'BDTOPO_V3:toponymie',
        ['cleabs_de_l_objet', 'geometrie'],
        cql="classe_de_l_objet='Zone d''habitation'",
    )
    seen = set()
    n = 0
    for r in pts:
        z = zones.get(r['cleabs_de_l_objet'])
        if not z or z['cleabs'] in seen:
            continue
        seen.add(z['cleabs'])
        lat, lon = point(r['geometrie'])
        name = cap(z['toponyme'].strip())
        # Commune la plus proche : pour situer le hameau, et pour ne pas
        # doubler le bourg qui porte le nom de la commune.
        best, bd = None, 1e9
        gy, gx = round(lat * 10), round(lon * 10)
        for dy in (-1, 0, 1):
            for dx in (-1, 0, 1):
                for c in grid.get((gy + dy, gx + dx), ()):
                    d = km((lat, lon), (c['lat'], c['lon']))
                    if d < bd:
                        best, bd = c, d
        if best is None:
            continue
        if fold(best['name']) == fold(name) and bd < 3:
            continue
        out.append({
            'name': name, 'lat': lat, 'lon': lon, 'cc': 'FR',
            'region': best['region'], 'pop': 0,
            'alts': [],
        })
        n += 1
    log('France :', n, 'hameaux et quartiers')
    return out


_LATIN = re.compile(r"^[A-Za-zÀ-ɏ][A-Za-zÀ-ɏ .'’\-]+$")

GEONAMES = 'https://download.geonames.org/export/dump/'
# Lieux habités qui n'existent plus ou ne sont pas des localités.
SKIP_CODES = {'PPLH', 'PPLQ', 'PPLW', 'PPLCH'}

_ADMIN_PREFIX = re.compile(
    r"^(Città metropolitana di |Città Metropolitana di "
    r"|Provincia autonoma di |Provincia Autonoma di "
    r"|Provincia (di |del |dell'|della |dei |degli )"
    r"|Libero consorzio comunale di |Libero Consorzio Comunale di "
    r"|Metropolitan City of |Province of )"
)


def geonames(cache, name):
    return cached(cache, 'geonames-' + name.replace('/', '-'),
                  lambda: get(GEONAMES + name))


def geonames_rows(cache, name, inner=None):
    data = geonames(cache, name)
    if inner:
        with zipfile.ZipFile(io.BytesIO(data)) as z:
            data = z.read(inner)
    for line in data.decode('utf-8').split('\n'):
        if line and not line.startswith('#'):
            yield line.split('\t')


def alt_names(name, raw):
    """Autres noms utiles pour chercher (Turin, Coire, Cervinia…) :
    alphabet latin, commençant par une majuscule, sans codes d'aéroport."""
    alts, folded = [], {fold(name)}
    for a in raw.split(','):
        a = a.strip()
        if (len(a) < 3 or a.isupper() or not a[0].isupper()
                or not _LATIN.match(a) or fold(a) in folded):
            continue
        folded.add(fold(a))
        alts.append(a)
    return alts[:8]


def french_names(cache, cc):
    """Noms français des lieux d'un pays (Genève, Turin, Munich…), par
    identifiant GeoNames."""
    best = {}
    # 0 id, 1 id du lieu, 2 langue, 3 nom, 4 préféré, 5 court,
    # 6 familier, 7 historique.
    for r in geonames_rows(cache, f'alternatenames/{cc}.zip', f'{cc}.txt'):
        if len(r) < 8 or r[2] != 'fr' or r[6] == '1' or r[7] == '1':
            continue
        rank = (r[4] == '1', r[5] != '1')
        if r[1] not in best or rank > best[r[1]][0]:
            best[r[1]] = (rank, r[3].strip())
    return {k: v[1] for k, v in best.items()}


def europe(cache):
    """GeoNames : Suisse et Italie détaillées (tous les lieux habités),
    reste de l'Europe à partir de 500 habitants (cities500)."""
    a1 = {r[0]: r[1] for r in geonames_rows(cache, 'admin1CodesASCII.txt')}
    a2 = {r[0]: _ADMIN_PREFIX.sub('', r[1]).strip()
          for r in geonames_rows(cache, 'admin2Codes.txt')}

    def region(r):
        # Colonnes : 8 pays, 10 admin1, 11 admin2.
        cc = r[8]
        if cc == 'CH':
            return CH_CANTONS.get(r[10], '')
        if cc == 'IT':
            return a2.get(f'{cc}.{r[10]}.{r[11]}') or IT_REGIONS.get(r[10], '')
        return a1.get(f'{cc}.{r[10]}', '')

    fr = {}
    for cc in sorted(EUROPE):
        fr.update(french_names(cache, cc))

    def place(r):
        # 0 id, 1 nom, 2 nom ascii, 3 autres noms, 4 lat, 5 lon, 6 classe,
        # 7 code, 8 pays, …, 14 population.
        # Nom français s'il existe (Genève, Turin…), sinon le nom GeoNames.
        name = fr.get(r[0]) or r[1].strip()
        return {
            'name': name, 'lat': float(r[4]), 'lon': float(r[5]),
            'cc': r[8], 'region': region(r), 'pop': int(r[14] or 0),
            'alts': alt_names(name, r[1] + ',' + r[3]),
        }

    out = []
    for cc in DETAILED:
        n = 0
        for r in geonames_rows(cache, f'{cc}.zip', f'{cc}.txt'):
            if r[6] == 'P' and r[7] not in SKIP_CODES and r[8] == cc:
                out.append(place(r))
                n += 1
        log(f'{cc} :', n, 'lieux habités')
    n = 0
    for r in geonames_rows(cache, 'cities500.zip', 'cities500.txt'):
        if (r[8] in EUROPE and r[8] not in DETAILED and r[7] not in SKIP_CODES
                and int(r[14] or 0) >= 500):
            out.append(place(r))
            n += 1
    log('Reste de l\'Europe :', n, 'localités')
    return out


def main():
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    cache = sys.argv[1] if len(sys.argv) > 1 else os.path.join(
        root, 'build', 'places-cache')
    os.makedirs(cache, exist_ok=True)
    out = france(cache) + europe(cache)
    out.sort(key=lambda p: (-p['pop'], p['name']))

    def clean(s):
        return s.replace('\t', ' ').replace('\n', ' ').replace('|', '/')

    body = ''.join(
        '\t'.join([
            clean(p['name']), f"{p['lat']:.4f}", f"{p['lon']:.4f}", p['cc'],
            clean(p['region']), str(p['pop']),
            '|'.join(clean(a) for a in p['alts']),
        ]) + '\n'
        for p in out
    ).encode('utf-8')
    dest = os.path.join(root, 'assets', 'places', 'places.tsv.gz')
    os.makedirs(os.path.dirname(dest), exist_ok=True)
    # mtime=0 : mêmes données, même fichier.
    with open(dest, 'wb') as f:
        with gzip.GzipFile(fileobj=f, mode='wb', compresslevel=9,
                           mtime=0) as g:
            g.write(body)
    log(len(out), 'lieux,', len(body) // 1024, 'Ko bruts,',
        os.path.getsize(dest) // 1024, 'Ko compressés')


if __name__ == '__main__':
    main()

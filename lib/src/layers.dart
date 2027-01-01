import 'package:latlong2/latlong.dart';

import 'country_grid.dart';

/// Fonds de carte disponibles. Toutes les URL ont été vérifiées dans la
/// documentation officielle des fournisseurs (décembre 2026).
class BaseLayer {
  const BaseLayer({
    required this.id,
    required this.name,
    required this.urlTemplate,
    required this.attribution,
    this.maxNativeZoom = 18,
  });

  final String id;
  final String name;
  final String urlTemplate;
  final String attribution;
  final int maxNativeZoom;
}

// IGN Géoplateforme : WMTS public, sans clé, Licence Ouverte 2.0.
String _ign(String layer, String format) =>
    'https://data.geopf.fr/wmts?SERVICE=WMTS&REQUEST=GetTile&VERSION=1.0.0'
    '&LAYER=$layer&STYLE=normal&TILEMATRIXSET=PM&FORMAT=$format'
    '&TILEMATRIX={z}&TILEROW={y}&TILECOL={x}';

// swisstopo : service XYZ (EPSG:3857) de geo.admin.ch, gratuit (OGD).
String _swisstopo(String layer, String ext) =>
    'https://wmts.geo.admin.ch/1.0.0/$layer/default/current/3857/{z}/{x}/{y}.$ext';

final List<BaseLayer> allBaseLayers = [
  BaseLayer(
    id: 'swisstopo',
    name: 'Swisstopo – carte nationale',
    urlTemplate: _swisstopo('ch.swisstopo.pixelkarte-farbe', 'jpeg'),
    attribution: '© swisstopo',
    maxNativeZoom: 18,
  ),
  BaseLayer(
    id: 'swissimage',
    name: 'Swisstopo – photo aérienne',
    urlTemplate: _swisstopo('ch.swisstopo.swissimage', 'jpeg'),
    attribution: '© swisstopo',
    maxNativeZoom: 19,
  ),
  const BaseLayer(
    id: 'opentopomap',
    name: 'OpenTopoMap',
    urlTemplate: 'https://tile.opentopomap.org/{z}/{x}/{y}.png',
    attribution:
        '© OpenStreetMap contributors, SRTM | © OpenTopoMap (CC-BY-SA)',
    maxNativeZoom: 17,
  ),
  BaseLayer(
    id: 'swisstopo_hiver',
    name: 'Swisstopo – carte d\'hiver',
    urlTemplate: _swisstopo('ch.swisstopo.pixelkarte-farbe-winter', 'jpeg'),
    attribution: '© swisstopo',
    maxNativeZoom: 18,
  ),
  // basemap.at (Autriche), CC BY 4.0. Ordre z/y/x propre à ce service.
  const BaseLayer(
    id: 'basemap_at',
    name: 'basemap.at – Autriche',
    urlTemplate: 'https://mapsneu.wien.gv.at/basemap/geolandbasemap/normal/google3857/{z}/{y}/{x}.png',
    attribution: '© basemap.at (CC BY 4.0)',
    maxNativeZoom: 19,
  ),
  const BaseLayer(
    id: 'basemap_at_relief',
    name: 'basemap.at – relief (Autriche)',
    urlTemplate: 'https://mapsneu.wien.gv.at/basemap/bmapgelaende/grau/google3857/{z}/{y}/{x}.jpeg',
    attribution: '© basemap.at (CC BY 4.0)',
    maxNativeZoom: 17,
  ),
  BaseLayer(
    id: 'ign_plan',
    name: 'IGN – Plan IGN',
    urlTemplate: _ign('GEOGRAPHICALGRIDSYSTEMS.PLANIGNV2', 'image/png'),
    attribution: '© IGN – Géoplateforme',
    maxNativeZoom: 19,
  ),
  BaseLayer(
    id: 'ign_ortho',
    name: 'IGN – photo aérienne',
    urlTemplate: _ign('ORTHOIMAGERY.ORTHOPHOTOS', 'image/jpeg'),
    attribution: '© IGN – Géoplateforme',
    maxNativeZoom: 19,
  ),
];

BaseLayer baseLayer(String id) => allBaseLayers.firstWhere((l) => l.id == id);

/// Le Plan IGN est-il assez détaillé à cet endroit ? Hors de France, il
/// s'arrête tôt (points testés le 1er janvier 2027 : zoom 10 à Milan et
/// Zurich, 8 à Innsbruck, 7 à Bergen), et la mer reste blanche.
bool ignPlanCovers(LatLng center, double zoom) =>
    zoom <=
    switch (pimoCountryAt(center)) {
      'fr' => double.infinity,
      'ch' || 'it' => 10,
      _ => 7.5,
    };

/// Surcouche transparente proposée sous un fond de carte.
class MapOverlay {
  const MapOverlay(this.id, this.name, this.urlTemplate, this.maxNativeZoom);
  final String id;
  final String name;
  final String urlTemplate;
  final int maxNativeZoom;
}

/// Surcouches swisstopo (Suisse), affichées sur les fonds swisstopo.
final List<MapOverlay> swissOverlays = [
  MapOverlay(
    'ch_chemins',
    'Les chemins',
    _swisstopo('ch.swisstopo.swisstlm3d-wanderwege', 'png'),
    18,
  ),
  MapOverlay(
    'ch_remontees',
    'Les remontées mécaniques',
    _swisstopo('ch.swisstopo.bahnen-winter', 'png'),
    18,
  ),
  MapOverlay(
    'ch_skirando',
    'Les itinéraires de ski de rando',
    _swisstopo('ch.swisstopo-karto.skitouren', 'png'),
    17,
  ),
];

/// Surcouche des chemins balisés (Waymarked Trails, données OSM, CC BY-SA),
/// affichée sur OpenTopoMap.
const List<MapOverlay> openTopoOverlays = [
  MapOverlay(
    'otm_chemins',
    'Les chemins balisés',
    'https://tile.waymarkedtrails.org/hiking/{z}/{x}/{y}.png',
    18,
  ),
];

/// Surcouches proposées pour un fond donné.
List<MapOverlay> overlaysFor(String baseId) => baseId.startsWith('swiss')
    ? swissOverlays
    : baseId == 'opentopomap'
    ? openTopoOverlays
    : const [];

/// Surcouches des pentes (transparentes), gratuites :
/// - IGN : pentes > 30° en zone de montagne (France), zoom max 16.
/// - swisstopo : pentes > 30° (Suisse), zoom max 17.
final String ignSlopesOverlay = _ign(
  'GEOGRAPHICALGRIDSYSTEMS.SLOPES.MOUNTAIN',
  'image/png',
);
final String swissSlopesOverlay = _swisstopo(
  'ch.swisstopo.hangneigung-ueber_30',
  'png',
);

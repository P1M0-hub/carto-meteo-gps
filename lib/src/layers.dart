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

/// Surcouche transparente : chemins de randonnée suisses.
final String swissHikingOverlay = _swisstopo(
  'ch.swisstopo.swisstlm3d-wanderwege',
  'png',
);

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

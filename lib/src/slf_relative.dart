import 'dart:convert';
import 'dart:ui' show Color;

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

/// Carte officielle de la hauteur de neige relative du SLF (Suisse).
///
/// Même carte que sur slf.ch et White Risk : modèle de neige du SLF (OSHD,
/// maille de 1 km, recalé chaque jour sur ~440 stations SLF et MétéoSuisse),
/// comparé à la moyenne 1991–2020 du même jour. Pas de valeur là où la
/// moyenne est sous 10 cm. Publiée du 1er novembre au 30 juin vers 7 h.
/// Données CC BY 4.0.

const slfRelativeAttribution = 'Neige relative Suisse : SLF (CC BY 4.0)';
const _url =
    'https://snow-maps-hsrel.slf.ch/public/hsrel/map/HSREL/current/geojson';

/// Une classe de la carte : toutes les zones à [value] % ou plus.
class SlfRelativeBand {
  SlfRelativeBand(this.value, this.color, this.polygons);
  final int value;
  final Color color;

  /// Polygones : contour extérieur puis trous éventuels.
  final List<List<List<LatLng>>> polygons;
}

class SlfRelativeMap {
  SlfRelativeMap(this.bands, this.validAt);

  /// Classes de la plus basse à la plus haute : elles s'emboîtent, la plus
  /// haute qui contient un point donne sa classe.
  final List<SlfRelativeBand> bands;
  final DateTime? validAt;

  /// Classe (en %) au point, ou null hors de la carte.
  int? valueAt(LatLng p) {
    int? v;
    for (final b in bands) {
      for (final poly in b.polygons) {
        if (_inRing(p, poly.first) &&
            !poly.skip(1).any((hole) => _inRing(p, hole))) {
          v = b.value;
          break;
        }
      }
    }
    return v;
  }
}

bool _inRing(LatLng p, List<LatLng> r) {
  var c = false;
  final x = p.longitude, y = p.latitude;
  for (var i = 0, j = r.length - 1; i < r.length; j = i++) {
    final xi = r[i].longitude, yi = r[i].latitude;
    final xj = r[j].longitude, yj = r[j].latitude;
    if ((yi > y) != (yj > y) && x < (xj - xi) * (y - yi) / (yj - yi) + xi) {
      c = !c;
    }
  }
  return c;
}

Color _hex(String s) {
  final h = s.replaceFirst('#', '');
  return Color(int.parse(h.length == 6 ? 'FF$h' : h, radix: 16));
}

List<LatLng> _ring(List<dynamic> r) => [
  for (final c in r)
    if (c is List && c.length >= 2 && c[0] is num && c[1] is num)
      LatLng((c[1] as num).toDouble(), (c[0] as num).toDouble()),
];

/// Lit le GeoJSON du SLF.
SlfRelativeMap parseSlfRelative(Map<String, dynamic> j) {
  final bands = <SlfRelativeBand>[];
  for (final f in (j['features'] as List?) ?? const []) {
    if (f is! Map) continue;
    final p = f['properties'];
    final g = f['geometry'];
    if (p is! Map || g is! Map) continue;
    final value = p['value'];
    if (value is! num) continue;
    final coords = g['coordinates'];
    if (coords is! List) continue;
    final polys = g['type'] == 'Polygon' ? [coords] : coords;
    bands.add(
      SlfRelativeBand(value.round(), _hex('${p['fill'] ?? '#888888'}'), [
        for (final poly in polys)
          if (poly is List)
            [
              for (final r in poly)
                if (r is List) _ring(r),
            ],
      ]),
    );
  }
  bands.sort((a, b) => a.value.compareTo(b.value));
  return SlfRelativeMap(bands, DateTime.tryParse('${j['validAt']}'));
}

SlfRelativeMap? _cache;
DateTime? _cacheAt;

/// Carte du jour, ou null hors saison (juillet à octobre) ou sans données.
Future<SlfRelativeMap?> fetchSlfRelative({http.Client? client}) async {
  if (_cacheAt != null &&
      DateTime.now().difference(_cacheAt!) < const Duration(hours: 1)) {
    return _cache;
  }
  final get = client?.get ?? http.get;
  final res = await get(Uri.parse(_url)).timeout(const Duration(seconds: 30));
  SlfRelativeMap? m;
  if (res.statusCode == 200) {
    final j = jsonDecode(utf8.decode(res.bodyBytes));
    if (j is Map<String, dynamic>) m = parseSlfRelative(j);
    if (m != null && m.bands.isEmpty) m = null;
  } else if (res.statusCode != 404) {
    throw Exception('SLF a répondu ${res.statusCode}');
  }
  _cache = m;
  _cacheAt = DateTime.now();
  return m;
}

/// Le point est-il en Suisse ? (frontière simplifiée à ~400 m près, d'après
/// datasets/geo-countries, domaine public.)
bool inSwitzerland(LatLng p) =>
    p.latitude > 45.8 &&
    p.latitude < 47.85 &&
    p.longitude > 5.9 &&
    p.longitude < 10.55 &&
    _inRing(p, swissBorder);

const swissBorder = <LatLng>[
  LatLng(46.8644, 10.4538),
  LatLng(46.8232, 10.4449),
  LatLng(46.7989, 10.4172),
  LatLng(46.7556, 10.4287),
  LatLng(46.7355, 10.3997),
  LatLng(46.7008, 10.3944),
  LatLng(46.6724, 10.3692),
  LatLng(46.6533, 10.3775),
  LatLng(46.6388, 10.3956),
  LatLng(46.6357, 10.4382),
  LatLng(46.6236, 10.4591),
  LatLng(46.6043, 10.4666),
  LatLng(46.5785, 10.4659),
  LatLng(46.5537, 10.4579),
  LatLng(46.5377, 10.444),
  LatLng(46.5353, 10.4259),
  LatLng(46.5483, 10.3543),
  LatLng(46.5511, 10.2954),
  LatLng(46.5655, 10.2759),
  LatLng(46.5753, 10.2347),
  LatLng(46.5862, 10.2303),
  LatLng(46.618, 10.2338),
  LatLng(46.627, 10.2179),
  LatLng(46.6268, 10.1921),
  LatLng(46.6044, 10.0878),
  LatLng(46.5644, 10.0712),
  LatLng(46.533, 10.0328),
  LatLng(46.4839, 10.0281),
  LatLng(46.467, 10.044),
  LatLng(46.4463, 10.0263),
  LatLng(46.4327, 10.0421),
  LatLng(46.414, 10.1334),
  LatLng(46.4029, 10.1408),
  LatLng(46.3811, 10.1332),
  LatLng(46.3614, 10.105),
  LatLng(46.3381, 10.0924),
  LatLng(46.329, 10.0918),
  LatLng(46.3094, 10.1049),
  LatLng(46.2803, 10.1461),
  LatLng(46.2624, 10.1589),
  LatLng(46.2433, 10.1458),
  LatLng(46.2311, 10.1179),
  LatLng(46.22, 10.0757),
  LatLng(46.2205, 10.0427),
  LatLng(46.2431, 10.0418),
  LatLng(46.2601, 10.0317),
  LatLng(46.2981, 9.9776),
  LatLng(46.3561, 9.964),
  LatLng(46.3712, 9.9184),
  LatLng(46.367, 9.8554),
  LatLng(46.3386, 9.7681),
  LatLng(46.3509, 9.7201),
  LatLng(46.3424, 9.7093),
  LatLng(46.3117, 9.7084),
  LatLng(46.2971, 9.6931),
  LatLng(46.2918, 9.6743),
  LatLng(46.2927, 9.5597),
  LatLng(46.2986, 9.5365),
  LatLng(46.3207, 9.5026),
  LatLng(46.3568, 9.4826),
  LatLng(46.3753, 9.4444),
  LatLng(46.4983, 9.4346),
  LatLng(46.4889, 9.4107),
  LatLng(46.4694, 9.3955),
  LatLng(46.4664, 9.3846),
  LatLng(46.4855, 9.3516),
  LatLng(46.4979, 9.3508),
  LatLng(46.5015, 9.331),
  LatLng(46.4974, 9.2823),
  LatLng(46.4851, 9.2632),
  LatLng(46.461, 9.2458),
  LatLng(46.4365, 9.238),
  LatLng(46.4167, 9.2609),
  LatLng(46.3797, 9.2604),
  LatLng(46.3314, 9.2752),
  LatLng(46.3094, 9.269),
  LatLng(46.267, 9.2397),
  LatLng(46.2312, 9.2248),
  LatLng(46.2136, 9.2042),
  LatLng(46.2041, 9.1813),
  LatLng(46.1723, 9.1632),
  LatLng(46.1382, 9.0906),
  LatLng(46.1189, 9.0721),
  LatLng(46.0834, 9.0703),
  LatLng(46.0618, 9.0592),
  LatLng(46.0393, 9.0021),
  LatLng(46.0279, 8.9978),
  LatLng(45.9931, 9.0156),
  LatLng(45.972, 8.9827),
  LatLng(45.9644, 8.9805),
  LatLng(45.9267, 9.0108),
  LatLng(45.9155, 9.0517),
  LatLng(45.899, 9.0631),
  LatLng(45.882, 9.0593),
  LatLng(45.8481, 9.0344),
  LatLng(45.8207, 9.0024),
  LatLng(45.8348, 8.9396),
  LatLng(45.8264, 8.9),
  LatLng(45.8661, 8.9138),
  LatLng(45.8834, 8.9121),
  LatLng(45.9471, 8.871),
  LatLng(45.9785, 8.8004),
  LatLng(45.9831, 8.7679),
  LatLng(46.0187, 8.791),
  LatLng(46.0429, 8.8196),
  LatLng(46.0664, 8.8344),
  LatLng(46.0897, 8.8089),
  LatLng(46.0944, 8.7471),
  LatLng(46.1095, 8.7239),
  LatLng(46.0952, 8.6951),
  LatLng(46.0958, 8.6775),
  LatLng(46.1228, 8.6018),
  LatLng(46.1876, 8.5387),
  LatLng(46.2079, 8.5103),
  LatLng(46.2354, 8.4381),
  LatLng(46.2514, 8.4272),
  LatLng(46.2758, 8.4232),
  LatLng(46.3534, 8.4429),
  LatLng(46.4124, 8.4458),
  LatLng(46.4349, 8.4416),
  LatLng(46.4487, 8.4279),
  LatLng(46.4522, 8.3992),
  LatLng(46.4439, 8.3434),
  LatLng(46.4337, 8.3163),
  LatLng(46.4054, 8.2866),
  LatLng(46.3976, 8.297),
  LatLng(46.3875, 8.2975),
  LatLng(46.3701, 8.2815),
  LatLng(46.3541, 8.2417),
  LatLng(46.3092, 8.1926),
  LatLng(46.2992, 8.1719),
  LatLng(46.2855, 8.1069),
  LatLng(46.2718, 8.0873),
  LatLng(46.2536, 8.0731),
  LatLng(46.2356, 8.0999),
  LatLng(46.196, 8.1295),
  LatLng(46.1594, 8.1323),
  LatLng(46.127, 8.1106),
  LatLng(46.1006, 8.0669),
  LatLng(46.0911, 8.0253),
  LatLng(46.0809, 8.0182),
  LatLng(46.0297, 8.0107),
  LatLng(45.9993, 7.9858),
  LatLng(45.9819, 7.8982),
  LatLng(45.9594, 7.8729),
  LatLng(45.9404, 7.8702),
  LatLng(45.9397, 7.8496),
  LatLng(45.9192, 7.8437),
  LatLng(45.9145, 7.8312),
  LatLng(45.9181, 7.7801),
  LatLng(45.9304, 7.732),
  LatLng(45.9287, 7.694),
  LatLng(45.9503, 7.6737),
  LatLng(45.9663, 7.643),
  LatLng(45.9841, 7.5411),
  LatLng(45.9781, 7.5244),
  LatLng(45.9567, 7.5037),
  LatLng(45.9459, 7.453),
  LatLng(45.9157, 7.3938),
  LatLng(45.9078, 7.3618),
  LatLng(45.9134, 7.2867),
  LatLng(45.8805, 7.1837),
  LatLng(45.8765, 7.1535),
  LatLng(45.8805, 7.0902),
  LatLng(45.8902, 7.0669),
  LatLng(45.9333, 7.0152),
  LatLng(45.9931, 6.9877),
  LatLng(46.0486, 6.9151),
  LatLng(46.0556, 6.8924),
  LatLng(46.0441, 6.8692),
  LatLng(46.0496, 6.8509),
  LatLng(46.085, 6.8486),
  LatLng(46.1123, 6.8692),
  LatLng(46.1226, 6.8539),
  LatLng(46.1348, 6.7743),
  LatLng(46.1516, 6.7657),
  LatLng(46.1859, 6.7749),
  LatLng(46.2217, 6.7922),
  LatLng(46.2695, 6.8277),
  LatLng(46.3455, 6.7504),
  LatLng(46.3571, 6.7557),
  LatLng(46.3785, 6.7821),
  LatLng(46.3952, 6.7892),
  LatLng(46.4142, 6.7871),
  LatLng(46.4293, 6.7627),
  LatLng(46.4559, 6.6137),
  LatLng(46.4574, 6.547),
  LatLng(46.4486, 6.4829),
  LatLng(46.4082, 6.3977),
  LatLng(46.3945, 6.3016),
  LatLng(46.375, 6.2691),
  LatLng(46.3291, 6.2195),
  LatLng(46.3155, 6.2141),
  LatLng(46.2679, 6.2376),
  LatLng(46.2599, 6.2523),
  LatLng(46.2631, 6.276),
  LatLng(46.2401, 6.2812),
  LatLng(46.2211, 6.2554),
  LatLng(46.1917, 6.1914),
  LatLng(46.1502, 6.1403),
  LatLng(46.1386, 6.1079),
  LatLng(46.1492, 6.0739),
  LatLng(46.1479, 6.0283),
  LatLng(46.1305, 5.9588),
  LatLng(46.1708, 5.9829),
  LatLng(46.1999, 5.9548),
  LatLng(46.212, 5.9585),
  LatLng(46.2431, 6.0429),
  LatLng(46.2464, 6.0897),
  LatLng(46.3014, 6.1007),
  LatLng(46.3593, 6.1364),
  LatLng(46.3704, 6.1351),
  LatLng(46.3965, 6.1082),
  LatLng(46.4194, 6.0542),
  LatLng(46.4336, 6.0676),
  LatLng(46.4599, 6.0602),
  LatLng(46.4711, 6.0642),
  LatLng(46.5516, 6.1457),
  LatLng(46.5703, 6.1215),
  LatLng(46.5835, 6.1184),
  LatLng(46.6804, 6.2663),
  LatLng(46.7074, 6.3379),
  LatLng(46.7336, 6.3742),
  LatLng(46.7608, 6.4292),
  LatLng(46.786, 6.4326),
  LatLng(46.8022, 6.4171),
  LatLng(46.8577, 6.4468),
  LatLng(46.8826, 6.4452),
  LatLng(46.9091, 6.4278),
  LatLng(46.9442, 6.4426),
  LatLng(46.9634, 6.4911),
  LatLng(46.9865, 6.5987),
  LatLng(47.0213, 6.6654),
  LatLng(47.0438, 6.6883),
  LatLng(47.0624, 6.6763),
  LatLng(47.0783, 6.6897),
  LatLng(47.1039, 6.746),
  LatLng(47.1211, 6.7448),
  LatLng(47.1282, 6.7748),
  LatLng(47.1695, 6.8403),
  LatLng(47.2113, 6.8883),
  LatLng(47.2452, 6.9562),
  LatLng(47.27, 6.9522),
  LatLng(47.2906, 6.9586),
  LatLng(47.3194, 7.0065),
  LatLng(47.3295, 7.0366),
  LatLng(47.3405, 7.0443),
  LatLng(47.3681, 7.004),
  LatLng(47.3621, 6.9856),
  LatLng(47.3542, 6.8666),
  LatLng(47.3826, 6.884),
  LatLng(47.406, 6.9245),
  LatLng(47.4249, 6.9261),
  LatLng(47.4352, 6.9685),
  LatLng(47.4522, 6.991),
  LatLng(47.4891, 6.9733),
  LatLng(47.4992, 7.0098),
  LatLng(47.4904, 7.0539),
  LatLng(47.4963, 7.1037),
  LatLng(47.4864, 7.1537),
  LatLng(47.4883, 7.1808),
  LatLng(47.4599, 7.1626),
  LatLng(47.4436, 7.1683),
  LatLng(47.4285, 7.2194),
  LatLng(47.4168, 7.2381),
  LatLng(47.4327, 7.3091),
  LatLng(47.4306, 7.3785),
  LatLng(47.4382, 7.4063),
  LatLng(47.4651, 7.4293),
  LatLng(47.4902, 7.4143),
  LatLng(47.4925, 7.426),
  LatLng(47.4819, 7.4674),
  LatLng(47.4929, 7.4845),
  LatLng(47.5149, 7.4769),
  LatLng(47.5173, 7.5011),
  LatLng(47.533, 7.5052),
  LatLng(47.5423, 7.4827),
  LatLng(47.5755, 7.5503),
  LatLng(47.595, 7.637),
  LatLng(47.5966, 7.6597),
  LatLng(47.5715, 7.6465),
  LatLng(47.5646, 7.6359),
  LatLng(47.5647, 7.6097),
  LatLng(47.5443, 7.6834),
  LatLng(47.556, 7.7667),
  LatLng(47.5632, 7.7855),
  LatLng(47.5953, 7.8197),
  LatLng(47.5878, 7.8982),
  LatLng(47.5606, 7.9122),
  LatLng(47.5606, 8.0423),
  LatLng(47.5674, 8.0872),
  LatLng(47.5878, 8.1139),
  LatLng(47.6038, 8.1621),
  LatLng(47.6158, 8.179),
  LatLng(47.622, 8.233),
  LatLng(47.6158, 8.2886),
  LatLng(47.5922, 8.3063),
  LatLng(47.581, 8.3541),
  LatLng(47.5843, 8.4489),
  LatLng(47.6061, 8.4618),
  LatLng(47.6198, 8.4924),
  LatLng(47.6219, 8.5224),
  LatLng(47.5894, 8.5607),
  LatLng(47.6002, 8.5806),
  LatLng(47.639, 8.5803),
  LatLng(47.6426, 8.5936),
  LatLng(47.6326, 8.6016),
  LatLng(47.6563, 8.6073),
  LatLng(47.6629, 8.5682),
  LatLng(47.6574, 8.5197),
  LatLng(47.6404, 8.4761),
  LatLng(47.6399, 8.4583),
  LatLng(47.6655, 8.3913),
  LatLng(47.6763, 8.3977),
  LatLng(47.6995, 8.3921),
  LatLng(47.7232, 8.4379),
  LatLng(47.7432, 8.4455),
  LatLng(47.7639, 8.4636),
  LatLng(47.7793, 8.5516),
  LatLng(47.795, 8.5423),
  LatLng(47.8012, 8.5582),
  LatLng(47.7946, 8.6016),
  LatLng(47.7623, 8.6076),
  LatLng(47.7573, 8.6174),
  LatLng(47.7628, 8.6298),
  LatLng(47.7846, 8.635),
  LatLng(47.791, 8.6441),
  LatLng(47.7881, 8.657),
  LatLng(47.7587, 8.6819),
  LatLng(47.7574, 8.7131),
  LatLng(47.7473, 8.7198),
  LatLng(47.7235, 8.7004),
  LatLng(47.6946, 8.7171),
  LatLng(47.6951, 8.7699),
  LatLng(47.7013, 8.7617),
  LatLng(47.7209, 8.7707),
  LatLng(47.72, 8.7976),
  LatLng(47.6907, 8.8561),
  LatLng(47.6878, 8.8377),
  LatLng(47.6808, 8.8378),
  LatLng(47.6561, 8.8817),
  LatLng(47.6543, 8.9454),
  LatLng(47.6622, 8.9818),
  LatLng(47.6789, 9.0166),
  LatLng(47.6704, 9.1834),
  LatLng(47.6561, 9.1969),
  LatLng(47.6501, 9.2732),
  LatLng(47.5345, 9.5475),
  LatLng(47.5109, 9.555),
  LatLng(47.4807, 9.5845),
  LatLng(47.4692, 9.6217),
  LatLng(47.4521, 9.6503),
  LatLng(47.4097, 9.6495),
  LatLng(47.3945, 9.6398),
  LatLng(47.3613, 9.601),
  LatLng(47.3278, 9.5874),
  LatLng(47.2999, 9.5533),
  LatLng(47.2437, 9.5046),
  LatLng(47.21, 9.4874),
  LatLng(47.1763, 9.485),
  LatLng(47.1294, 9.5119),
  LatLng(47.108, 9.5124),
  LatLng(47.0732, 9.4759),
  LatLng(47.0639, 9.477),
  LatLng(47.0524, 9.5606),
  LatLng(47.0562, 9.6691),
  LatLng(47.0155, 9.858),
  LatLng(47.0041, 9.8563),
  LatLng(46.9988, 9.8706),
  LatLng(46.9398, 9.8624),
  LatLng(46.9274, 9.8751),
  LatLng(46.9144, 9.8999),
  LatLng(46.8908, 10.0069),
  LatLng(46.8656, 10.0456),
  LatLng(46.8471, 10.1113),
  LatLng(46.8516, 10.1578),
  LatLng(46.8668, 10.2014),
  LatLng(46.877, 10.2117),
  LatLng(46.9058, 10.2199),
  LatLng(46.9233, 10.2351),
  LatLng(46.9227, 10.2957),
  LatLng(46.9414, 10.2962),
  LatLng(46.9643, 10.3137),
  LatLng(46.9841, 10.3389),
  LatLng(46.9955, 10.379),
  LatLng(46.9624, 10.4156),
  LatLng(46.9366, 10.4585),
  LatLng(46.9197, 10.4638),
  LatLng(46.8858, 10.4514),
];

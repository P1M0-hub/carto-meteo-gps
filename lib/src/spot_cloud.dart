import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'gpx.dart';
import 'ma_sortie.dart';
import 'spot_server.dart';
import 'usage_ping.dart' show newUsageId;

/// Échanges avec le serveur de Spot (spot.maxofficine.fr) pour « Ma sortie » :
/// sorties publiées 7 jours et partage de position en direct.
///
/// Le serveur ne reçoit qu'un numéro d'appareil tiré au hasard (il n'en
/// garde que l'empreinte) : il sert à bloquer un appareil qui publie des
/// contenus inappropriés. Ni nom de compte, ni adresse IP.

/// Adresse publique du site (suivi en direct, page d'une sortie publiée).
const spotSite = 'https://spot.maxofficine.fr';

/// Page web d'une sortie publiée, à envoyer à ses amis (carte, trace, photos).
String sortieLink(String id) => '$spotSite/sortie?id=$id';

Uri _uri(String route, [Map<String, String>? q]) {
  final base = serverFound ? serverUri(route) : Uri.parse(spotCloudApi);
  return base.replace(queryParameters: {'r': route, ...?q});
}

class CloudError implements Exception {
  CloudError(this.message);
  final String message;
  @override
  String toString() => message;
}

const _kDevice = 'sortieDevice';

/// Numéro d'appareil tiré au hasard une fois (32 caractères).
Future<String> cloudDeviceId() async {
  final p = await SharedPreferences.getInstance();
  var id = p.getString(_kDevice) ?? '';
  if (!RegExp(r'^[0-9a-f]{32}$').hasMatch(id)) {
    id = newUsageId();
    await p.setString(_kDevice, id);
  }
  return id;
}

http.Client _client = http.Client();

@visibleForTesting
set cloudClient(http.Client c) => _client = c;

Future<Map<String, dynamic>> _post(
  String route,
  Map<String, dynamic> body, {
  Map<String, String>? query,
}) async {
  final res = await _client
      .post(
        _uri(route, query),
        // text/plain : pas de pré-vol CORS depuis la version web.
        headers: {'Content-Type': 'text/plain; charset=utf-8'},
        body: jsonEncode(body),
      )
      .timeout(const Duration(seconds: 30));
  return _decode(res);
}

Future<Map<String, dynamic>> _get(
  String route, [
  Map<String, String>? q,
]) async {
  final res = await _client
      .get(_uri(route, q))
      .timeout(const Duration(seconds: 20));
  return _decode(res);
}

Map<String, dynamic> _decode(http.Response res) {
  Map<String, dynamic>? j;
  try {
    final v = jsonDecode(utf8.decode(res.bodyBytes));
    if (v is Map) j = v.cast<String, dynamic>();
  } catch (_) {}
  if (res.statusCode == 200 && j != null && j['ERROR'] == null) return j;
  final msg = j?['ERROR'] as String?;
  throw CloudError(
    msg ??
        (res.statusCode == 404
            ? 'Service pas encore installé sur le serveur de Spot'
            : 'Serveur de Spot indisponible (${res.statusCode})'),
  );
}

/// Trace au format du serveur : [lat, lon, altitude, secondes].
List<List<num?>> trackToJson(List<TrackPoint> pts) => [
  for (final p in pts)
    [
      (p.position.latitude * 1e5).round() / 1e5,
      (p.position.longitude * 1e5).round() / 1e5,
      p.elevation?.round(),
      p.time.millisecondsSinceEpoch ~/ 1000,
    ],
];

List<TrackPoint> trackFromJson(Object? raw) => [
  for (final p in (raw as List? ?? const []))
    if (p is List && p.length >= 2)
      TrackPoint(
        LatLng((p[0] as num).toDouble(), (p[1] as num).toDouble()),
        DateTime.fromMillisecondsSinceEpoch(
          ((p.length > 3 ? p[3] as num? : null) ?? 0).toInt() * 1000,
        ),
        elevation: (p.length > 2 ? p[2] as num? : null)?.toDouble(),
      ),
];

/// Réduit une trace trop longue (au plus [maxPoints] points).
List<TrackPoint> thinTrack(List<TrackPoint> pts, {int maxPoints = 3000}) {
  if (pts.length <= maxPoints) return pts;
  final step = pts.length / maxPoints;
  return [
    for (var i = 0; i < maxPoints; i++) pts[(i * step).floor()],
    pts.last,
  ];
}

// --------------------------------------------------------------- Publication

/// Publie [s] (fiche, trace, photos). Remplit [Sortie.publishedId].
Future<void> publishSortie(
  Sortie s, {
  List<TrackPoint> track = const [],
  required Future<Uint8List?> Function(String path) readPhoto,
  void Function(String step)? progress,
}) async {
  final device = await cloudDeviceId();
  progress?.call('Envoi de la fiche');
  if (s.publishedId == null) {
    final r = await _post('sortie_publier', {
      'appareil': device,
      'fiche': s.toPublicJson(),
      if (track.isNotEmpty) 'trace': trackToJson(thinTrack(track)),
    });
    s
      ..publishedId = r['id'] as String
      ..publishedToken = r['jeton'] as String
      ..publishedAt = DateTime.now();
  } else {
    await _post('sortie_modifier', {
      'id': s.publishedId,
      'jeton': s.publishedToken,
      'fiche': s.toPublicJson(),
    });
  }
  // Photos : une par requête (le serveur limite la taille d'un envoi).
  for (var i = 0; i < s.photos.length && i < 6; i++) {
    progress?.call('Photo ${i + 1} sur ${min(6, s.photos.length)}');
    final bytes = await readPhoto(s.photos[i]);
    if (bytes == null) continue;
    final res = await _client
        .post(
          _uri('sortie_photo', {
            'id': s.publishedId!,
            'jeton': s.publishedToken!,
            'n': '$i',
          }),
          headers: {'Content-Type': 'image/jpeg'},
          body: bytes,
        )
        .timeout(const Duration(seconds: 60));
    _decode(res);
  }
}

/// Retire une sortie publiée avant ses 7 jours.
Future<void> unpublishSortie(Sortie s) async {
  if (s.publishedId == null) return;
  await _post('sortie_retirer', {
    'id': s.publishedId,
    'jeton': s.publishedToken,
  });
  s
    ..publishedAt = null
    ..publishedId = null
    ..publishedToken = null;
}

/// Une sortie publiée par un utilisateur de Spot (flux « Sorties Spot »).
class PublishedSortie {
  PublishedSortie(this.id, this.data);
  final String id;
  final Map<String, dynamic> data;

  String get nom => data['nom'] as String? ?? 'Sortie';
  DateTime get date =>
      DateTime.tryParse(data['date'] as String? ?? '') ?? DateTime.now();
  LatLng get position =>
      LatLng((data['lat'] as num).toDouble(), (data['lon'] as num).toDouble());
  int get photos => (data['photos'] as num?)?.toInt() ?? 0;
  bool get hasTrack => data['trace'] == true || data['trace'] is List;
  String? s(String k) {
    final v = data[k];
    if (v == null) return null;
    final t = '$v'.trim();
    return t.isEmpty ? null : t;
  }

  Uri photoUri(int n) => _uri('sortie_photo_voir', {'id': id, 'n': '$n'});
}

/// Sorties publiées ces 7 derniers jours (toutes : il y en a peu).
Future<List<PublishedSortie>> fetchPublishedSorties() async {
  final r = await _get('sorties');
  return [
    for (final j in (r['sorties'] as List? ?? const []))
      if (j is Map && j['lat'] is num && j['lon'] is num)
        PublishedSortie('${j['id']}', j.cast<String, dynamic>()),
  ];
}

/// Fiche complète d'une sortie publiée, avec sa trace.
Future<(PublishedSortie, List<TrackPoint>)> fetchPublishedSortie(
  String id,
) async {
  final r = await _get('sortie', {'id': id});
  return (PublishedSortie(id, r), trackFromJson(r['trace']));
}

Future<void> reportSortie(String id, String motif) async {
  await _post('sortie_signaler', {
    'id': id,
    'motif': motif,
    'appareil': await cloudDeviceId(),
  });
}

// ------------------------------------------------------ Position en direct

/// Partage de position en direct : la trace part sur le serveur toutes les
/// 5 minutes ; un lien permet à un proche de la suivre.
class LiveShare {
  LiveShare._(this.id, this.token);

  final String id;
  final String token;
  int _sent = 0;
  DateTime _lastSend = DateTime.fromMillisecondsSinceEpoch(0);
  bool _sending = false;

  static const interval = Duration(minutes: 5);

  /// Lien à envoyer (page web de suivi).
  String get link => '$spotSite/suivi?id=$id';

  static Future<LiveShare> create() async {
    final r = await _post('suivi_creer', {'appareil': await cloudDeviceId()});
    return LiveShare._(r['id'] as String, r['jeton'] as String);
  }

  /// Envoie les points pas encore partis, si 5 minutes sont passées
  /// (ou tout de suite avec [force]). Sans réseau, réessaie au prochain point.
  Future<void> push(
    List<TrackPoint> pts, {
    bool force = false,
    bool end = false,
  }) async {
    if (_sending) return;
    if (!force && !end && DateTime.now().difference(_lastSend) < interval) {
      return;
    }
    _sending = true;
    try {
      final fresh = pts.length > _sent ? pts.sublist(_sent) : <TrackPoint>[];
      await _post('suivi_envoi', {
        'id': id,
        'jeton': token,
        'points': trackToJson(fresh),
        'fin': end,
      });
      _sent = pts.length;
      _lastSend = DateTime.now();
    } catch (e) {
      debugPrint('Partage de position : $e');
    } finally {
      _sending = false;
    }
  }
}

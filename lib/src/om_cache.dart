import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Mémoire tampon des données Open-Meteo.
///
/// Les modèles météo ne sont recalculés que quelques fois par jour (un
/// « run » toutes les 1 à 12 heures selon le modèle). Tout ce qui a été
/// chargé est donc gardé, point par point, sur le téléphone, et n'est
/// redemandé que lorsqu'un nouveau run d'un des modèles utilisés est
/// disponible. L'heure du dernier run vient du petit fichier
/// `/data/<modèle>/static/meta.json` d'Open-Meteo, relu au plus une fois
/// tous les quarts d'heure par modèle.
///
/// Le quota gratuit d'Open-Meteo (par adresse IP) : 600 appels par minute,
/// 5 000 par heure, 10 000 par jour. Chaque point compte pour un appel, plus
/// si la demande a plus de 10 variables (variables × modèles).

/// Fichier « meta » de chaque modèle (identifiant du paramètre `models`
/// d'Open-Meteo -> nom du dossier de données).
const omMetaIds = {
  'meteofrance_arome_france_hd': 'meteofrance_arome_france_hd',
  'meteofrance_arome_france': 'meteofrance_arome_france0025',
  'meteofrance_arpege_europe': 'meteofrance_arpege_europe',
  'meteoswiss_icon_ch1': 'meteoswiss_icon_ch1',
  'meteoswiss_icon_ch2': 'meteoswiss_icon_ch2',
  'icon_d2': 'dwd_icon_d2',
  'icon_eu': 'dwd_icon_eu',
  'italia_meteo_arpae_icon_2i': 'italia_meteo_arpae_icon_2i',
  'geosphere_seamless': 'geosphere_claef_austria',
  'ecmwf_ifs': 'ecmwf_ifs',
  'ecmwf_ifs025': 'ecmwf_ifs025',
  'ecmwf_aifs025_single': 'ecmwf_aifs025_single',
  'metno_nordic': 'metno_nordic_pp',
};

/// Durée de vie d'une donnée quand l'heure du run est inconnue (modèle
/// automatique d'Open-Meteo, fichier meta injoignable).
const omDefaultTtl = Duration(hours: 1);

/// Au-delà, une donnée est toujours redemandée.
const omMaxAge = Duration(hours: 12);

/// Intervalle minimal entre deux lectures du fichier meta d'un modèle.
const omMetaInterval = Duration(minutes: 15);

/// Appels Open-Meteo comptés aujourd'hui (estimation, même règle que le
/// quota : un par point, plus au-delà de 10 variables).
final omCallsToday = ValueNotifier<double>(0);

/// Erreur claire quand Open-Meteo refuse (quota atteint).
class OmQuotaExceeded implements Exception {
  OmQuotaExceeded(this.reason, this.until, {this.minute = false});

  /// Limite à la minute : il suffit d'attendre un peu.
  final bool minute;
  final String reason;
  final DateTime until;
  @override
  String toString() => minute
      ? 'Quota autorisé à la minute dépassé. Veuillez patienter.'
      : 'Quota gratuit d\'Open-Meteo atteint ($reason). '
            'Les données déjà chargées restent affichées.';
}

class _Entry {
  _Entry(this.fetched, this.json);
  final DateTime fetched;
  final Map<String, dynamic> json;
}

class _Run {
  _Run(this.checked, this.available);
  final DateTime checked;

  /// Heure à laquelle le dernier run est devenu disponible (null : inconnue).
  final DateTime? available;
}

final _mem = <String, _Entry>{};
final _runs = <String, _Run>{};
final _metaPending = <String, Future<DateTime?>>{};
bool _loaded = false;
Timer? _saveTimer;
DateTime? _blockedUntil;
String _blockedReason = '';
bool _blockedMinute = false;
String _callsDay = '';

/// Taille maximale gardée sur le téléphone (caractères JSON).
const _maxStoredChars = 3000000;
const _prefsKey = 'omCache.v1';
const _callsKey = 'omCalls';

/// Points des sorties préparées (« lat,lon », 3 décimales) : leurs prévisions
/// restent sur l'appareil plusieurs jours, pour s'afficher sans réseau.
Set<String> _kept = {};
const _keptKey = 'omKept';
const omKeptAge = Duration(days: 6);

bool _isKept(String key) => _kept.contains(key.split('@').last);

/// Remplace la liste des points à garder.
Future<void> omKeepPoints(Iterable<LatLng> points) async {
  await _load();
  _kept = {
    for (final p in points) '${_fmt(p.latitude, 3)},${_fmt(p.longitude, 3)}',
  };
  final p = await SharedPreferences.getInstance();
  await p.setStringList(_keptKey, _kept.toList());
  _scheduleSave();
}

/// Écrit tout de suite, sans attendre les deux secondes habituelles.
Future<void> omSaveNow() {
  _saveTimer?.cancel();
  return _save();
}

/// Pour les tests : vide tout et change la source du temps.
@visibleForTesting
void omCacheReset() {
  _mem.clear();
  _runs.clear();
  _metaPending.clear();
  _loaded = true;
  _kept = {};
  _blockedUntil = null;
  omCallsToday.value = 0;
  _callsDay = '';
}

/// Pour les tests : comme un nouveau lancement, tout est relu de l'appareil.
@visibleForTesting
void omForgetForTest() {
  omCacheReset();
  _loaded = false;
}

/// Pour les tests : impose l'heure de disponibilité du dernier run.
@visibleForTesting
void omSetRunForTest(String model, DateTime? available, {DateTime? checked}) {
  _runs[model] = _Run(checked ?? DateTime.now(), available);
}

DateTime Function() omNow = DateTime.now;

String _dayKey(DateTime t) =>
    '${t.year}-${t.month.toString().padLeft(2, '0')}-'
    '${t.day.toString().padLeft(2, '0')}';

Future<void> _load() async {
  if (_loaded) return;
  _loaded = true;
  try {
    final p = await SharedPreferences.getInstance();
    _kept = (p.getStringList(_keptKey) ?? const []).toSet();
    final raw = p.getString(_prefsKey);
    if (raw != null) {
      final j = jsonDecode(raw);
      if (j is Map) {
        final now = omNow();
        for (final e in j.entries) {
          final v = e.value;
          if (v is! Map) continue;
          final t = DateTime.fromMillisecondsSinceEpoch(
            (v['t'] as num?)?.toInt() ?? 0,
          );
          final max = _isKept('${e.key}') ? omKeptAge : omMaxAge;
          if (now.difference(t) > max) continue;
          final data = v['j'];
          if (data is Map<String, dynamic>) {
            _mem['${e.key}'] = _Entry(t, data);
          }
        }
      }
    }
    final c = p.getString(_callsKey);
    if (c != null) {
      final parts = c.split('|');
      if (parts.length == 2 && parts[0] == _dayKey(omNow())) {
        _callsDay = parts[0];
        omCallsToday.value = double.tryParse(parts[1]) ?? 0;
      }
    }
  } catch (_) {}
}

void _scheduleSave() {
  _saveTimer?.cancel();
  _saveTimer = Timer(const Duration(seconds: 2), _save);
}

Future<void> _save() async {
  try {
    // Les sorties préparées, puis les plus récentes, jusqu'à la taille
    // maximale.
    int rank(String k) => _isKept(k) ? 0 : 1;
    final entries = _mem.entries.toList()
      ..sort((a, b) {
        final r = rank(a.key) - rank(b.key);
        return r != 0 ? r : b.value.fetched.compareTo(a.value.fetched);
      });
    final out = <String, dynamic>{};
    var size = 0;
    for (final e in entries) {
      final s = jsonEncode(e.value.json);
      if (size + s.length > _maxStoredChars) break;
      size += s.length;
      out[e.key] = {
        't': e.value.fetched.millisecondsSinceEpoch,
        'j': e.value.json,
      };
    }
    // Les plus anciennes, au-delà de la limite, sont oubliées aussi en mémoire.
    _mem.removeWhere((k, _) => !out.containsKey(k));
    final p = await SharedPreferences.getInstance();
    await p.setString(_prefsKey, jsonEncode(out));
    await p.setString(_callsKey, '$_callsDay|${omCallsToday.value}');
  } catch (_) {}
}

/// Poids d'un point dans le quota d'Open-Meteo.
double omWeight({required int variables, required int models, int days = 1}) =>
    math.max(1.0, variables * models / 10) * math.max(1.0, days / 14);

void _count(double calls) {
  final d = _dayKey(omNow());
  if (d != _callsDay) {
    _callsDay = d;
    omCallsToday.value = 0;
  }
  omCallsToday.value += calls;
}

/// Heure de disponibilité du dernier run de [model], ou null si inconnue.
Future<DateTime?> omLastRun(String model, {http.Client? client}) async {
  final metaId = omMetaIds[model];
  if (metaId == null) return null;
  final r = _runs[model];
  if (r != null && omNow().difference(r.checked) < omMetaInterval) {
    return r.available;
  }
  return _metaPending[model] ??= () async {
    DateTime? available;
    final c = client ?? http.Client();
    try {
      final res = await c
          .get(
            Uri.https('api.open-meteo.com', '/data/$metaId/static/meta.json'),
          )
          .timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) {
        final j = jsonDecode(res.body);
        final a = (j as Map)['last_run_availability_time'];
        if (a is num) {
          available = DateTime.fromMillisecondsSinceEpoch(a.toInt() * 1000);
        }
      }
    } catch (_) {
      available = null;
    } finally {
      if (client == null) c.close();
    }
    _runs[model] = _Run(omNow(), available);
    _metaPending.remove(model);
    return available;
  }();
}

/// Vrai si une donnée chargée à [fetched] avec [models] est encore la
/// dernière disponible.
Future<bool> omIsFresh(
  DateTime fetched,
  List<String> models, {
  http.Client? client,
}) async {
  final now = omNow();
  final age = now.difference(fetched);
  if (age > omMaxAge || age.isNegative) return false;
  // Les prévisions partent du début du jour : un nouveau jour, on recharge.
  if (_dayKey(now) != _dayKey(fetched)) return false;
  for (final m in models) {
    if (!omMetaIds.containsKey(m)) {
      if (age > omDefaultTtl) return false;
      continue;
    }
    final run = await omLastRun(m, client: client);
    if (run == null) {
      if (age > omDefaultTtl) return false;
    } else if (run.isAfter(fetched)) {
      return false;
    }
  }
  return true;
}

String _fmt(double v, int digits) => v.toStringAsFixed(digits);

/// Données Open-Meteo pour chaque point de [points] (dans le même ordre),
/// en ne demandant au serveur que les points absents ou périmés.
///
/// [params] : paramètres de la requête, sans latitude ni longitude ; le
/// paramètre `models` est construit à partir de [models].
Future<List<Map<String, dynamic>>> omFetch({
  required List<LatLng> points,
  required Map<String, String> params,
  required List<String> models,
  int digits = 3,
  String path = '/v1/forecast',
  http.Client? client,
}) async {
  await _load();
  final query = {...params, 'models': models.join(',')};
  final sig =
      '$path?${(query.keys.toList()..sort()).map((k) => '$k=${query[k]}').join('&')}';
  final keys = [
    for (final p in points)
      '$sig@${_fmt(p.latitude, digits)},${_fmt(p.longitude, digits)}',
  ];

  // Points à demander : absents, ou chargés avant le dernier run.
  final toFetch = <int>[];
  final checked = <DateTime, bool>{};
  for (var i = 0; i < keys.length; i++) {
    final e = _mem[keys[i]];
    if (e == null) {
      toFetch.add(i);
      continue;
    }
    final fresh = checked[e.fetched] ??= await omIsFresh(
      e.fetched,
      models,
      client: client,
    );
    if (!fresh) toFetch.add(i);
  }

  if (toFetch.isNotEmpty) {
    final blocked = _blockedUntil;
    final isBlocked = blocked != null && omNow().isBefore(blocked);
    try {
      if (isBlocked) {
        throw OmQuotaExceeded(_blockedReason, blocked, minute: _blockedMinute);
      }
      final vars = [
        for (final k in ['hourly', 'daily', 'current'])
          if (params[k] case final v? when v.isNotEmpty) ...v.split(','),
      ].length;
      final days =
          int.tryParse(params['forecast_days'] ?? '') ??
          (params['start_date'] != null ? 1 : 7);
      final w = omWeight(
        variables: math.max(1, vars),
        models: models.length,
        days: days + (int.tryParse(params['past_days'] ?? '') ?? 0),
      );
      const batch = 100;
      final futures = <Future<void>>[];
      for (var s = 0; s < toFetch.length; s += batch) {
        final part = toFetch.sublist(s, math.min(s + batch, toFetch.length));
        futures.add(() async {
          final uri = Uri.https('api.open-meteo.com', path, {
            ...query,
            'latitude': [for (final i in part) _fmt(points[i].latitude, digits)]
                .join(','),
            'longitude': [
              for (final i in part) _fmt(points[i].longitude, digits),
            ].join(','),
          });
          final body = await _get(uri, client);
          _count(w * part.length);
          final list = body is List ? body : [body];
          final t = omNow();
          for (var n = 0; n < part.length && n < list.length; n++) {
            final item = list[n];
            if (item is Map<String, dynamic>) {
              _mem[keys[part[n]]] = _Entry(t, item);
            }
          }
        }());
      }
      await Future.wait(futures);
      _scheduleSave();
    } catch (e) {
      // Sans réseau ou quota atteint : on garde ce qui est déjà chargé,
      // même périmé. Erreur seulement s'il manque des points.
      if (toFetch.any((i) => _mem[keys[i]] == null)) rethrow;
    }
  }
  return [for (final k in keys) _mem[k]!.json];
}

/// Heure à laquelle les données de [points] ont été chargées (la plus
/// ancienne), pour l'afficher.
DateTime? omFetchedAt(
  List<LatLng> points,
  Map<String, String> params,
  List<String> models, {
  int digits = 3,
  String path = '/v1/forecast',
}) {
  final query = {...params, 'models': models.join(',')};
  final sig =
      '$path?${(query.keys.toList()..sort()).map((k) => '$k=${query[k]}').join('&')}';
  DateTime? oldest;
  for (final p in points) {
    final e =
        _mem['$sig@${_fmt(p.latitude, digits)},${_fmt(p.longitude, digits)}'];
    if (e != null && (oldest == null || e.fetched.isBefore(oldest))) {
      oldest = e.fetched;
    }
  }
  return oldest;
}

Future<dynamic> _get(Uri uri, http.Client? client) async {
  final c = client ?? http.Client();
  try {
    final res = await c.get(uri).timeout(const Duration(seconds: 25));
    if (res.statusCode == 200) return jsonDecode(utf8.decode(res.bodyBytes));
    var reason = '';
    try {
      final j = jsonDecode(res.body);
      if (j is Map) reason = '${j['reason'] ?? ''}';
    } catch (_) {}
    final r = reason.toLowerCase();
    if (res.statusCode == 429 || r.contains('limit exceeded')) {
      // On arrête de redemander jusqu'à la fin de la période dépassée.
      final now = omNow();
      final until = r.contains('daily')
          ? DateTime(now.year, now.month, now.day + 1)
          : r.contains('hourly')
          ? now.add(const Duration(minutes: 30))
          : now.add(const Duration(minutes: 1));
      _blockedUntil = until;
      _blockedMinute = !r.contains('daily') && !r.contains('hourly');
      _blockedReason = r.contains('daily')
          ? 'limite du jour, jusqu\'à minuit'
          : r.contains('hourly')
          ? 'limite de l\'heure'
          : 'trop de demandes en une minute';
      throw OmQuotaExceeded(_blockedReason, until, minute: _blockedMinute);
    }
    throw Exception('Open-Meteo a répondu ${res.statusCode} $reason'.trim());
  } finally {
    if (client == null) c.close();
  }
}

/// Prépare la mémoire tampon au lancement (et le compteur d'appels).
Future<void> loadOmCache() => _load();

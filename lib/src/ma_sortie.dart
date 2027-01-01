import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'gpx.dart';
import 'ma_sortie_store.dart';
import 'track_store.dart';
import 'track_backup.dart';
import 'tracking.dart' show recordingTrackNames;

/// Module « Ma sortie » : enregistrer sa sortie, la garder dans l'appli,
/// la publier 7 jours sur Spot, partager sa position en direct.
///
/// Les sorties gardées restent sur le téléphone (fichier JSON + photos dans
/// le dossier de l'appli). Seule une sortie publiée part sur le serveur de
/// Spot, qui l'efface au bout de 7 jours.

// ------------------------------------------------------------------ Réglages

/// Paramètres > Enregistrer ma sortie.
class SortieSettings {
  /// Module actif (sinon le bouton de la carte redevient une simple trace).
  static final enabled = ValueNotifier<bool>(true);

  /// Proposer la publication sur Spot.
  static final publishEnabled = ValueNotifier<bool>(true);

  /// Proposer le partage de position en direct.
  static final liveEnabled = ValueNotifier<bool>(true);

  /// Cacher les participants (rester anonyme) par défaut.
  static final anonymous = ValueNotifier<bool>(false);

  /// Copie automatique des traces dans Téléchargements/Spot (Android).
  static final backup = ValueNotifier<bool>(true);

  static const _kEnabled = 'sortieEnabled';
  static const _kPublish = 'sortiePublish';
  static const _kLive = 'sortieLive';
  static const _kAnon = 'sortieAnonymous';
  static const _kBackup = 'sauvegardeTraces';

  static Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    enabled.value = p.getBool(_kEnabled) ?? true;
    publishEnabled.value = p.getBool(_kPublish) ?? true;
    liveEnabled.value = p.getBool(_kLive) ?? true;
    anonymous.value = p.getBool(_kAnon) ?? false;
    backup.value = p.getBool(_kBackup) ?? true;
    await TraceStyle.load();
  }

  static Future<void> set(ValueNotifier<bool> n, bool v) async {
    n.value = v;
    final key = identical(n, enabled)
        ? _kEnabled
        : identical(n, publishEnabled)
        ? _kPublish
        : identical(n, liveEnabled)
        ? _kLive
        : identical(n, backup)
        ? _kBackup
        : _kAnon;
    final p = await SharedPreferences.getInstance();
    await p.setBool(key, v);
  }
}

/// Affichage de la trace montrée sur la carte (couleur, épaisseur, départ
/// et arrivée). Gardé dans les préférences.
class TraceStyle {
  static final color = ValueNotifier<int>(0xFF1E88E5);
  static final width = ValueNotifier<double>(4);
  static final ends = ValueNotifier<bool>(true);

  /// Couleurs proposées : bleu, rouge, orange, violet, noir.
  static const colors = [
    0xFF1E88E5,
    0xFFE53935,
    0xFFFB8C00,
    0xFF8E24AA,
    0xFF212121,
  ];

  /// Épaisseurs proposées : fine, normale, épaisse.
  static const widths = [2.5, 4.0, 7.0];

  static Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    color.value = p.getInt('traceColor') ?? colors.first;
    width.value = p.getDouble('traceWidth') ?? 4;
    ends.value = p.getBool('traceEnds') ?? true;
  }

  static Future<void> save() async {
    final p = await SharedPreferences.getInstance();
    await p.setInt('traceColor', color.value);
    await p.setDouble('traceWidth', width.value);
    await p.setBool('traceEnds', ends.value);
  }
}

// ------------------------------------------------------------------- Modèle

/// Orientations proposées dans le formulaire.
const sortieOrientations = ['N', 'NE', 'E', 'SE', 'S', 'SO', 'O', 'NO'];

/// Cotations de ski de randonnée (montée et descente).
const sortieDifficultes = [
  'F',
  'PD-',
  'PD',
  'PD+',
  'AD-',
  'AD',
  'AD+',
  'D-',
  'D',
  'D+',
  'TD-',
  'TD',
  'TD+',
];

/// Types de neige proposés.
const sortieNeiges = [
  'Petite poudre',
  'Poudreuse',
  'Super powder',
  'Super canadian powder',
  'Soupe',
  'Croûte',
  'Béton',
  'Vieille neige froide',
  'Tassée',
  'Travaillée par le vent',
  'Damé',
  'Trafolée',
  'Moquette',
];

/// Types dont on peut saisir l'épaisseur.
const sortiePoudres = {
  'Petite poudre',
  'Poudreuse',
  'Super powder',
  'Super canadian powder',
};

/// Conditions de neige sur une tranche d'altitude.
class SnowBand {
  SnowBand({this.altitudes = '', this.type = 'Poudreuse', this.epaisseur});

  /// Tranche libre, par exemple « 1800-2400 m ».
  String altitudes;
  String type;

  /// Épaisseur de poudre en cm.
  int? epaisseur;

  Map<String, dynamic> toJson() => {
    'altitudes': altitudes,
    'type': type,
    if (epaisseur != null) 'epaisseur': epaisseur,
  };

  factory SnowBand.fromJson(Map<String, dynamic> j) => SnowBand(
    altitudes: j['altitudes'] as String? ?? '',
    type: j['type'] as String? ?? 'Poudreuse',
    epaisseur: (j['epaisseur'] as num?)?.toInt(),
  );

  @override
  String toString() => [
    if (altitudes.trim().isNotEmpty) altitudes.trim(),
    type,
    if (sortiePoudres.contains(type) && epaisseur != null) '$epaisseur cm',
  ].join(' · ');
}

/// Informations propres au mode d'une sortie, à part de ce que toutes les
/// sorties ont en commun (date, lieu, trace, météo, photos).
///
/// Pour un nouveau genre de sortie (nautique, marche, vélo) : une nouvelle
/// classe à côté de [NeigeInfos], son nom dans [lire], et son formulaire. Les
/// sorties déjà enregistrées ne changent pas.
abstract class SortieInfos {
  const SortieInfos();
  Map<String, dynamic> toJson();

  static SortieInfos lire(String mode, Map<String, dynamic> j) =>
      switch (mode) {
        Sortie.modeNeige => NeigeInfos.fromJson(j),
        _ => AutresInfos(j),
      };
}

/// Sortie d'un mode que cette version de Spot ne connaît pas (sauvegarde
/// d'une version plus récente) : ses informations sont gardées telles quelles.
class AutresInfos extends SortieInfos {
  const AutresInfos(this.json);
  final Map<String, dynamic> json;
  @override
  Map<String, dynamic> toJson() => json;
}

/// Sortie à ski ou en raquettes.
class NeigeInfos extends SortieInfos {
  NeigeInfos();

  int? altitudeSommet;
  int? denivele;
  String? orientation;
  String? diffMontee;
  String? diffDescente;
  int? altitudeDepart;
  int? altitudeChaussage;
  List<SnowBand> neige = [];
  String avalanches = '';

  factory NeigeInfos.fromJson(Map<String, dynamic> j) {
    int? i(String k) => (j[k] as num?)?.toInt();
    return NeigeInfos()
      ..altitudeSommet = i('altitudeSommet')
      ..denivele = i('denivele')
      ..orientation = j['orientation'] as String?
      ..diffMontee = j['diffMontee'] as String?
      ..diffDescente = j['diffDescente'] as String?
      ..altitudeDepart = i('altitudeDepart')
      ..altitudeChaussage = i('altitudeChaussage')
      ..neige = [
        for (final n in (j['neige'] as List? ?? const []))
          SnowBand.fromJson((n as Map).cast<String, dynamic>()),
      ]
      ..avalanches = j['avalanches'] as String? ?? '';
  }

  @override
  Map<String, dynamic> toJson() => {
    'altitudeSommet': ?altitudeSommet,
    'denivele': ?denivele,
    'orientation': ?orientation,
    'diffMontee': ?diffMontee,
    'diffDescente': ?diffDescente,
    'altitudeDepart': ?altitudeDepart,
    'altitudeChaussage': ?altitudeChaussage,
    'neige': [for (final n in neige) n.toJson()],
    'avalanches': avalanches,
  };
}

/// Une sortie de l'utilisateur.
class Sortie {
  Sortie({
    required this.id,
    required this.date,
    this.trackFile,
    this.createdAt,
    this.mode = modeNeige,
    SortieInfos? infos,
  }) : infos = infos ?? SortieInfos.lire(mode, {});

  static const modeNeige = 'neige';

  /// Genre de sortie, qui dit comment lire [infos].
  final String mode;
  final SortieInfos infos;

  /// Informations d'une sortie du mode Neige.
  NeigeInfos get neige => infos as NeigeInfos;

  final String id;
  DateTime date;
  DateTime? createdAt;

  /// Fichier GPX de « Mes traces » (null : sortie sans trace).
  String? trackFile;

  /// Garder la sortie dans l'appli (sinon : publication seule).
  bool keep = true;

  /// L'utilisateur veut la publier (part dès que possible).
  bool publish = false;

  /// Formulaire rempli au moins une fois.
  bool infoDone = false;

  /// L'utilisateur a choisi « Ne plus me rappeler ».
  bool reminderOff = false;

  String participants = '';
  bool anonymous = false;
  String nom = '';
  String massif = '';
  LatLng? sommet;

  /// Point de départ pointé sur la carte (sortie sans trace). Reste sur le
  /// téléphone : il n'est pas publié.
  LatLng? depart;
  String? heureDepart;
  String? heureArrivee;

  /// Prévision mémorisée au départ (texte court).
  String meteoPrevue = '';

  /// Case « Spot avait raison » : cochée par défaut pour une nouvelle sortie.
  bool meteoJuste = true;
  String meteoCommentaire = '';
  String commentaire = '';

  /// Chemins des photos (copiées dans le dossier de l'appli).
  List<String> photos = [];

  /// Publication sur Spot : identifiant et code secret de l'auteur.
  String? publishedId;
  String? publishedToken;
  DateTime? publishedAt;

  bool get hasTrack => trackFile != null;

  /// Publiée et encore visible (moins de 7 jours).
  bool get isOnline =>
      publishedAt != null &&
      DateTime.now().difference(publishedAt!) < const Duration(days: 7);

  /// Sans informations depuis moins de 24 h : Spot le rappelle.
  bool get needsInfo =>
      !infoDone &&
      !reminderOff &&
      DateTime.now().difference(createdAt ?? date) < const Duration(hours: 24);

  String get title => nom.trim().isNotEmpty ? nom.trim() : 'Sortie sans nom';

  Map<String, dynamic> toJson() => {
    'id': id,
    'mode': mode,
    'infos': infos.toJson(),
    'date': date.toIso8601String(),
    if (createdAt != null) 'createdAt': createdAt!.toIso8601String(),
    'trackFile': ?trackFile,
    'keep': keep,
    'publish': publish,
    'infoDone': infoDone,
    'reminderOff': reminderOff,
    'participants': participants,
    'anonymous': anonymous,
    'nom': nom,
    'massif': massif,
    if (sommet != null) 'sommet': [sommet!.latitude, sommet!.longitude],
    if (depart != null) 'depart': [depart!.latitude, depart!.longitude],
    'heureDepart': ?heureDepart,
    'heureArrivee': ?heureArrivee,
    'meteoPrevue': meteoPrevue,
    'meteoJuste': meteoJuste,
    'meteoCommentaire': meteoCommentaire,
    'commentaire': commentaire,
    'photos': photos,
    'publishedId': ?publishedId,
    'publishedToken': ?publishedToken,
    if (publishedAt != null) 'publishedAt': publishedAt!.toIso8601String(),
  };

  /// Enregistrée avant les modes (Spot 2.25.1 et avant) : une sortie de neige,
  /// dont les informations sont mêlées au reste.
  static bool isOld(Map<String, dynamic> j) => j['mode'] is! String;

  factory Sortie.fromJson(Map<String, dynamic> j) {
    final mode = isOld(j) ? modeNeige : j['mode'] as String;
    final s = Sortie(
      mode: mode,
      infos: SortieInfos.lire(
        mode,
        isOld(j) ? j : (j['infos'] as Map? ?? {}).cast<String, dynamic>(),
      ),
      id: j['id'] as String,
      date: DateTime.tryParse(j['date'] as String? ?? '') ?? DateTime.now(),
      trackFile: j['trackFile'] as String?,
      createdAt: DateTime.tryParse(j['createdAt'] as String? ?? ''),
    );
    String str(String k) => j[k] as String? ?? '';
    final som = j['sommet'];
    final dep = j['depart'];
    if (dep is List && dep.length == 2) {
      s.depart = LatLng((dep[0] as num).toDouble(), (dep[1] as num).toDouble());
    }
    s
      ..keep = j['keep'] as bool? ?? true
      ..publish = j['publish'] as bool? ?? false
      ..infoDone = j['infoDone'] as bool? ?? false
      ..reminderOff = j['reminderOff'] as bool? ?? false
      ..participants = str('participants')
      ..anonymous = j['anonymous'] as bool? ?? false
      ..nom = str('nom')
      ..massif = str('massif')
      ..sommet = som is List && som.length == 2
          ? LatLng((som[0] as num).toDouble(), (som[1] as num).toDouble())
          : null
      ..heureDepart = j['heureDepart'] as String?
      ..heureArrivee = j['heureArrivee'] as String?
      ..meteoPrevue = str('meteoPrevue')
      ..meteoJuste = j['meteoJuste'] as bool? ?? false
      ..meteoCommentaire = str('meteoCommentaire')
      ..commentaire = str('commentaire')
      ..photos = [for (final p in (j['photos'] as List? ?? const [])) '$p']
      ..publishedId = j['publishedId'] as String?
      ..publishedToken = j['publishedToken'] as String?
      ..publishedAt = DateTime.tryParse(j['publishedAt'] as String? ?? '');
    return s;
  }

  /// Fiche envoyée au serveur (sans les chemins locaux ni le code secret).
  /// Le serveur ne connaît que les sorties de neige.
  Map<String, dynamic> toPublicJson() => {
    'date': _day(date),
    if (!anonymous && participants.trim().isNotEmpty)
      'participants': participants.trim(),
    'nom': title,
    'altitude_sommet': ?neige.altitudeSommet,
    if (massif.trim().isNotEmpty) 'massif': massif.trim(),
    if (sommet != null)
      'sommet': [_r5(sommet!.latitude), _r5(sommet!.longitude)],
    'denivele': ?neige.denivele,
    'orientation': ?neige.orientation,
    'diff_montee': ?neige.diffMontee,
    'diff_descente': ?neige.diffDescente,
    'altitude_depart': ?neige.altitudeDepart,
    'altitude_chaussage': ?neige.altitudeChaussage,
    'heure_depart': ?heureDepart,
    'heure_arrivee': ?heureArrivee,
    if (meteoPrevue.isNotEmpty) 'meteo_prevue': meteoPrevue,
    'meteo_juste': meteoJuste,
    if (meteoCommentaire.trim().isNotEmpty)
      'meteo_commentaire': meteoCommentaire.trim(),
    if (neige.neige.isNotEmpty)
      'neige': [for (final n in neige.neige) n.toJson()],
    if (neige.avalanches.trim().isNotEmpty)
      'avalanches': neige.avalanches.trim(),
    if (commentaire.trim().isNotEmpty) 'commentaire': commentaire.trim(),
  };
}

double _r5(double v) => (v * 1e5).roundToDouble() / 1e5;

String _day(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Identifiant local d'une sortie (16 caractères).
String newSortieId([Random? random]) {
  final r = random ?? Random.secure();
  return List.generate(
    8,
    (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
}

// ------------------------------------------------------------------ Stockage

/// Liste des sorties de l'utilisateur, la plus récente en premier.
class SortieStore extends ChangeNotifier {
  SortieStore._();
  static final instance = SortieStore._();

  /// Toutes les sorties, tous modes confondus.
  final List<Sortie> items = [];

  /// Les sorties d'un mode, la plus récente en premier.
  List<Sortie> of(String mode) => [
    for (final s in items)
      if (s.mode == mode) s,
  ];

  bool _loaded = false;

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final raw = await readSortiesFile();
      if (raw != null && raw.isNotEmpty) {
        final list = [
          for (final j in jsonDecode(raw) as List)
            (j as Map).cast<String, dynamic>(),
        ];
        items
          ..clear()
          ..addAll([for (final j in list) Sortie.fromJson(j)]);
        _sort();
        if (list.any(Sortie.isOld)) {
          // Passage aux sorties liées à leur mode : l'ancien fichier est gardé.
          await backupSortiesFile('avant-modes');
          await _write();
        }
      }
    } catch (e) {
      debugPrint('Mes sorties illisibles : $e');
      // Ne jamais écraser un fichier illisible : on en garde une copie.
      await backupSortiesFile('illisible');
    }
    if (!kIsWeb) await _recoverTracks();
    notifyListeners();
    // Premier lancement : toutes les traces existantes sont copiées.
    TrackBackup.sync(sortiesJson: _json());
  }

  /// Après « Restaurer mes traces » : les sorties de la sauvegarde qui
  /// manquent reviennent, puis chaque trace sans sortie en reçoit une.
  Future<void> restoreFrom(String? json) async {
    if (json != null) {
      try {
        final have = {for (final s in items) s.id};
        final tracks = {for (final s in items) ?s.trackFile};
        for (final j in jsonDecode(json) as List) {
          final s = Sortie.fromJson((j as Map).cast<String, dynamic>());
          if (have.contains(s.id)) continue;
          if (s.trackFile != null && tracks.contains(s.trackFile)) continue;
          // Les photos restaient dans l'ancienne installation.
          s.photos = [];
          s.keep = true;
          items.add(s);
        }
      } catch (e) {
        debugPrint('Sauvegarde des sorties illisible : $e');
      }
    }
    // Une trace restaurée ne doit pas rester « non gardée ».
    final p = await SharedPreferences.getInstance();
    await p.remove(_kDropped);
    await _recoverTracks();
    _sort();
    await _write();
    notifyListeners();
  }

  /// Traces non gardées volontairement (« Garder dans mon appli » décoché) :
  /// leur fichier reste, mais elles ne reviennent pas dans « Mes sorties ».
  static const _kDropped = 'tracesNonGardees';

  /// Toute trace GPX du téléphone qui n'appartient à aucune sortie (trace
  /// lancée par le bouton Trace, ou d'avant la disparition de « Mes traces »)
  /// devient une sortie, pour rester visible dans « Mes sorties ».
  Future<void> _recoverTracks() async {
    try {
      final p = await SharedPreferences.getInstance();
      final dropped = (p.getStringList(_kDropped) ?? const []).toSet();
      final used = {for (final s in items) ?s.trackFile};
      final busy = await recordingTrackNames();
      var added = 0;
      for (final t in await listTracks()) {
        if (used.contains(t.name) || dropped.contains(t.name)) continue;
        // Trace en cours ou interrompue : pas encore une sortie.
        if (busy.contains(t.name)) continue;
        final date = trackFileDate(t.name) ?? DateTime.now();
        items.add(
          Sortie(id: newSortieId(), date: date, trackFile: t.name)
            ..keep = true
            ..reminderOff = true
            ..nom = 'Trace du ${_frDate(date)}',
        );
        added++;
      }
      if (added > 0) {
        _sort();
        await _write();
      }
    } catch (e) {
      debugPrint('Traces non retrouvées : $e');
    }
  }

  void _sort() => items.sort((a, b) => b.date.compareTo(a.date));

  Future<void> save(Sortie s) async {
    final i = items.indexWhere((x) => x.id == s.id);
    if (i < 0) {
      items.add(s);
    } else {
      items[i] = s;
    }
    _sort();
    await _write();
    notifyListeners();
  }

  Future<void> remove(Sortie s) async {
    items.removeWhere((x) => x.id == s.id);
    for (final p in s.photos) {
      await deleteSortiePhoto(p);
    }
    await _write();
    notifyListeners();
  }

  Future<void> _write() async {
    // Une sortie seulement publiée disparaît d'ici après ses 7 jours.
    bool stays(Sortie s) => s.keep || s.isOnline || !s.infoDone;
    final gone = [
      for (final s in items)
        if (!stays(s) && s.trackFile != null) s.trackFile!,
    ];
    if (gone.isNotEmpty) {
      final p = await SharedPreferences.getInstance();
      await p.setStringList(
        _kDropped,
        {...?p.getStringList(_kDropped), ...gone}.toList(),
      );
    }
    final json = _json();
    await writeSortiesFile(json);
    TrackBackup.sync(sortiesJson: json);
  }

  String _json() => jsonEncode([
    for (final s in items)
      if (s.keep || s.isOnline || !s.infoDone) s.toJson(),
  ]);

  /// Sortie la plus récente qui attend encore ses informations (24 h).
  Sortie? waitingForInfo(String mode) =>
      of(mode).where((s) => s.needsInfo).firstOrNull;
}

// ---------------------------------------------------------- Pré-remplissage

/// Valeurs calculées à partir d'une trace.
class TrackFacts {
  TrackFacts({
    required this.highest,
    this.highestElevation,
    this.startElevation,
    this.ascent,
    this.orientation,
    this.start,
    this.end,
  });

  /// Point le plus haut (ou le plus éloigné du départ sans altitude).
  final LatLng highest;
  final double? highestElevation;
  final double? startElevation;
  final int? ascent;
  final String? orientation;
  final DateTime? start;
  final DateTime? end;
}

/// Calcule ce qui peut l'être à partir de la trace.
TrackFacts? trackFacts(List<TrackPoint> pts) {
  if (pts.isEmpty) return null;
  final smooth = smoothElevations(pts);
  var hi = -1;
  for (var i = 0; i < pts.length; i++) {
    if (smooth[i] != null && (hi < 0 || smooth[i]! > smooth[hi]!)) hi = i;
  }
  if (hi < 0) {
    // Pas d'altitude : le point le plus éloigned du départ.
    const d = Distance();
    var best = 0.0;
    hi = 0;
    for (var i = 0; i < pts.length; i++) {
      final m = d(pts.first.position, pts[i].position);
      if (m > best) {
        best = m;
        hi = i;
      }
    }
  }
  final startEle = smooth.firstWhere((e) => e != null, orElse: () => null);
  return TrackFacts(
    highest: pts[hi].position,
    highestElevation: smooth[hi],
    startElevation: startEle,
    ascent: smooth.any((e) => e != null) ? smoothedAscent(smooth) : null,
    orientation: descentOrientation(pts, smooth, hi),
    start: pts.first.time.millisecondsSinceEpoch == 0 ? null : pts.first.time,
    end: pts.last.time.millisecondsSinceEpoch == 0 ? null : pts.last.time,
  );
}

/// Altitudes lissées (moyenne glissante sur 5 points) : l'altitude GPS
/// saute de plusieurs mètres d'un point à l'autre.
List<double?> smoothElevations(List<TrackPoint> pts, {int half = 2}) => [
  for (var i = 0; i < pts.length; i++)
    () {
      if (pts[i].elevation == null) return null;
      var sum = 0.0, n = 0;
      for (var k = max(0, i - half); k <= min(pts.length - 1, i + half); k++) {
        final e = pts[k].elevation;
        if (e != null) {
          sum += e;
          n++;
        }
      }
      return sum / n;
    }(),
];

/// Dénivelé positif avec une hystérésis de 10 m (le bruit restant ne compte pas).
int smoothedAscent(List<double?> ele, {double threshold = 10}) {
  double? ref;
  var up = 0.0;
  for (final e in ele) {
    if (e == null) continue;
    if (ref == null) {
      ref = e;
    } else if (e - ref >= threshold) {
      up += e - ref;
      ref = e;
    } else if (ref - e >= threshold) {
      ref = e;
    }
  }
  return up.round();
}

/// Orientation de la pente descendue : direction moyenne de la descente,
/// du sommet jusqu'à 300 m plus bas (ou la moitié du dénivelé descendu).
String? descentOrientation(List<TrackPoint> pts, List<double?> ele, int top) {
  final topEle = ele[top];
  if (topEle == null || top >= pts.length - 1) return null;
  double? low;
  for (var i = top + 1; i < pts.length; i++) {
    final e = ele[i];
    if (e != null && (low == null || e < low)) low = e;
  }
  if (low == null || topEle - low < 50) return null;
  final target = topEle - min(300.0, (topEle - low) / 2);
  var j = top + 1;
  while (j < pts.length - 1 && (ele[j] == null || ele[j]! > target)) {
    j++;
  }
  final b = bearing(pts[top].position, pts[j].position);
  return sortieOrientations[((b + 22.5) % 360 ~/ 45)];
}

/// Cap de [a] vers [b], en degrés (0 = nord, 90 = est).
double bearing(LatLng a, LatLng b) {
  final p1 = a.latitudeInRad, p2 = b.latitudeInRad;
  final dl = b.longitudeInRad - a.longitudeInRad;
  final y = sin(dl) * cos(p2);
  final x = cos(p1) * sin(p2) - sin(p1) * cos(p2) * cos(dl);
  return (atan2(y, x) * 180 / pi + 360) % 360;
}

/// Heure au format « 08:45 ».
String hhmm(DateTime t) {
  final l = t.toLocal();
  return '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
}

/// Date d'une trace d'après son nom de fichier (« 20261216_101500.gpx »).
DateTime? trackFileDate(String name) {
  final m = RegExp(r'^(\d{4})(\d{2})(\d{2})_(\d{2})(\d{2})(\d{2})')
      .firstMatch(name);
  if (m == null) return null;
  final v = [for (var i = 1; i <= 6; i++) int.parse(m[i]!)];
  return DateTime(v[0], v[1], v[2], v[3], v[4], v[5]);
}

const _mois = [
  'janvier',
  'février',
  'mars',
  'avril',
  'mai',
  'juin',
  'juillet',
  'août',
  'septembre',
  'octobre',
  'novembre',
  'décembre',
];

String _frDate(DateTime d) => '${d.day} ${_mois[d.month - 1]} ${d.year}';

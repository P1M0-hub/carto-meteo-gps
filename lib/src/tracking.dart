import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'gpx.dart';
import 'permissions.dart';
import 'spot_brand.dart';
import 'track_store.dart';

/// Gère la position GPS et l'enregistrement des traces.
class TrackRecorder extends ChangeNotifier {
  final List<TrackPoint> points = [];
  Position? lastPosition;
  bool recording = false;
  bool paused = false;
  DateTime? startedAt;

  /// Enregistrement lancé par « Ma sortie » (et pas par le simple bouton Trace).
  bool sortie = false;

  /// Météo prévue au départ de la sortie (gardée avec l'enregistrement).
  String meteoPrevue = '';

  /// Enregistrement en cours gardé dans les réglages : si Android ferme Spot,
  /// il est retrouvé et proposé à la reprise au lancement suivant.
  static const _kState = 'enregistrementEnCours';

  /// Android : garder Spot vivant quand on le ferme pendant un enregistrement.
  static const _bg = MethodChannel('spot/background');

  /// Début de la pause en cours, et total des pauses terminées.
  DateTime? _pausedAt;
  Duration _pausedTotal = Duration.zero;

  /// Appelé à chaque point enregistré (partage de position en direct).
  void Function(List<TrackPoint> points)? onPoint;

  /// Durée de la sortie, pauses non comptées (figée pendant une pause).
  Duration get activeDuration {
    if (startedAt == null) return Duration.zero;
    final end = _pausedAt ?? DateTime.now();
    return end.difference(startedAt!) - _pausedTotal;
  }

  /// Fichier GPX en cours (nom), pour relier la trace à « Ma sortie ».
  String? get currentFileName => _currentFile?.name;
  StoredTrack? _currentFile;
  String? _currentName;
  StreamSubscription<Position>? _sub;
  String? error;

  /// Explication affichée avant chaque fenêtre d'autorisation Android
  /// (branchée par l'écran de carte). Renvoie true pour continuer.
  Future<bool> Function(LocationPrompt kind)? explain;

  bool get following => _sub != null;

  /// Vérifie que la localisation est active et autorisée.
  Future<bool> ensurePermission() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      if (explain != null) {
        if (await explain!(LocationPrompt.serviceOff)) {
          await Geolocator.openLocationSettings();
        }
        return false;
      }
      error = 'La localisation est désactivée sur cet appareil.';
      notifyListeners();
      return false;
    }
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) {
      if (explain != null && !await explain!(LocationPrompt.ask)) return false;
      perm = await Geolocator.requestPermission();
    }
    if (perm == LocationPermission.deniedForever && explain != null) {
      if (await explain!(LocationPrompt.blocked)) {
        await Geolocator.openAppSettings();
      }
      return false;
    }
    if (perm == LocationPermission.denied ||
        perm == LocationPermission.deniedForever) {
      error = 'Autorisation de localisation refusée.';
      notifyListeners();
      return false;
    }
    error = null;
    return true;
  }

  LocationSettings _settings({required bool background}) {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return AndroidSettings(
        accuracy: LocationAccuracy.best,
        distanceFilter: 5,
        intervalDuration: const Duration(seconds: 2),
        // Service au premier plan : l'enregistrement continue écran éteint.
        foregroundNotificationConfig: background
            ? const ForegroundNotificationConfig(
                notificationTitle: 'Enregistrement de la trace',
                notificationText: 'Spot enregistre votre parcours.',
                // Soleil blanc sur fond transparent (barre d'état).
                notificationIcon: AndroidResource(
                  name: 'ic_stat_spot',
                  defType: 'drawable',
                ),
                color: spotYellow,
                enableWakeLock: true,
                setOngoing: true,
              )
            : null,
      );
    }
    if (!kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.iOS ||
            defaultTargetPlatform == TargetPlatform.macOS)) {
      return AppleSettings(
        accuracy: LocationAccuracy.best,
        distanceFilter: 5,
        activityType: ActivityType.fitness,
        pauseLocationUpdatesAutomatically: false,
        allowBackgroundLocationUpdates: background,
        showBackgroundLocationIndicator: background,
      );
    }
    return const LocationSettings(
      accuracy: LocationAccuracy.best,
      distanceFilter: 5,
    );
  }

  Future<void> _listen({required bool background}) async {
    await _sub?.cancel();
    _sub =
        Geolocator.getPositionStream(
          locationSettings: _settings(background: background),
        ).listen(
          _onPosition,
          onError: (Object e) {
            // Navigateur : « position indisponible » passagère, le suivi
            // continue tout seul. Inutile d'alerter à chaque fois.
            if (kIsWeb && e is PositionUpdateException) return;
            error = 'Erreur GPS : $e';
            notifyListeners();
          },
        );
  }

  /// Affiche la position sans enregistrer.
  Future<Position?> locateOnce() async {
    if (!await ensurePermission()) return null;
    try {
      final p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 20),
        ),
      );
      lastPosition = p;
      notifyListeners();
      if (_sub == null) await _listen(background: false);
      return p;
    } catch (e) {
      error = 'Position introuvable : $e';
      notifyListeners();
      return null;
    }
  }

  Future<void> start({bool sortie = false}) async {
    if (!await ensurePermission()) return;
    points.clear();
    this.sortie = sortie;
    meteoPrevue = '';
    recording = true;
    paused = false;
    _pausedAt = null;
    _pausedTotal = Duration.zero;
    startedAt = DateTime.now();
    _currentName = 'Trace ${DateFormat('yyyy-MM-dd HH:mm').format(startedAt!)}';
    _currentFile = await newTrack(
      '${DateFormat('yyyyMMdd_HHmmss').format(startedAt!)}.gpx',
    );
    await _listen(background: true);
    await _saveState();
    notifyListeners();
  }

  /// Enregistrement interrompu (Spot fermé par Android ou par l'utilisateur),
  /// ou null s'il n'y en a pas.
  static Future<InterruptedRecording?> interrupted() async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(_kState);
      if (raw == null) return null;
      final m = jsonDecode(raw) as Map<String, dynamic>;
      final file = await newTrack(m['file'] as String);
      List<TrackPoint> pts = const [];
      try {
        pts = parseGpx(await file.read());
      } catch (_) {
        // Fermé avant le premier point : fichier pas encore écrit.
      }
      return InterruptedRecording._(m, file, pts);
    } catch (_) {
      return null;
    }
  }

  /// Retrouve un enregistrement interrompu. [listen] relance le GPS pour
  /// continuer la trace ; sinon, il ne reste qu'à l'arrêter avec [stop].
  Future<bool> restore(InterruptedRecording r, {required bool listen}) async {
    if (listen && !await ensurePermission()) return false;
    final m = r._state;
    points
      ..clear()
      ..addAll(r.points);
    _currentFile = r.file;
    _currentName = m['name'] as String?;
    startedAt =
        DateTime.tryParse(m['started'] as String? ?? '') ??
        (r.points.isNotEmpty ? r.points.first.time : DateTime.now());
    _pausedTotal = Duration(
      milliseconds: (m['pausedMs'] as num?)?.toInt() ?? 0,
    );
    sortie = m['sortie'] == true;
    meteoPrevue = m['meteo'] as String? ?? '';
    // Le temps où Spot était fermé compte comme une pause.
    final last = r.points.isNotEmpty ? r.points.last.time : startedAt!;
    final closed = DateTime.now().difference(last);
    if (closed > Duration.zero) _pausedTotal += closed;
    paused = false;
    _pausedAt = null;
    recording = true;
    if (listen) await _listen(background: true);
    await _saveState();
    notifyListeners();
    return true;
  }

  /// Garde l'état de l'enregistrement (et le dit au côté Android).
  Future<void> _saveState() async {
    _activeTrack = recording ? _currentFile?.name : null;
    try {
      final p = await SharedPreferences.getInstance();
      if (!recording || _currentFile == null) {
        await p.remove(_kState);
      } else {
        await p.setString(
          _kState,
          jsonEncode({
            'file': _currentFile!.name,
            'name': _currentName,
            'started': startedAt?.toIso8601String(),
            'pausedMs': _pausedTotal.inMilliseconds,
            'sortie': sortie,
            'meteo': meteoPrevue,
          }),
        );
      }
    } catch (_) {}
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        await _bg.invokeMethod('keepAlive', recording);
      } catch (_) {}
    }
  }

  /// Écrit tout de suite la trace sur le téléphone (Spot passe en arrière-plan).
  Future<void> flush() async {
    if (!recording) return;
    await _save();
    await _saveState();
  }

  void togglePause() {
    paused = !paused;
    if (paused) {
      _pausedAt = DateTime.now();
    } else if (_pausedAt != null) {
      _pausedTotal += DateTime.now().difference(_pausedAt!);
      _pausedAt = null;
    }
    _saveState();
    notifyListeners();
  }

  /// Météo prévue au départ, gardée pour la reprise.
  void setMeteoPrevue(String t) {
    meteoPrevue = t;
    if (recording) _saveState();
  }

  /// Arrête l'enregistrement et renvoie le fichier GPX écrit.
  Future<StoredTrack?> stop() async {
    recording = false;
    paused = false;
    _pausedAt = null;
    // On garde le suivi de position, mais sans service en arrière-plan.
    await _listen(background: false);
    final f = await _save();
    _currentFile = null;
    sortie = false;
    await _saveState();
    notifyListeners();
    return f;
  }

  Future<StoredTrack?> _save() async {
    final f = _currentFile;
    if (f == null || points.isEmpty) return null;
    await f.write(buildGpx(_currentName ?? 'Trace', points));
    return f;
  }

  void _onPosition(Position p) {
    lastPosition = p;
    if (recording && !paused) {
      // Ignore les points trop imprécis.
      if (p.accuracy <= 50) {
        points.add(
          TrackPoint(
            LatLng(p.latitude, p.longitude),
            p.timestamp,
            elevation: p.altitude == 0 ? null : p.altitude,
            accuracy: p.accuracy,
          ),
        );
        // Sauvegarde régulière pour ne rien perdre si l'app est fermée.
        if (points.length % 5 == 0) _save();
        onPoint?.call(points);
      }
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}

/// Enregistrement retrouvé au lancement : Spot avait été fermé pendant une
/// trace ou une sortie.
class InterruptedRecording {
  InterruptedRecording._(this._state, this.file, this.points);
  final Map<String, dynamic> _state;
  final StoredTrack file;
  final List<TrackPoint> points;

  bool get sortie => _state['sortie'] == true;

  /// Heure du dernier point enregistré (ou du départ).
  DateTime? get lastTime => points.isNotEmpty
      ? points.last.time.toLocal()
      : DateTime.tryParse(_state['started'] as String? ?? '')?.toLocal();
}

String? _activeTrack;

/// Fichiers GPX d'un enregistrement en cours ou interrompu : ils ne sont pas
/// encore des sorties.
Future<Set<String>> recordingTrackNames() async {
  final names = {?_activeTrack};
  try {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(TrackRecorder._kState);
    if (raw != null) {
      final f = (jsonDecode(raw) as Map)['file'];
      if (f is String) names.add(f);
    }
  } catch (_) {}
  return names;
}

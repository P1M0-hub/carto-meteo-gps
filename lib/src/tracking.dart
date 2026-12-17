import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:path_provider/path_provider.dart';

import 'gpx.dart';
import 'permissions.dart';
import 'spot_brand.dart';

/// Gère la position GPS et l'enregistrement des traces.
class TrackRecorder extends ChangeNotifier {
  final List<TrackPoint> points = [];
  Position? lastPosition;
  bool recording = false;
  bool paused = false;
  DateTime? startedAt;
  File? _currentFile;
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
    if (!kIsWeb && Platform.isAndroid) {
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
    if (!kIsWeb && (Platform.isIOS || Platform.isMacOS)) {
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

  Future<void> start() async {
    if (!await ensurePermission()) return;
    points.clear();
    recording = true;
    paused = false;
    startedAt = DateTime.now();
    _currentName = 'Trace ${DateFormat('yyyy-MM-dd HH:mm').format(startedAt!)}';
    final dir = await tracksDirectory();
    _currentFile = File(
      '${dir.path}/${DateFormat('yyyyMMdd_HHmmss').format(startedAt!)}.gpx',
    );
    await _listen(background: true);
    notifyListeners();
  }

  void togglePause() {
    paused = !paused;
    notifyListeners();
  }

  /// Arrête l'enregistrement et renvoie le fichier GPX écrit.
  Future<File?> stop() async {
    recording = false;
    paused = false;
    // On garde le suivi de position, mais sans service en arrière-plan.
    await _listen(background: false);
    final f = await _save();
    _currentFile = null;
    notifyListeners();
    return f;
  }

  Future<File?> _save() async {
    final f = _currentFile;
    if (f == null || points.isEmpty) return null;
    await f.writeAsString(buildGpx(_currentName ?? 'Trace', points));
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
        if (points.length % 20 == 0) _save();
      }
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  static Future<Directory> tracksDirectory() async {
    final base = await getApplicationDocumentsDirectory();
    final d = Directory('${base.path}/CartoMeteoGPS/traces');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  static Future<List<File>> listTracks() async {
    final d = await tracksDirectory();
    final files =
        d
            .listSync()
            .whereType<File>()
            .where((f) => f.path.toLowerCase().endsWith('.gpx'))
            .toList()
          ..sort((a, b) => b.path.compareTo(a.path));
    return files;
  }
}

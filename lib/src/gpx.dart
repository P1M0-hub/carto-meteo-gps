import 'package:latlong2/latlong.dart';

class TrackPoint {
  TrackPoint(this.position, this.time, {this.elevation, this.accuracy});
  final LatLng position;
  final DateTime time;
  final double? elevation;
  final double? accuracy;
}

String _esc(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

/// Génère un fichier GPX 1.1 à partir d'une liste de points.
String buildGpx(String name, List<TrackPoint> points) {
  final b = StringBuffer()
    ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
    ..writeln(
      '<gpx version="1.1" creator="Carto Météo GPS" '
      'xmlns="http://www.topografix.com/GPX/1/1">',
    )
    ..writeln(
      '  <metadata><name>${_esc(name)}</name>'
      '${points.isEmpty ? '' : '<time>${points.first.time.toUtc().toIso8601String()}</time>'}'
      '</metadata>',
    )
    ..writeln('  <trk><name>${_esc(name)}</name><trkseg>');
  for (final p in points) {
    b.write(
      '    <trkpt lat="${p.position.latitude.toStringAsFixed(7)}" '
      'lon="${p.position.longitude.toStringAsFixed(7)}">',
    );
    if (p.elevation != null)
      b.write('<ele>${p.elevation!.toStringAsFixed(1)}</ele>');
    b.writeln('<time>${p.time.toUtc().toIso8601String()}</time></trkpt>');
  }
  b
    ..writeln('  </trkseg></trk>')
    ..writeln('</gpx>');
  return b.toString();
}

/// Lecture minimale d'un GPX (points de trace uniquement).
List<TrackPoint> parseGpx(String xml) {
  final re = RegExp(
    r'<trkpt[^>]*lat="([-\d.]+)"[^>]*lon="([-\d.]+)"[^>]*>(.*?)</trkpt>',
    dotAll: true,
  );
  final eleRe = RegExp(r'<ele>([-\d.]+)</ele>');
  final timeRe = RegExp(r'<time>([^<]+)</time>');
  return [
    for (final m in re.allMatches(xml))
      TrackPoint(
        LatLng(double.parse(m[1]!), double.parse(m[2]!)),
        DateTime.tryParse(timeRe.firstMatch(m[3]!)?[1] ?? '') ??
            DateTime.fromMillisecondsSinceEpoch(0),
        elevation: double.tryParse(eleRe.firstMatch(m[3]!)?[1] ?? ''),
      ),
  ];
}

/// Statistiques simples d'une trace.
class TrackStats {
  TrackStats(List<TrackPoint> pts)
    : distanceMeters = _distance(pts),
      duration = pts.length < 2
          ? Duration.zero
          : pts.last.time.difference(pts.first.time),
      ascent = _ascent(pts);

  final double distanceMeters;
  final Duration duration;
  final double ascent;

  static const _calc = Distance();

  static double _distance(List<TrackPoint> pts) {
    var d = 0.0;
    for (var i = 1; i < pts.length; i++) {
      d += _calc(pts[i - 1].position, pts[i].position);
    }
    return d;
  }

  // Dénivelé positif avec un seuil de 3 m pour filtrer le bruit GPS.
  static double _ascent(List<TrackPoint> pts) {
    double? ref;
    var up = 0.0;
    for (final p in pts) {
      final e = p.elevation;
      if (e == null) continue;
      if (ref == null) {
        ref = e;
      } else if (e - ref >= 3) {
        up += e - ref;
        ref = e;
      } else if (ref - e >= 3) {
        ref = e;
      }
    }
    return up;
  }
}

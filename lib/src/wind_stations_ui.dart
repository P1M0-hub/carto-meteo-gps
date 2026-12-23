import 'dart:math' as math;

import 'package:flutter_map/flutter_map.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'weather.dart' show WeatherField, windDirectionName;
import 'weather_layers.dart';
import 'wind_stations.dart';

/// Couleur d'une vitesse de vent : mêmes paliers que la couche Vent.
Color windColor(double kmh) =>
    colorFor(WeatherField.wind, kmh) ?? windScale.first.$2;

/// Balises de vent sur la carte : flèche dans le sens du vent, puis moyenne
/// et rafale en km/h. Quand elles se chevauchent, la plus ventée reste ;
/// les autres apparaissent en zoomant.
class WindStationsLayer extends StatelessWidget {
  const WindStationsLayer({
    super.key,
    required this.stations,
    required this.onTap,
  });
  final List<WindStation> stations;
  final ValueChanged<WindStation> onTap;

  static const _w = 52.0, _h = 46.0;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    return MarkerLayer(
      markers: [
        for (final s in visibleWindStations(stations, MapCamera.of(context)))
          Marker(
            key: ValueKey(s.id),
            point: s.position,
            width: _w,
            height: _h,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => onTap(s),
              child: Opacity(
                opacity: s.age(now) > windStationOld ? 0.5 : 1,
                child: WindStationMark(station: s),
              ),
            ),
          ),
      ],
    );
  }
}

/// Balises de l'écran sans chevauchement, les plus ventées d'abord.
List<WindStation> visibleWindStations(List<WindStation> all, MapCamera camera) {
  double force(WindStation s) => s.gust.isNaN ? s.average : s.gust;
  final sorted = [...all]
    ..sort((a, b) {
      final c = force(b).compareTo(force(a));
      return c != 0 ? c : a.id.compareTo(b.id);
    });
  const w = WindStationsLayer._w, h = WindStationsLayer._h;
  final screen = (Offset.zero & camera.nonRotatedSize).inflate(w);
  final taken = <(int, int), List<Offset>>{};
  final out = <WindStation>[];
  for (final s in sorted) {
    final p = camera.latLngToScreenOffset(s.position);
    if (!screen.contains(p)) continue;
    final cx = (p.dx / w).floor(), cy = (p.dy / h).floor();
    var free = true;
    for (var x = cx - 1; x <= cx + 1 && free; x++) {
      for (var y = cy - 1; y <= cy + 1 && free; y++) {
        free = !(taken[(x, y)] ?? const []).any(
          (o) => (o.dx - p.dx).abs() < w && (o.dy - p.dy).abs() < h,
        );
      }
    }
    if (!free) continue;
    taken.putIfAbsent((cx, cy), () => []).add(p);
    out.add(s);
  }
  return out;
}

class WindStationMark extends StatelessWidget {
  const WindStationMark({super.key, required this.station});
  final WindStation station;

  @override
  Widget build(BuildContext context) {
    final s = station;
    final c = windColor(s.average);
    final ink = s.average >= 60 ? Colors.white : Colors.black;
    return Column(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (s.direction.isNaN || s.average < 1)
          // Vent nul ou direction inconnue : un simple rond.
          Container(
            width: 12,
            height: 12,
            margin: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: c,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.black, width: 1.5),
            ),
          )
        else
          Transform.rotate(
            // L'icône pointe vers le haut ; on la tourne vers où va le vent.
            angle: (s.direction + 180) * math.pi / 180,
            child: Stack(
              alignment: Alignment.center,
              children: [
                const Icon(Icons.navigation, size: 25, color: Colors.black),
                Icon(Icons.navigation, size: 19, color: c),
              ],
            ),
          ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          decoration: BoxDecoration(
            color: c,
            borderRadius: BorderRadius.circular(5),
            border: Border.all(color: Colors.black),
          ),
          child: Text.rich(
            TextSpan(
              text: '${s.average.round()}',
              children: [
                if (!s.gust.isNaN)
                  TextSpan(
                    text: ' | ${s.gust.round()}',
                    style: const TextStyle(fontWeight: FontWeight.w500),
                  ),
              ],
            ),
            maxLines: 1,
            style: TextStyle(
              fontSize: 10.5,
              height: 1.25,
              fontWeight: FontWeight.w800,
              color: ink,
            ),
          ),
        ),
      ],
    );
  }
}

/// Fiche d'une balise : vent, rafale, direction, heure de la mesure.
void showWindStation(BuildContext context, WindStation s) {
  String speed(double v) =>
      v.isNaN ? 'non mesuré' : '${v.round()} km/h (${(v / 1.852).round()} nds)';
  final minutes = math.max(0, s.age(DateTime.now()).inMinutes);
  final ago = minutes < 60
      ? 'il y a $minutes min'
      : 'il y a ${minutes ~/ 60} h ${(minutes % 60).toString().padLeft(2, '0')}';
  showModalBottomSheet<void>(
    context: context,
    builder: (ctx) {
      Widget line(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          children: [
            SizedBox(width: 120, child: Text(label)),
            Expanded(
              child: Text(
                value,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      );
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                s.elevation.isNaN
                    ? s.name
                    : '${s.name} · ${s.elevation.round()} m',
                style: Theme.of(ctx).textTheme.titleMedium,
              ),
              Text(
                'Balise ${s.network} · mesure de '
                '${DateFormat('HH:mm', 'fr_FR').format(s.time.toLocal())}, '
                '$ago',
                style: TextStyle(
                  color: minutes >= 60 ? Colors.red.shade700 : Colors.black54,
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 8),
              line('Vent moyen', speed(s.average)),
              line('Rafale', speed(s.gust)),
              line(
                'Direction',
                s.direction.isNaN
                    ? 'non mesurée'
                    : 'vient du ${windDirectionName(s.direction)} '
                          '(${s.direction.round()}°)',
              ),
              if (!s.temperature.isNaN)
                line(
                  'Température',
                  '${s.temperature.toStringAsFixed(1).replaceAll('.', ',')} °C',
                ),
              if (s.url case final url?)
                TextButton.icon(
                  style: TextButton.styleFrom(padding: EdgeInsets.zero),
                  icon: const Icon(Icons.open_in_new, size: 18),
                  label: const Text('Historique sur le site du réseau'),
                  onPressed: () => launchUrl(
                    Uri.parse(url),
                    mode: LaunchMode.externalApplication,
                  ),
                ),
              const Text(
                windStationsAttribution,
                style: TextStyle(color: Colors.black45, fontSize: 11),
              ),
            ],
          ),
        ),
      );
    },
  );
}

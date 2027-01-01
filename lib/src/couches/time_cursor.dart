import 'dart:async';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../radar.dart';
import '../spot_brand.dart';
import '../weather_layers.dart';
import 'band_row.dart';

/// Moment affiché par les couches qui défilent dans le temps.
class TimeCursor extends ChangeNotifier {
  /// Cran du curseur : rang dans la liste des heures (ou des jours) de la
  /// couche affichée.
  int index = 0;

  /// Vrai pendant qu'on fait glisser le curseur du temps : la date des
  /// données s'affiche en haut de l'écran.
  bool scrubbing = false;
  Timer? _hide;

  void startScrub() {
    _hide?.cancel();
    scrubbing = true;
    notifyListeners();
  }

  /// Garde la date affichée en haut quelques secondes après le dernier
  /// geste, le temps d'utiliser les flèches.
  void keepBanner() {
    _hide?.cancel();
    if (!scrubbing) {
      scrubbing = true;
      notifyListeners();
    }
    _hide = Timer(const Duration(seconds: 4), () {
      scrubbing = false;
      notifyListeners();
    });
  }

  @override
  void dispose() {
    _hide?.cancel();
    super.dispose();
  }
}

/// Barre du temps : une flèche de chaque côté avance ou recule d'un cran.
/// La flèche gauche écarte aussi le curseur du bord de l'écran, d'où part
/// le geste « retour » d'Android.
class TimeBar extends StatelessWidget {
  const TimeBar({
    super.key,
    required this.cursor,
    required this.times,
    required this.daily,
    required this.format,
    required this.onIndex,
    this.steps = const [],
  });

  final TimeCursor cursor;
  final List<DateTime> times;
  final bool daily;
  final DateFormat format;
  final ValueChanged<int> onIndex;

  /// Précipitations : crans du radar, du radar prolongé et de la prévision.
  final List<PrecipStep> steps;

  /// Largeur des flèches, marge du curseur à chaque bout.
  static const _arrowWidth = 38.0;
  static const _inset = 18.0;

  @override
  Widget build(BuildContext context) {
    final index = cursor.index;
    final n = times.length;
    final radar = steps.where((s) => s.radar).length;
    final estimate = steps.where((s) => s.estimate).length;
    Widget arrow(IconData icon, String tip, int step) {
      final h = index + step;
      return IconButton(
        tooltip: tip,
        constraints: const BoxConstraints.tightFor(
          width: _arrowWidth,
          height: 44,
        ),
        padding: EdgeInsets.zero,
        onPressed: h < 0 || h >= n
            ? null
            : () {
                onIndex(h);
                cursor.keepBanner();
              },
        icon: circledArrow(icon, h >= 0 && h < n),
      );
    }

    return Column(
      children: [
        Row(
          children: [
            arrow(Icons.chevron_left, 'Reculer d\'un cran', -1),
            Expanded(
              child: SizedBox(
                height: 44,
                // Bouton du curseur agrandi (×1,7) pour le doigt.
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 6,
                    thumbShape: const RoundSliderThumbShape(
                      enabledThumbRadius: 17,
                    ),
                    overlayShape: const RoundSliderOverlayShape(
                      overlayRadius: 26,
                    ),
                    showValueIndicator: ShowValueIndicator.onDrag,
                  ),
                  // Sans « divisions » : les crans du radar et de la
                  // prévision n'ont pas la même largeur.
                  child: Slider(
                    value: timePosition(
                      index.clamp(0, n - 1),
                      n,
                      radar,
                      estimate,
                    ),
                    label: format.format(times[index.clamp(0, n - 1)]),
                    semanticFormatterCallback: (_) =>
                        format.format(times[index.clamp(0, n - 1)]),
                    padding: const EdgeInsets.symmetric(horizontal: _inset),
                    onChanged: (v) =>
                        onIndex(timeIndexAt(v, n, radar, estimate)),
                    onChangeStart: (_) => cursor.startScrub(),
                    onChangeEnd: (_) => cursor.keepBanner(),
                  ),
                ),
              ),
            ),
            arrow(Icons.chevron_right, 'Avancer d\'un cran', 1),
          ],
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: _arrowWidth),
          child: TimeTicks(
            times: times,
            daily: daily,
            inset: _inset,
            current: index,
            radarCount: radar,
            estimateCount: estimate,
          ),
        ),
      ],
    );
  }
}

/// Rectangle noir en haut de la carte, avec la date et l'heure des données
/// affichées.
class TimeBanner extends StatelessWidget {
  const TimeBanner({
    super.key,
    required this.cursor,
    required this.times,
    required this.daily,
    required this.onIndex,
    this.step,
  });

  final TimeCursor cursor;
  final List<DateTime> times;
  final bool daily;
  final ValueChanged<int> onIndex;

  /// Précipitations : cran affiché, mesuré ou prévu.
  final PrecipStep? step;

  @override
  Widget build(BuildContext context) {
    final index = cursor.index;
    final t = times[index.clamp(0, times.length - 1)];
    final text = DateFormat(
      daily ? 'EEEE d MMMM' : 'EEEE d MMMM · HH:mm',
      'fr_FR',
    ).format(t);
    Widget arrow(IconData icon, int step) {
      final h = index + step;
      final ok = h >= 0 && h < times.length;
      return IconButton(
        // Zone à toucher de 48 (40 avant, +20 %), plus large que le cercle.
        constraints: const BoxConstraints.tightFor(width: 48, height: 48),
        padding: EdgeInsets.zero,
        onPressed: ok
            ? () {
                onIndex(h);
                cursor.keepBanner();
              }
            : null,
        icon: circledArrow(icon, ok),
      );
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: spotYellow, width: 1.5),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            arrow(Icons.chevron_left, -1),
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  text[0].toUpperCase() + text.substring(1),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (step case final s?)
                  Text(
                    switch (s.source) {
                      PrecipSource.radar => 'Radar (mesuré)',
                      PrecipSource.estimate => 'Radar prolongé (estimation)',
                      PrecipSource.forecast => 'Prévision',
                    },
                    style: TextStyle(
                      color: switch (s.source) {
                        PrecipSource.radar => radarColor,
                        PrecipSource.estimate => radarEstimateColor,
                        PrecipSource.forecast => Colors.white70,
                      },
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
              ],
            ),
            arrow(Icons.chevron_right, 1),
          ],
        ),
      ),
    );
  }
}

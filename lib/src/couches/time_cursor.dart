import 'dart:async';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../radar.dart';
import '../spot_brand.dart';
import '../weather_layers.dart';

/// Moment affiché par les couches qui défilent dans le temps.
class TimeCursor extends ChangeNotifier {
  /// Cran du curseur : rang dans la liste des heures (ou des jours) de la
  /// couche affichée.
  int index = 0;

  /// Vrai pendant qu'on fait défiler le temps, et quelques secondes après : le
  /// radar n'est pas relu pendant ce temps.
  bool scrubbing = false;
  Timer? _end;

  void startScrub() {
    _end?.cancel();
    scrubbing = true;
  }

  void endScrub() {
    startScrub();
    _end = Timer(const Duration(seconds: 4), () => scrubbing = false);
  }

  @override
  void dispose() {
    _end?.cancel();
    super.dispose();
  }
}

/// Le temps de la couche affichée, pour le panneau du bas.
class TimeLine {
  const TimeLine({
    required this.cursor,
    required this.times,
    required this.daily,
    required this.onIndex,
    this.loading = false,
    this.steps = const [],
  });

  final TimeCursor cursor;
  final List<DateTime> times;

  /// Un cran par jour, et non par heure.
  final bool daily;
  final bool loading;
  final ValueChanged<int> onIndex;

  /// Précipitations : crans du radar, du radar prolongé et de la prévision.
  final List<PrecipStep> steps;

  int get index => times.isEmpty ? 0 : cursor.index.clamp(0, times.length - 1);

  String get label {
    if (times.isEmpty) return loading ? 'Chargement…' : 'Pas de données';
    final t = DateFormat(
      daily ? 'EEEE d MMMM' : 'EEE d MMM · HH:mm',
      'fr_FR',
    ).format(times[index]);
    return t[0].toUpperCase() + t.substring(1);
  }

  /// Cran à [hours] heures d'ici, ou le bout de la période.
  int jump(int hours) {
    final to = times[index].add(Duration(hours: hours));
    if (hours < 0) {
      final i = times.lastIndexWhere((t) => !t.isAfter(to));
      return i < 0 ? 0 : i;
    }
    final i = times.indexWhere((t) => !t.isBefore(to));
    return i < 0 ? times.length - 1 : i;
  }

  void _go(int i) {
    onIndex(i);
    cursor.endScrub();
  }
}

/// Date et heure affichées, entre les flèches : un cran, ou 12 heures.
class TimeArrows extends StatelessWidget {
  const TimeArrows(this.time, {super.key});
  final TimeLine time;

  @override
  Widget build(BuildContext context) {
    final i = time.index, n = time.times.length;
    Widget arrow(IconData icon, String tip, int Function() to) {
      final back = tip.startsWith('Reculer');
      final ok = n > 1 && (back ? i > 0 : i < n - 1);
      return IconButton(
        tooltip: tip,
        constraints: const BoxConstraints.tightFor(width: 42, height: 44),
        padding: EdgeInsets.zero,
        iconSize: 28,
        color: spotYellow,
        disabledColor: Colors.white24,
        onPressed: ok ? () => time._go(to()) : null,
        icon: Icon(icon),
      );
    }

    final step = time.steps.elementAtOrNull(i);
    return Row(
      children: [
        if (!time.daily)
          arrow(
            Icons.keyboard_double_arrow_left,
            'Reculer de 12 heures',
            () => time.jump(-12),
          ),
        arrow(Icons.chevron_left, 'Reculer d\'un cran', () => i - 1),
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  time.label,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                if (step != null)
                  Text(
                    switch (step.source) {
                      PrecipSource.radar => 'Radar (mesuré)',
                      PrecipSource.estimate => 'Radar prolongé (estimation)',
                      PrecipSource.forecast => 'Prévision',
                    },
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: switch (step.source) {
                        PrecipSource.radar => radarColor,
                        PrecipSource.estimate => radarEstimateColor,
                        PrecipSource.forecast => Colors.white70,
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),
        arrow(Icons.chevron_right, 'Avancer d\'un cran', () => i + 1),
        if (!time.daily)
          arrow(
            Icons.keyboard_double_arrow_right,
            'Avancer de 12 heures',
            () => time.jump(12),
          ),
      ],
    );
  }
}

/// Barre de défilement du temps.
class TimeSlider extends StatelessWidget {
  const TimeSlider(this.time, {super.key});
  final TimeLine time;

  @override
  Widget build(BuildContext context) {
    final n = time.times.length;
    final radar = time.steps.where((s) => s.radar).length;
    final estimate = time.steps.where((s) => s.estimate).length;
    return SizedBox(
      height: 44,
      child: SliderTheme(
        data: SliderTheme.of(context).copyWith(
          trackHeight: 6,
          activeTrackColor: spotYellow,
          inactiveTrackColor: Colors.white30,
          thumbColor: spotYellow,
          disabledThumbColor: Colors.white38,
          thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 11),
          overlayShape: const RoundSliderOverlayShape(overlayRadius: 22),
        ),
        // Sans « divisions » : les crans du radar et de la prévision n'ont pas
        // la même largeur.
        child: Slider(
          value: n < 2 ? 0 : timePosition(time.index, n, radar, estimate),
          semanticFormatterCallback: (_) => time.label,
          // Écarte le curseur du bord de l'écran, d'où part le geste
          // « retour » d'Android.
          padding: const EdgeInsets.symmetric(horizontal: 18),
          onChanged: n < 2
              ? null
              : (v) => time.onIndex(timeIndexAt(v, n, radar, estimate)),
          onChangeStart: (_) => time.cursor.startScrub(),
          onChangeEnd: (_) => time.cursor.endScrub(),
        ),
      ),
    );
  }
}

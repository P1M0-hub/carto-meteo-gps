import 'package:material_ui/material_ui.dart';

import 'snow_day.dart';
import 'snow_logo.dart';

/// Détail du type de neige : évolution d'aujourd'hui et de demain, avec
/// les heures.
Future<void> showSnowTypeSheet(
  BuildContext context,
  SnowTypeForecast f,
) => showDialog<void>(
  context: context,
  builder: (ctx) {
    final t = Theme.of(ctx).textTheme;
    List<Widget> day(String title, List<SnowSpan> spans) => [
      const SizedBox(height: 16),
      Text(title, style: t.titleSmall?.copyWith(fontWeight: FontWeight.bold)),
      const SizedBox(height: 4),
      if (spans.isNotEmpty) ...[
        SnowLogoRow.day(spans),
        const SizedBox(height: 4),
      ],
      Text(
        spans.isEmpty ? '—' : describeSnowDay(spans, times: true),
        style: t.bodyMedium,
      ),
    ];
    return AlertDialog(
      title: const Text('Type de neige'),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  SnowLogoRow([f.now], size: 36),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text('Maintenant : ${f.now.label.toLowerCase()}'),
                  ),
                ],
              ),
              if (f.today.isNotEmpty)
                ...day('Aujourd\'hui, jusqu\'à $snowDayEnd h', f.today),
              ...day('Demain, de $snowDayStart h à $snowDayEnd h', f.tomorrow),
              const SizedBox(height: 16),
              Text(
                '$snowAspectNote\nEstimation sans rapport avec le danger '
                'd\'avalanche.',
                style: t.bodySmall,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Fermer'),
        ),
      ],
    );
  },
);

import 'package:material_ui/material_ui.dart';

/// Bouton « i » d'un écran : ouvre une fenêtre qui explique le
/// fonctionnement, les sources et les limites, en paragraphes titrés.
class InfoButton extends StatelessWidget {
  const InfoButton({
    super.key,
    required this.title,
    required this.sections,
    this.color = Colors.white70,
  });

  /// Titre de la fenêtre.
  final String title;

  /// (titre, texte) de chaque paragraphe.
  final List<(String, String)> sections;
  final Color color;

  @override
  Widget build(BuildContext context) => IconButton(
    icon: Icon(Icons.info_outline, color: color),
    tooltip: 'Fonctionnement et sources',
    onPressed: () => showInfo(context, title: title, sections: sections),
  );
}

/// Fenêtre d'explication ouverte par [InfoButton].
Future<void> showInfo(
  BuildContext context, {
  required String title,
  required List<(String, String)> sections,
}) => showDialog<void>(
  context: context,
  builder: (ctx) {
    final t = Theme.of(ctx).textTheme;
    return AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (i, (head, body)) in sections.indexed) ...[
                if (i > 0) const SizedBox(height: 14),
                Text(
                  head,
                  style: t.titleSmall?.copyWith(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 3),
                Text(body, style: t.bodyMedium),
              ],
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

import 'package:material_ui/material_ui.dart';

import '../spot_brand.dart';
import 'menu_theme.dart';

/// Panneau unique des choix (modèle, fond, réglages d'une couche, sources),
/// qui monte du bas par-dessus la carte.
Future<T?> showPanel<T>(
  BuildContext context, {
  required String title,
  required List<Widget> Function(BuildContext ctx) children,
}) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: true,
  // La carte reste visible : on y suit l'effet d'un réglage.
  barrierColor: Colors.black12,
  backgroundColor: Colors.black,
  constraints: const BoxConstraints(maxWidth: 460),
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
  ),
  builder: (ctx) => Theme(
    data: menuTheme(),
    child: DefaultTextStyle.merge(
      style: const TextStyle(color: Colors.white),
      child: SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(ctx).height * 0.6,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 6, 6, 0),
                child: Row(
                  children: [
                    Expanded(child: PanelTitle(title)),
                    IconButton(
                      tooltip: 'Fermer',
                      onPressed: () => Navigator.pop(ctx),
                      icon: const Icon(Icons.close, color: Colors.white),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Material(
                    type: MaterialType.transparency,
                    child: Builder(
                      builder: (ctx) => Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: children(ctx),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  ),
);

class PanelTitle extends StatelessWidget {
  const PanelTitle(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
  );
}

/// Un choix parmi plusieurs, dans un panneau.
class PanelChoice extends StatelessWidget {
  const PanelChoice({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    dense: true,
    selected: selected,
    selectedColor: Colors.white,
    leading: Icon(
      selected ? Icons.radio_button_checked : Icons.radio_button_off,
      color: selected ? spotYellow : Colors.white70,
    ),
    title: Text(label, style: const TextStyle(fontSize: 15)),
    onTap: onTap,
  );
}

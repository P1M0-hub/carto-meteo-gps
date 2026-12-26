import 'package:material_ui/material_ui.dart';

import 'modes_scenery.dart';
import 'modes_wordmark.dart';
import 'settings.dart';
import 'spot_brand.dart';

/// Le nom d'un mode avec son décor, comme à la fin du tuto : crête pour
/// « Spot neige », bord de mer pour « Spot vent ». Prend toute la largeur.
class ModeLogo extends StatelessWidget {
  const ModeLogo(this.mode, {super.key, this.slogan = false});
  final SpotMode mode;

  /// Avec le slogan sous le nom.
  final bool slogan;

  @override
  Widget build(BuildContext context) => Semantics(
    label: slogan ? '${mode.title} : ${mode.slogan}' : mode.title,
    child: AspectRatio(
      aspectRatio: 412 / _LogoPainter(mode, slogan).height,
      child: CustomPaint(painter: _LogoPainter(mode, slogan)),
    ),
  );
}

class _LogoPainter extends CustomPainter {
  _LogoPainter(this.mode, this.slogan);
  final SpotMode mode;
  final bool slogan;

  // Unités : 412 dans la largeur.
  static const _name = Size(330, 330 * wordmarkAspect);
  static const _ridgeY = 6.0, _ridgeGap = 60.0, _sea = 0.5;

  double get _top => switch (mode) {
    SpotMode.neige => _ridgeY + (1 - ridgeTop) * _ridgeGap,
    _ => 14,
  };

  double get _textBottom => _top + _name.height + (slogan ? 38 : 0);

  double get height =>
      _textBottom + (mode == SpotMode.vent ? seasideHeight * _sea + 3 : 12);

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..clipRect(Offset.zero & size)
      ..scale(size.width / 412);
    final page = Size(412, height);
    final at = Offset((page.width - _name.width) / 2, _top);
    final middle = _top + _name.height / 2;
    canvas.drawRect(Offset.zero & page, Paint()..color = Colors.black);

    void write(Color ink) {
      paintWordmark(canvas, mode, at, _name.width, ink);
      if (!slogan) return;
      final text = thinText(mode.slogan, 23, ink);
      text.paint(
        canvas,
        Offset((page.width - text.width) / 2, _top + _name.height + 6),
      );
    }

    write(Colors.white);
    final white = Paint()..color = Colors.white;
    switch (mode) {
      case SpotMode.simple:
        for (final sun in wordmarkSuns(mode, at, _name.width)) {
          paintSpotSun(canvas, sun);
        }
      case SpotMode.neige:
        canvas.clipPath(underRidge(page, 1, _ridgeY, _ridgeGap, middle));
        canvas.drawRect(Offset.zero & page, white);
        write(Colors.black);
      case SpotMode.vent:
        final low = Rect.fromLTRB(0, middle, page.width, page.height);
        canvas
          ..clipRect(low)
          ..drawRect(low, white);
        write(Colors.black);
        paintSeaside(canvas, page, _sea, 3);
    }
  }

  @override
  bool shouldRepaint(_LogoPainter old) =>
      old.mode != mode || old.slogan != slogan;
}

/// Panneau des trois modes. Rend celui qui est touché, ou null.
Future<SpotMode?> chooseMode(BuildContext context, SpotMode current) =>
    showModalBottomSheet<SpotMode>(
      context: context,
      backgroundColor: const Color(0xFF141414),
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 480),
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Choisir un mode', style: TextStyle(fontSize: 18)),
              for (final m in modesOrder)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: _ModeCard(
                    mode: m,
                    selected: m == current,
                    onTap: () => Navigator.pop(ctx, m),
                  ),
                ),
            ],
          ),
        ),
      ),
    );

class _ModeCard extends StatelessWidget {
  const _ModeCard({
    required this.mode,
    required this.selected,
    required this.onTap,
  });
  final SpotMode mode;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    child: GestureDetector(
      onTap: onTap,
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(12)),
        foregroundDecoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? spotYellow : Colors.white24,
            width: selected ? 3 : 1,
          ),
        ),
        child: ModeLogo(mode, slogan: true),
      ),
    ),
  );
}

import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'install_env.dart';
import 'modes_intro.dart' show SunDrop;
import 'share_spot.dart';
import 'spot_brand.dart';

/// Proposition d'installer Spot, dans la version web seulement : sur la page
/// d'ouverture et en haut du Menu.
///  - iPhone et iPad : « Installer Spot » explique l'ajout du site à l'écran
///    d'accueil (Apple ne laisse pas un site le faire lui-même) ;
///  - ailleurs : « Installer l'application » mène à l'appli Android.
enum InstallTarget {
  ios('Installer Spot', 'Comme une appli, en plein écran.'),
  android(
    'Installer l\'application',
    'En plus du site : enregistrer et/ou\n'
        'partager ses sorties, communiquer\n'
        'sa position en direct.\n'
        'Enregistrer les cartes sur votre téléphone.',
  ),
  computer(
    'Installer l\'application',
    'Pour les téléphones et tablettes Android.',
  );

  const InstallTarget(this.label, this.detail);
  final String label, detail;
}

/// L'appareil, d'après son navigateur. Un iPad se présente comme un Mac : seul
/// son écran tactile le distingue.
InstallTarget installTargetFor(String userAgent, int touchPoints) {
  if (RegExp('iPhone|iPad|iPod').hasMatch(userAgent) ||
      (userAgent.contains('Macintosh') && touchPoints > 1)) {
    return InstallTarget.ios;
  }
  return userAgent.contains('Android')
      ? InstallTarget.android
      : InstallTarget.computer;
}

/// Ce qu'on propose ici. Null : appli Android, ou Spot déjà sur l'écran
/// d'accueil d'un iPhone. [installed] : ouvert depuis l'écran d'accueil ; sur
/// Android, l'appli reste alors proposée, dans le Menu seulement.
({InstallTarget target, bool installed})? installOffer = _readOffer();

({InstallTarget target, bool installed})? _readOffer() {
  final b = browserInfo();
  if (b == null) return null;
  final target = installTargetFor(b.userAgent, b.touchPoints);
  if (target == InstallTarget.ios && b.installed) return null;
  return (target: target, installed: b.installed);
}

/// À montrer sur la page d'ouverture. Null : rien.
InstallTarget? get openingInstallTarget => switch (installOffer) {
  (:final target, installed: false) => target,
  _ => null,
};

/// « Passer » pendant le tuto d'ouverture : version web pour l'instant.
bool openingSkipButton = kIsWeb;

const _kSeen = 'installInviteSeen';

/// À la première visite, la page d'ouverture attend une réponse.
Future<bool> installInviteDue() async {
  if (openingInstallTarget == null) return false;
  final p = await SharedPreferences.getInstance();
  return !(p.getBool(_kSeen) ?? false);
}

Future<void> markInstallInviteSeen() async {
  final p = await SharedPreferences.getInstance();
  await p.setBool(_kSeen, true);
}

/// La typo fine des tutos.
const _fine = TextStyle(
  fontFamily: 'SpotFin',
  fontWeight: FontWeight.w200,
  color: Colors.white,
);

final _yellowButton = FilledButton.styleFrom(
  backgroundColor: spotYellow,
  foregroundColor: Colors.black,
);

/// Première visite : la proposition en grand, au-dessus du logo, écrite par le
/// soleil. Il entre par la gauche et roule vers la droite ; chaque passage
/// laisse apparaître une ligne. Après la dernière, il tombe à sa place au bout
/// de « Spot » et [onLanded] est appelé. Toucher l'écran saute l'animation.
class InstallInvite extends StatefulWidget {
  const InstallInvite({
    super.key,
    required this.target,
    required this.layout,
    required this.onLanded,
    required this.onContinue,
  });
  final InstallTarget target;
  final SpotLayout layout;
  final VoidCallback onLanded, onContinue;

  @override
  State<InstallInvite> createState() => _InstallInviteState();
}

class _InstallInviteState extends State<InstallInvite>
    with SingleTickerProviderStateMixin {
  static const _wait = 500.0, _fall = 1000.0;

  late final _details = widget.target.detail.split('\n');

  /// Une clé par ligne : textes, bouton, « Continuer ».
  late final _rows = [
    for (var i = 0; i < _details.length + 2; i++) GlobalKey(),
  ];
  late final _c = AnimationController(
    vsync: this,
    animationBehavior: AnimationBehavior.preserve,
  );

  /// Durée d'un passage, en ms : plus longue sur un écran large.
  double _pass = 1000;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_c.isAnimating || _c.isCompleted) return;
    // Plus il y a de lignes, plus il va vite : personne ne doit attendre.
    _pass =
        (MediaQuery.sizeOf(context).width * 2.4).clamp(1000, 1800) *
        math.min(1, 4.5 / _rows.length);
    _c
      ..duration = Duration(
        milliseconds: (_wait + _rows.length * _pass + _fall).round(),
      )
      ..addStatusListener((s) {
        if (s != AnimationStatus.completed || !mounted) return;
        setState(() {});
        widget.onLanded();
      });
    if (MediaQuery.disableAnimationsOf(context)) {
      // Animations réduites sur le téléphone : tout est déjà en place.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _c.value = 1;
      });
    } else {
      _c.forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  double get _ms => _c.value * _c.duration!.inMilliseconds;

  /// Place de la ligne [i] sur l'écran.
  Rect? _rect(int i) {
    final box = _rows[i].currentContext?.findRenderObject() as RenderBox?;
    final page = context.findRenderObject() as RenderBox?;
    if (box == null || page == null || !box.hasSize) return null;
    return MatrixUtils.transformRect(
      box.getTransformTo(page),
      Offset.zero & box.size,
    );
  }

  /// Centre du soleil pendant son passage sur la ligne [i], de gauche (0) à
  /// droite (1). Au dernier, il s'arrête au-dessus de sa place.
  double _sunX(int i, double t, double width) {
    final r = widget.layout.dot.width;
    final last = i == _rows.length - 1;
    final end = last ? widget.layout.dot.center.dx : width + r;
    return -r + (end + r) * (last ? Curves.easeOutSine.transform(t) : t);
  }

  /// Part visible de la ligne [i], depuis la gauche.
  double _shown(int i) {
    final t = (_ms - _wait - i * _pass) / _pass;
    if (t <= 0) return 0;
    if (t >= 1) return 1;
    final rect = _rect(i);
    if (rect == null || rect.width == 0) return 0;
    final x = _sunX(i, t, MediaQuery.sizeOf(context).width);
    return ((x - rect.left) / rect.width).clamp(0, 1);
  }

  /// Le soleil à cet instant : sa place et son angle.
  (Rect, double)? _sun(double width) {
    final dot = widget.layout.dot;
    final t = (_ms - _wait) / _pass;
    if (t < 0) return null;
    final n = _rows.length;
    final i = t.floor().clamp(0, n - 1);
    final y = _rect(i)?.center.dy;
    if (y == null) return null;
    if (t < n) {
      final x = _sunX(i, t - i, width);
      return (
        Rect.fromCircle(center: Offset(x, y), radius: dot.width / 2),
        // Il roule, et finit droit au-dessus de sa place.
        (x - dot.center.dx) / (dot.width / 2),
      );
    }
    final fall = const SunDrop().transform(
      ((_ms - _wait - n * _pass) / _fall).clamp(0, 1),
    );
    return (dot.translate(0, (y - dot.center.dy) * (1 - fall)), 0);
  }

  Widget _row(int i, Widget child) => ClipRect(
    key: _rows[i],
    clipper: _RowClipper(_c, () => _shown(i)),
    child: child,
  );

  @override
  Widget build(BuildContext context) {
    final n = _details.length;
    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          height: widget.layout.wordTop,
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.all(12),
              // Téléphone couché : la proposition rétrécit.
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: SizedBox(
                  width: 330,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final (i, line) in _details.indexed)
                        _row(
                          i,
                          Text(
                            line,
                            softWrap: false,
                            textAlign: TextAlign.center,
                            style: _fine.copyWith(fontSize: 16, height: 1.55),
                          ),
                        ),
                      const SizedBox(height: 18),
                      _row(
                        n,
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton(
                            style: _yellowButton.copyWith(
                              padding: const WidgetStatePropertyAll(
                                EdgeInsets.symmetric(vertical: 16),
                              ),
                            ),
                            onPressed: () =>
                                showInstallHelp(context, widget.target),
                            child: Text(
                              widget.target.label,
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      _row(
                        n + 1,
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.white,
                              side: const BorderSide(color: Colors.white),
                              padding: const EdgeInsets.symmetric(vertical: 16),
                            ),
                            onPressed: widget.onContinue,
                            child: Text(
                              'Continuer sur le site',
                              style: _fine.copyWith(fontSize: 17),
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
        ),
        if (!_c.isCompleted)
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _c.value = 1,
            child: CustomPaint(
              size: Size.infinite,
              painter: _SunPainter(_c, _sun),
            ),
          ),
      ],
    );
  }
}

/// Ne montre d'une ligne que ce que le soleil a déjà passé.
class _RowClipper extends CustomClipper<Rect> {
  _RowClipper(Listenable clock, this.shown) : super(reclip: clock);
  final double Function() shown;

  @override
  Rect getClip(Size size) =>
      Rect.fromLTWH(0, 0, size.width * shown(), size.height);

  @override
  bool shouldReclip(_RowClipper old) => true;
}

class _SunPainter extends CustomPainter {
  _SunPainter(Listenable clock, this.sun) : super(repaint: clock);
  final (Rect, double)? Function(double width) sun;

  @override
  void paint(Canvas canvas, Size size) {
    final s = sun(size.width);
    if (s == null) return;
    final (rect, angle) = s;
    canvas
      // La même lueur qu'une fois posé.
      ..drawCircle(
        rect.center,
        rect.width / 2,
        Paint()
          ..color = spotYellow.withValues(alpha: 0.4)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, rect.width * 0.1),
      )
      ..save()
      ..translate(rect.center.dx, rect.center.dy)
      ..rotate(angle)
      ..translate(-rect.center.dx, -rect.center.dy);
    paintSpotSun(canvas, rect);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SunPainter old) => true;
}

/// Haut de la page d'ouverture : « Installer Spot » à gauche aux visites
/// suivantes, « Passer » à droite pendant le tuto.
class OpeningBar extends StatelessWidget {
  const OpeningBar({super.key, this.target, this.onSkip});
  final InstallTarget? target;
  final VoidCallback? onSkip;

  @override
  Widget build(BuildContext context) => SafeArea(
    bottom: false,
    child: Padding(
      padding: const EdgeInsets.all(8),
      child: Row(
        children: [
          if (target case final t?)
            _button(
              t.label,
              spotYellow,
              () => showInstallHelp(context, t),
              icon: const Icon(Icons.install_mobile, size: 20),
            ),
          const Spacer(),
          if (onSkip case final skip?) _button('Passer', Colors.white, skip),
        ],
      ),
    ),
  );

  Widget _button(
    String label,
    Color color,
    VoidCallback onPressed, {
    Widget? icon,
  }) => OutlinedButton.icon(
    style: OutlinedButton.styleFrom(
      backgroundColor: Colors.black,
      foregroundColor: color,
      side: BorderSide(color: color),
      padding: const EdgeInsets.symmetric(horizontal: 14),
    ),
    onPressed: onPressed,
    icon: icon,
    label: Text(label),
  );
}

/// Explique l'installation, étape par étape.
Future<void> showInstallHelp(
  BuildContext context,
  InstallTarget target,
) => showDialog<void>(
  context: context,
  builder: (ctx) => Theme(
    data: ThemeData.dark(),
    child: AlertDialog(
      backgroundColor: const Color(0xFF141414),
      title: Text(target.label),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: switch (target) {
            InstallTarget.ios => const [
              _Step(
                1,
                'Toucher Partager dans le navigateur. S\'il n\'est pas '
                'visible, toucher d\'abord les trois points « ··· ».',
                icon: Icons.ios_share,
              ),
              _Step(
                2,
                'Choisir « Sur l\'écran d\'accueil », en faisant défiler '
                'la liste si besoin.',
                icon: Icons.add_box_outlined,
              ),
              _Step(3, 'Toucher « Ajouter ».'),
              _Note(
                'Choix absent ? Ouvrir spot.maxofficine.fr dans Safari et '
                'recommencer.',
              ),
            ],
            InstallTarget.android => const [
              _Step(1, 'Toucher « Télécharger », puis ouvrir le fichier.'),
              _Step(
                2,
                'Si Android le demande, autoriser l\'installation depuis '
                'ce navigateur.',
              ),
              _Step(3, 'Toucher « Installer ».'),
              _Note(
                'Spot n\'est pas sur le Play Store : si Play Protect prévient '
                'que l\'appli est inconnue, toucher « Plus de détails », puis '
                '« Installer quand même ».',
              ),
            ],
            InstallTarget.computer => const [
              _Step(1, 'Ouvrir spot.maxofficine.fr sur le téléphone.'),
              _Step(
                2,
                'Android : toucher « Installer l\'application ».\n'
                'iPhone : toucher « Installer Spot ».',
              ),
              _Note('Sur ordinateur, Spot s\'utilise ici, sur le site.'),
            ],
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Fermer', style: TextStyle(color: Colors.white70)),
        ),
        if (target == InstallTarget.android)
          FilledButton(
            style: _yellowButton,
            onPressed: () => launchUrl(
              Uri.parse(spotDownloadUrl),
              mode: LaunchMode.externalApplication,
            ),
            child: const Text('Télécharger'),
          ),
      ],
    ),
  ),
);

class _Step extends StatelessWidget {
  const _Step(this.n, this.text, {this.icon});
  final int n;
  final String text;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 24,
          child: Text(
            '$n',
            style: const TextStyle(
              color: spotYellow,
              fontSize: 17,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        Expanded(child: Text(text, style: const TextStyle(height: 1.35))),
        if (icon case final i?)
          Padding(
            padding: const EdgeInsets.only(left: 10),
            child: Icon(i, color: spotYellow),
          ),
      ],
    ),
  );
}

class _Note extends StatelessWidget {
  const _Note(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: const TextStyle(color: Colors.white60, fontSize: 13, height: 1.35),
  );
}

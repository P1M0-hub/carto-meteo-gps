import 'package:material_ui/material_ui.dart';

/// Écran d'accueil : fond noir, photo au centre (environ 30 % de l'écran)
/// et le slogan. Un clic ou quelques secondes d'attente ouvrent la carte.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key, required this.next});
  final WidgetBuilder next;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  bool _left = false;

  @override
  void initState() {
    super.initState();
    Future.delayed(const Duration(seconds: 4), _enter);
  }

  void _enter() {
    if (_left || !mounted) return;
    _left = true;
    Navigator.of(context).pushReplacement(
      PageRouteBuilder<void>(
        pageBuilder: (ctx, _, _) => widget.next(ctx),
        transitionDuration: const Duration(milliseconds: 600),
        transitionsBuilder: (_, anim, _, child) =>
            FadeTransition(opacity: anim, child: child),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    // Photo carrée d'environ 30 % de la hauteur de l'écran.
    final side = (size.height * 0.30).clamp(120.0, size.width * 0.8);
    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _enter,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Image.asset(
                'assets/accueil.jpg',
                width: side,
                height: side,
                fit: BoxFit.cover,
              ),
              const SizedBox(height: 28),
              const Text(
                'Utilisons les données libres',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  letterSpacing: 1.2,
                  fontWeight: FontWeight.w300,
                ),
              ),
              const SizedBox(height: 40),
              const Text(
                'Cliquer pour entrer',
                style: TextStyle(color: Colors.white38, fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import 'annonces.dart';
import 'contact.dart';
import 'home_animations.dart';
import 'install_spot.dart';
import 'map_screen.dart';
import 'modes_intro.dart';
import 'settings.dart';
import 'spot_brand.dart';
import 'tutorial.dart';
import 'updates.dart';

/// Écran d'accueil de Spot : fond noir et logo seul, 2 secondes, puis la
/// carte s'ouvre seule. Si une animation est déjà sur le téléphone, elle se
/// joue après le logo, une fois par lancement, et la carte s'ouvre à sa fin
/// ou au premier toucher. En mode tuto (tant que le tuto se lance seul),
/// l'accueil reste : toucher l'écran ouvre la carte, et après 4 secondes le
/// tuto démarre (une fois par lancement de l'app).
///
/// La toute première fois, le tuto des trois modes passe avant tout le reste.
///
/// Une ouverture programmée sur le site (image ou animation, entre deux
/// dates) passe à la place de l'animation tuto. Les messages du site
/// s'affichent après la vérification des mises à jour.
///
/// Version web : la page propose d'installer Spot. À la première visite elle
/// attend une réponse ; ensuite un bouton reste en haut pendant le tuto, à côté
/// de « Passer ».
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static bool _tutorialDone = false;

  /// Passage automatique à la carte : une seule fois par lancement (au
  /// retour depuis la carte, l'accueil reste affiché).
  static bool _autoOpened = false;

  /// Animation en cours, posée sur l'accueil.
  VideoPlayerController? _video;

  /// Tuto des trois modes en cours, posé sur l'accueil.
  bool _modes = false;

  /// Image d'ouverture programmée, posée sur l'accueil.
  File? _image;

  /// Première visite du site : proposition d'installer, tant qu'elle attend
  /// une réponse.
  Completer<void>? _invite;

  /// Le soleil n'est pas encore au bout de « Spot » : il écrit la proposition.
  /// Absent dès la première image du site, le temps de savoir si elle est due.
  bool _sunAway = openingInstallTarget != null;

  @override
  void initState() {
    super.initState();
    // Nouvelle version publiée ? On le propose une fois par lancement.
    // Puis les messages du site : on attend la liste quelques secondes, sinon
    // on montre ceux gardés du dernier lancement.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      unawaited(syncAnnonces());
      unawaited(flushPendingContacts());
      await checkForUpdateOnLaunch(context);
      await annoncesListed();
      if (mounted) await showAnnonceMessages(context);
    });
    if (!_tutorialDone && tutorialAutoEnabled) {
      Future<void>.delayed(const Duration(seconds: 4), _autoTutorial);
    } else if (!_autoOpened) {
      _playOrOpen();
    }
  }

  @override
  void dispose() {
    if (_video != null) keepScreenOn(false);
    _video?.dispose();
    super.dispose();
  }

  Future<void> _playOrOpen() async {
    if (await installInviteDue()) {
      if (!mounted || _autoOpened) return;
      final invite = Completer<void>();
      setState(() => _invite = invite);
      await invite.future;
      if (!mounted || _autoOpened) return;
    } else if (_sunAway && mounted) {
      setState(() => _sunAway = false);
    }
    final logo = Future<void>.delayed(const Duration(seconds: 2));
    if (await modesIntroDue()) {
      // Les vidéos du site se téléchargent pendant ce temps.
      unawaited(syncHomeAnimations());
      await logo;
      if (!mounted ||
          _autoOpened ||
          ModalRoute.of(context)?.isCurrent != true) {
        _autoOpen();
        return;
      }
      setState(() => _modes = true);
      unawaited(markModesIntroSeen());
      return;
    }
    final special = await pickOuverture();
    final url = kIsWeb ? await pickWebAnimation() : null;
    final file = special != null
        ? (special.video ? special.file : null)
        : await pickHomeAnimation();
    // Après le choix, pour ne pas effacer le fichier qu'on va ouvrir.
    unawaited(syncHomeAnimations());
    if (special != null && !special.video) {
      await logo;
      if (!mounted ||
          _autoOpened ||
          ModalRoute.of(context)?.isCurrent != true) {
        _autoOpen();
        return;
      }
      setState(() => _image = special.file);
      await Future<void>.delayed(special.duration);
      _autoOpen();
      return;
    }
    VideoPlayerController? video;
    if (file != null || url != null) {
      // Muette, sans couper la musique du téléphone.
      final options = VideoPlayerOptions(mixWithOthers: true);
      video = file != null
          ? VideoPlayerController.file(file, videoPlayerOptions: options)
          : VideoPlayerController.networkUrl(url!, videoPlayerOptions: options);
      try {
        await video.initialize().timeout(Duration(seconds: kIsWeb ? 6 : 3));
        await video.setVolume(0);
      } catch (_) {
        video.dispose();
        video = null;
      }
    }
    await logo;
    // Carte déjà ouverte, ou fenêtre de mise à jour affichée : pas d'animation.
    if (video == null ||
        !mounted ||
        _autoOpened ||
        ModalRoute.of(context)?.isCurrent != true) {
      video?.dispose();
      _autoOpen();
      return;
    }
    video.addListener(_onVideo);
    setState(() => _video = video);
    keepScreenOn(true);
    await video.play();
  }

  void _onVideo() {
    final v = _video?.value;
    if (v == null || !(v.isCompleted || v.hasError)) return;
    _video?.removeListener(_onVideo);
    _autoOpen();
  }

  /// Rend l'accueil au logo : l'animation ne tourne pas sous la carte.
  void _stopVideo() {
    if (_modes) {
      Future<void>.delayed(const Duration(milliseconds: 600), () {
        if (mounted) setState(() => _modes = false);
      });
    }
    if (_image != null) {
      Future<void>.delayed(const Duration(milliseconds: 600), () {
        if (mounted) setState(() => _image = null);
      });
    }
    final v = _video;
    if (v == null) return;
    v.removeListener(_onVideo);
    v.pause();
    keepScreenOn(false);
    // Laisse la dernière image pendant le fondu vers la carte.
    Future<void>.delayed(const Duration(milliseconds: 600), () {
      if (mounted) setState(() => _video = null);
      v.dispose();
    });
  }

  void _answerInvite() {
    final invite = _invite;
    if (invite == null) return;
    unawaited(markInstallInviteSeen());
    setState(() {
      _invite = null;
      _sunAway = false;
    });
    invite.complete();
  }

  void _autoOpen() {
    if (!mounted || _autoOpened) return;
    // Fenêtre de mise à jour ouverte : on attend sa fermeture.
    if (ModalRoute.of(context)?.isCurrent != true) {
      Future<void>.delayed(const Duration(milliseconds: 500), _autoOpen);
      return;
    }
    _open(context);
  }

  Future<void> _autoTutorial() async {
    if (!mounted || _tutorialDone || !tutorialAutoEnabled) return;
    if (ModalRoute.of(context)?.isCurrent != true) return;
    _tutorialDone = true;
    await countTutorialAutoPlay();
    if (mounted) await showTutorial(context);
  }

  void _open(BuildContext context) {
    _tutorialDone = true;
    _autoOpened = true;
    _answerInvite();
    _stopVideo();
    Navigator.of(context).push(
      PageRouteBuilder<void>(
        pageBuilder: (_, _, _) => const MapScreen(),
        transitionDuration: const Duration(milliseconds: 500),
        transitionsBuilder: (_, anim, _, child) =>
            FadeTransition(opacity: anim, child: child),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final layout = spotLayout(MediaQuery.sizeOf(context));
    final install = openingInstallTarget;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _open(context),
          child: Stack(
            fit: StackFit.expand,
            children: [
              SpotWord(layout: layout),
              if (!_sunAway)
                SpotDot(
                  layout: layout,
                  halo: true,
                  pulses: null,
                  onTap: () => _open(context),
                ),
              if (install != null && _invite != null)
                InstallInvite(
                  target: install,
                  layout: layout,
                  onLanded: () => setState(() => _sunAway = false),
                  onContinue: _answerInvite,
                ),
              if (_modes) ModesIntro(from: layout, onDone: _autoOpen),
              if (_modes && openingSkipButton)
                Align(
                  alignment: Alignment.topCenter,
                  child: OpeningBar(onSkip: _autoOpen),
                )
              else if (_invite == null &&
                  (install != null || openingSkipButton))
                // Les boutons au-dessus de la vidéo, sans la cacher.
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    OpeningBar(
                      target: install,
                      onSkip: _video != null && openingSkipButton
                          ? _autoOpen
                          : null,
                    ),
                    if (_video case final v?)
                      Expanded(child: _AnimationView(v)),
                  ],
                )
              else if (_video case final v?)
                _AnimationView(v),
              if (_image case final f?) _ImageView(f),
            ],
          ),
        ),
      ),
    );
  }
}

/// L'animation, en entier sur fond noir, qui apparaît en fondu sur le logo.
class _AnimationView extends StatelessWidget {
  const _AnimationView(this.video);
  final VideoPlayerController video;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: const Duration(milliseconds: 400),
    builder: (_, o, child) => Opacity(opacity: o, child: child),
    child: IgnorePointer(
      child: Semantics(
        label: 'Animation de Spot. Touchez l\'écran pour ouvrir la carte.',
        child: ColoredBox(
          color: Colors.black,
          // Calée en bas, comme le logo : il ne bouge pas quand elle démarre.
          child: Align(
            alignment: Alignment.bottomCenter,
            child: AspectRatio(
              aspectRatio: video.value.aspectRatio,
              child: VideoPlayer(video),
            ),
          ),
        ),
      ),
    ),
  );
}

/// L'image d'ouverture programmée, en entier sur fond noir, en fondu.
class _ImageView extends StatelessWidget {
  const _ImageView(this.file);
  final File file;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: const Duration(milliseconds: 400),
    builder: (_, o, child) => Opacity(opacity: o, child: child),
    child: IgnorePointer(
      child: Semantics(
        label: 'Image de Spot. Touchez l\'écran pour ouvrir la carte.',
        child: ColoredBox(
          color: Colors.black,
          child: Image.file(
            file,
            fit: BoxFit.contain,
            alignment: Alignment.bottomCenter,
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          ),
        ),
      ),
    ),
  );
}

/// Saisie de la clé gratuite Windy Webcams.
Future<void> showWindyKeyDialog(BuildContext context) async {
  final ctrl = TextEditingController(text: windyKey.value);
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Clé webcams Windy'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Les positions et images des webcams viennent de Windy. '
            'La clé est gratuite : créez un compte sur api.windy.com, '
            'menu « API keys », produit « Webcams API », puis collez la '
            'clé ici.',
          ),
          const SizedBox(height: 12),
          TextField(
            controller: ctrl,
            decoration: const InputDecoration(
              labelText: 'Clé',
              border: OutlineInputBorder(),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Annuler'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Enregistrer'),
        ),
      ],
    ),
  );
  if (ok == true) await setWindyKey(ctrl.text);
}

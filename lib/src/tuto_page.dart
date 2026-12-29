import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import 'home_animations.dart';
import 'modes_intro.dart';
import 'spot_brand.dart';

/// Menu > Tuto > Voir le tuto : le tuto des trois modes, dessiné par l'appli,
/// puis les vidéos. Leur ordre et leurs titres viennent de la liste du site.
class TutoPage extends StatefulWidget {
  const TutoPage({super.key});

  @override
  State<TutoPage> createState() => _TutoPageState();
}

class _TutoPageState extends State<TutoPage> {
  late Future<List<HomeAnimation>> _videos = _load();

  Future<List<HomeAnimation>> _load() {
    // Celles qui manquent se téléchargent en attendant, pour la montagne.
    unawaited(syncHomeAnimations(force: true));
    return loadTutoVideos();
  }

  void _play(List<HomeAnimation> videos) => Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => TutoPlayer(videos: videos)));

  Future<bool> _playModes() async =>
      await Navigator.of(
        context,
      ).push(MaterialPageRoute<bool>(builder: (_) => const ModesIntroPage())) ??
      false;

  Future<void> _playAll(List<HomeAnimation> videos) async {
    // Retour pendant le premier tuto : on s'arrête là.
    if (await _playModes() && mounted) _play(videos);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      backgroundColor: Colors.black,
      title: const Row(
        children: [
          SpotLogo(size: 26, mono: true),
          SizedBox(width: 10),
          Text('Tuto'),
        ],
      ),
    ),
    body: FutureBuilder<List<HomeAnimation>>(
      future: _videos,
      builder: (context, snap) {
        final l = snap.data;
        if (l == null) return const Center(child: CircularProgressIndicator());
        return ListView(
          padding: const EdgeInsets.only(bottom: 32),
          children: [
            if (l.isNotEmpty) ...[
              ListTile(
                leading: const Icon(
                  Icons.playlist_play,
                  color: spotYellow,
                  size: 34,
                ),
                title: const Text('Tout voir à la suite'),
                subtitle: Text('${l.length + 1} tutos, dans cet ordre'),
                onTap: () => _playAll(l),
              ),
              const Divider(color: Colors.white12, height: 1, indent: 16),
            ],
            _entry(1, modesIntroTitle, _playModes),
            for (final (i, a) in l.indexed)
              _entry(
                i + 2,
                a.title,
                () => _play([a]),
                appOnly: kIsWeb && isAppOnlyTuto(a),
              ),
            if (l.isEmpty) _empty(),
          ],
        );
      },
    ),
  );

  Widget _entry(
    int n,
    String title,
    VoidCallback onTap, {
    bool appOnly = false,
  }) => ListTile(
    leading: SizedBox(
      width: 34,
      child: Text(
        '$n',
        textAlign: TextAlign.center,
        style: const TextStyle(color: spotYellow, fontSize: 17),
      ),
    ),
    title: Text(title),
    subtitle: appOnly ? const Text('Dans l\'appli Android seulement') : null,
    trailing: const Icon(Icons.play_arrow, color: Colors.white54),
    onTap: onTap,
  );

  Widget _empty() => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            kIsWeb
                ? 'Les vidéos ne se chargent pas. Vérifier le réseau.'
                : 'Les vidéos ne sont pas encore sur ce téléphone. '
                      'Il faut du réseau la première fois.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: () => setState(() => _videos = _load()),
            child: const Text('Réessayer'),
          ),
        ],
      ),
    ),
  );
}

/// Lecture en plein écran, l'une après l'autre. Toucher l'écran met en pause
/// et montre les commandes ; la page se ferme après la dernière vidéo.
class TutoPlayer extends StatefulWidget {
  const TutoPlayer({super.key, required this.videos});
  final List<HomeAnimation> videos;

  @override
  State<TutoPlayer> createState() => _TutoPlayerState();
}

class _TutoPlayerState extends State<TutoPlayer> {
  int _index = 0;
  VideoPlayerController? _video;
  bool _paused = false;
  bool _failed = false;

  /// Change à chaque vidéo demandée : une ouverture lente et dépassée est
  /// abandonnée.
  int _request = 0;

  @override
  void initState() {
    super.initState();
    keepScreenOn(true);
    _open(0);
  }

  @override
  void dispose() {
    _request++;
    keepScreenOn(false);
    _video?.removeListener(_onVideo);
    _video?.dispose();
    super.dispose();
  }

  Future<void> _open(int i) async {
    final request = ++_request;
    final old = _video;
    old?.removeListener(_onVideo);
    setState(() {
      _index = i;
      _video = null;
      _paused = false;
      _failed = false;
    });
    unawaited(old?.dispose());
    final at = await locateTutoVideo(widget.videos[i]);
    if (request != _request) return;
    // Muette, sans couper la musique du téléphone.
    final options = VideoPlayerOptions(mixWithOthers: true);
    final file = at.file;
    final video = file != null
        ? VideoPlayerController.file(file, videoPlayerOptions: options)
        : VideoPlayerController.networkUrl(at.url, videoPlayerOptions: options);
    try {
      await video.initialize().timeout(const Duration(seconds: 20));
      await video.setVolume(0);
    } catch (_) {
      unawaited(video.dispose());
      if (request == _request) setState(() => _failed = true);
      return;
    }
    if (request != _request) {
      unawaited(video.dispose());
      return;
    }
    video.addListener(_onVideo);
    setState(() => _video = video);
    if (!_paused) await video.play();
  }

  void _onVideo() {
    final v = _video?.value;
    if (v == null) return;
    if (v.hasError) {
      _video?.removeListener(_onVideo);
      setState(() => _failed = true);
    } else if (v.isCompleted) {
      _video?.removeListener(_onVideo);
      _next();
    }
  }

  void _next() {
    if (_index + 1 < widget.videos.length) {
      _open(_index + 1);
    } else {
      Navigator.of(context).pop();
    }
  }

  void _togglePause() {
    if (_failed) return;
    setState(() => _paused = !_paused);
    _paused ? _video?.pause() : _video?.play();
  }

  @override
  Widget build(BuildContext context) {
    final video = _video;
    final many = widget.videos.length > 1;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          fit: StackFit.expand,
          children: [
            Semantics(
              button: true,
              label: _paused ? 'Reprendre la vidéo' : 'Mettre en pause',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _togglePause,
                child: _failed
                    ? const Center(
                        child: Padding(
                          padding: EdgeInsets.all(24),
                          child: Text(
                            kIsWeb
                                ? 'La vidéo ne se charge pas. Vérifier le '
                                      'réseau.'
                                : 'Vidéo indisponible : il faut du réseau '
                                      'tant qu\'elle n\'est pas sur le '
                                      'téléphone.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.white),
                          ),
                        ),
                      )
                    : video == null
                    ? const Center(child: CircularProgressIndicator())
                    // Calée en bas, comme à l'accueil.
                    : Align(
                        alignment: Alignment.bottomCenter,
                        child: AspectRatio(
                          aspectRatio: video.value.aspectRatio,
                          child: VideoPlayer(video),
                        ),
                      ),
              ),
            ),
            if (_paused || _failed) _controls(many),
          ],
        ),
      ),
    );
  }

  Widget _controls(bool many) => Align(
    alignment: Alignment.topCenter,
    child: ColoredBox(
      color: Colors.black87,
      child: SafeArea(
        bottom: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                IconButton(
                  tooltip: 'Fermer le tuto',
                  color: Colors.white,
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.of(context).pop(),
                ),
                Expanded(
                  child: Text(
                    [
                      if (many) '${_index + 1}/${widget.videos.length}',
                      widget.videos[_index].title,
                    ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 16),
                  ),
                ),
              ],
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (many)
                  IconButton(
                    tooltip: 'Vidéo précédente',
                    color: Colors.white,
                    iconSize: 36,
                    icon: const Icon(Icons.skip_previous),
                    onPressed: _index == 0 ? null : () => _open(_index - 1),
                  ),
                IconButton(
                  tooltip: _failed ? 'Réessayer' : 'Reprendre',
                  color: spotYellow,
                  iconSize: 48,
                  icon: Icon(_failed ? Icons.refresh : Icons.play_arrow),
                  onPressed: _failed ? () => _open(_index) : _togglePause,
                ),
                if (many)
                  IconButton(
                    tooltip: 'Vidéo suivante',
                    color: Colors.white,
                    iconSize: 36,
                    icon: const Icon(Icons.skip_next),
                    onPressed: _index + 1 < widget.videos.length
                        ? () => _open(_index + 1)
                        : null,
                  ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

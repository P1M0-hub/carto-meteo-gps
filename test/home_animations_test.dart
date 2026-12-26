import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:carto_meteo_gps/src/home_animations.dart';
import 'package:carto_meteo_gps/src/home_screen.dart';
import 'package:carto_meteo_gps/src/map_screen.dart';
import 'package:carto_meteo_gps/src/spot_brand.dart';
import 'package:carto_meteo_gps/src/tuto_page.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

/// Lecteur vidéo simulé : une vidéo de 5 secondes, terminée à la demande.
class _FakePlayer extends VideoPlayerPlatform {
  final events = StreamController<VideoEvent>.broadcast();
  final calls = <String>[];

  @override
  Future<void> init() async {}
  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async {
    calls.add('create ${options.dataSource.uri}');
    return 1;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) {
    scheduleMicrotask(
      () => events.add(
        VideoEvent(
          eventType: VideoEventType.initialized,
          duration: const Duration(seconds: 5),
          size: const Size(720, 1560),
        ),
      ),
    );
    return events.stream;
  }

  @override
  Future<void> play(int playerId) async => calls.add('play');
  @override
  Future<void> pause(int playerId) async => calls.add('pause');
  @override
  Future<void> dispose(int playerId) async => calls.add('dispose');
  @override
  Future<void> setVolume(int playerId, double v) async => calls.add('vol $v');
  @override
  Future<void> setLooping(int playerId, bool looping) async {}
  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}
  @override
  Future<void> setMixWithOthers(bool mix) async => calls.add('mix $mix');
  @override
  Future<void> seekTo(int playerId, Duration position) async {}
  @override
  Future<Duration> getPosition(int playerId) async => Duration.zero;
  @override
  Widget buildViewWithOptions(VideoViewOptions options) => const SizedBox();
}

String _list(Map<String, int> files) => jsonEncode({
  'animations': [
    for (final e in files.entries) {'fichier': e.key, 'octets': e.value},
  ],
});

void main() {
  late Directory dir;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    homeAnimationsEnabled.value = true;
    dir = await Directory.systemTemp.createTemp('anim');
  });
  tearDown(() => dir.delete(recursive: true));

  List<String> names() =>
      [for (final f in dir.listSync()) f.uri.pathSegments.last]
        ..remove('liste.json')
        ..sort();

  test('liste : noms douteux et vidéos trop lourdes ignorés', () {
    final l = parseHomeAnimations(
      _list({
        'partager-1.mp4': 10,
        '../x.mp4': 10,
        'x.apk': 10,
        'lourde-1.mp4': maxAnimationBytes + 1,
      }),
    );
    expect([for (final a in l) a.file], ['partager-1.mp4']);
    // Réponse du site quand la liste n'existe pas.
    expect(() => parseHomeAnimations('{"ok":true}'), throwsFormatException);
  });

  test('téléchargement, retrait, coupure et panne', () async {
    var list = _list({'a-1.mp4': 3, 'b-1.mp4': 3});
    var down = false;
    final asked = <String>[];
    final client = MockClient((r) async {
      final name = r.url.pathSegments.last;
      asked.add(name);
      if (down) return http.Response('', 503);
      if (name == 'liste.json') return http.Response(list, 200);
      // b arrive coupée la première fois.
      final cut =
          name == 'b-1.mp4' && asked.where((n) => n == name).length == 1;
      return http.Response.bytes(cut ? [1, 2] : [1, 2, 3], 200);
    });
    await syncHomeAnimations(dir: dir, client: client);
    expect(names(), ['a-1.mp4']);
    await syncHomeAnimations(dir: dir, client: client);
    expect(names(), ['a-1.mp4', 'b-1.mp4']);
    expect(asked.where((n) => n == 'a-1.mp4'), hasLength(1));
    down = true;
    await syncHomeAnimations(dir: dir, client: client);
    expect(names(), ['a-1.mp4', 'b-1.mp4']);
    down = false;
    list = '{"ok":true}'; // pas une liste : rien n'est effacé
    await syncHomeAnimations(dir: dir, client: client);
    expect(names(), ['a-1.mp4', 'b-1.mp4']);
    list = _list({'b-1.mp4': 3});
    await syncHomeAnimations(dir: dir, client: client);
    expect(names(), ['b-1.mp4']);
  });

  test('menu Tuto : titres et ordre du site, même sans réseau', () async {
    final body = jsonEncode({
      'animations': [
        {'fichier': 'z-1.mp4', 'octets': 3, 'titre': 'La météo'},
        {'fichier': 'mes-favoris-2.mp4', 'octets': 3},
      ],
    });
    final up = MockClient(
      (r) async => r.url.pathSegments.last == 'liste.json'
          ? http.Response.bytes(utf8.encode(body), 200)
          : http.Response.bytes([1, 2, 3], 200),
    );
    final off = MockClient((_) async => throw const SocketException('coupé'));
    expect(await loadTutoVideos(dir: dir, client: off), isEmpty);
    // Réglage désactivé : rien ne se télécharge, sauf depuis le menu Tuto.
    await setHomeAnimationsEnabled(false);
    await syncHomeAnimations(dir: dir, client: up);
    expect(names(), isEmpty);
    await syncHomeAnimations(dir: dir, client: up, force: true);
    expect(names(), ['mes-favoris-2.mp4', 'z-1.mp4']);
    for (final c in [up, off]) {
      final l = await loadTutoVideos(dir: dir, client: c);
      expect([for (final a in l) a.title], ['La météo', 'Mes favoris']);
    }
    // Déjà sur le téléphone, sinon lue sur le site.
    final l = await loadTutoVideos(dir: dir, client: off);
    expect((await locateTutoVideo(l.first, dir: dir)).file, isNotNull);
    File('${dir.path}/z-1.mp4').deleteSync();
    final at = await locateTutoVideo(l.first, dir: dir);
    expect(at.file, isNull);
    expect(at.url.path, endsWith('/api/animations/z-1.mp4'));
  });

  test('quinze animations au plus', () {
    final l = parseHomeAnimations(
      _list({for (var i = 0; i < 20; i++) 'v$i-1.mp4': 10}),
    );
    expect(l, hasLength(15));
  });

  testWidgets('tuto : à la suite, pause, puis fermeture à la fin', (
    tester,
  ) async {
    final player = _FakePlayer();
    VideoPlayerPlatform.instance = player;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => dir.path,
    );
    Directory('${dir.path}/animations').createSync();
    for (final n in ['a-1.mp4', 'b-1.mp4']) {
      File('${dir.path}/animations/$n').writeAsBytesSync([1]);
    }
    Future<void> settle() async {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await tester.pump(const Duration(milliseconds: 400));
    }

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) => TextButton(
            onPressed: () => Navigator.of(c).push(
              MaterialPageRoute<void>(
                builder: (_) => const TutoPlayer(
                  videos: [
                    (file: 'a-1.mp4', bytes: 1, title: 'Un'),
                    (file: 'b-1.mp4', bytes: 1, title: 'Deux'),
                  ],
                ),
              ),
            ),
            child: const Text('menu'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('menu'));
    await tester.pump();
    await settle();
    expect(find.byType(VideoPlayer), findsOneWidget);
    expect(player.calls.last, 'play');
    expect(find.text('1/2 · Un'), findsNothing);

    await tester.tapAt(const Offset(400, 500));
    await tester.pump();
    expect(player.calls.last, 'pause');
    expect(find.text('1/2 · Un'), findsOneWidget);
    await tester.tapAt(const Offset(400, 500));
    await tester.pump();

    player.events.add(VideoEvent(eventType: VideoEventType.completed));
    await tester.pump();
    await settle();
    expect(
      player.calls.where((c) => c.startsWith('create')).last,
      contains('b-1.mp4'),
    );
    expect(player.calls, contains('dispose'));
    player.events.add(VideoEvent(eventType: VideoEventType.completed));
    await tester.pump();
    await settle();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(TutoPlayer), findsNothing);
    expect(find.text('menu'), findsOneWidget);
  });

  test('choix au hasard, jamais deux fois la même de suite', () async {
    expect(await pickHomeAnimation(dir: dir), isNull);
    for (final n in ['a-1.mp4', 'b-1.mp4', 'c-1.mp4']) {
      File('${dir.path}/$n').writeAsBytesSync([1]);
    }
    File('${dir.path}/d-1.mp4.part').writeAsBytesSync([1]);
    final seen = <String>{};
    String? last;
    for (var i = 0; i < 60; i++) {
      final f = (await pickHomeAnimation(dir: dir))!.uri.pathSegments.last;
      expect(f, isNot(last));
      seen.add(last = f);
    }
    expect(seen, {'a-1.mp4', 'b-1.mp4', 'c-1.mp4'});
    await setHomeAnimationsEnabled(false);
    expect(await pickHomeAnimation(dir: dir), isNull);
  });

  test(
    'ordre du site : à la suite, répétition, vidéo absente, reprise',
    () async {
      for (final n in ['a-1.mp4', 'b-1.mp4', 'c-1.mp4']) {
        File('${dir.path}/$n').writeAsBytesSync([1]);
      }
      void order(List<Object> l) => File('${dir.path}/liste.json')
          .writeAsStringSync(jsonEncode({'animations': [], 'ouverture': l}));
      Future<String> next() async =>
          (await pickHomeAnimation(dir: dir))!.uri.pathSegments.last[0];
      // d n'est pas encore téléchargée : elle est sautée.
      order(['b-1.mp4', 'a-1.mp4', 'd-1.mp4', 'c-1.mp4', 'a-1.mp4', 3]);
      expect([for (var i = 0; i < 6; i++) await next()].join(), 'bacaba');
      // Vidéo renommée sur le site, ordre pas encore corrigé : même place.
      order(['c-7.mp4']);
      expect(await next(), 'c');
      // Ordre raccourci sur le site : on repart sans erreur.
      order(['c-1.mp4']);
      expect(await next(), 'c');
      // Aucune vidéo de l'ordre sur le téléphone : une autre, au hasard.
      order(['d-1.mp4']);
      expect(await next(), isNotEmpty);
    },
  );

  testWidgets('accueil : logo, animation, puis la carte à la fin', (
    tester,
  ) async {
    final player = _FakePlayer();
    VideoPlayerPlatform.instance = player;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => dir.path,
    );
    Directory('${dir.path}/animations').createSync();
    File('${dir.path}/animations/a-1.mp4').writeAsBytesSync([1]);
    // Tuto des trois modes déjà vu : la vidéo passe.
    SharedPreferences.setMockInitialValues({'modesIntroSeen': true});

    await tester.runAsync(() async {
      await tester.pumpWidget(const MaterialApp(home: HomeScreen()));
      expect(find.byType(SpotWord), findsOneWidget);
      // Vrais accès aux fichiers, puis les 2 secondes de logo.
      await Future<void>.delayed(const Duration(milliseconds: 2500));
    });
    await tester.pump();
    expect(find.byType(VideoPlayer), findsOneWidget);
    expect(player.calls.first, 'mix true');
    expect(player.calls, containsAllInOrder(['vol 0.0', 'play']));
    expect(find.byType(MapScreen), findsNothing);

    player.events.add(VideoEvent(eventType: VideoEventType.completed));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(MapScreen), findsOneWidget);
    // L'animation s'arrête et se libère une fois la carte affichée.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 800)),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(player.calls, containsAllInOrder(['pause', 'dispose']));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });
}

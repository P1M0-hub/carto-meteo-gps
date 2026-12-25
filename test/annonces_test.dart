import 'dart:convert';
import 'dart:io';

import 'package:carto_meteo_gps/src/annonces.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _body = '''
{"messages":[
  {"id":3,"titre":"Joyeux Noël","texte":"Bonne fête","lien":"https://spot.maxofficine.fr","debut":"2026-12-25"},
  {"id":4,"titre":"Plus tard","texte":"…","debut":"2027-01-10","fin":"2027-01-12"},
  {"id":5,"titre":"Lien douteux","texte":"x","lien":"javascript:alert(1)"},
  {"id":"6","titre":"id illisible","texte":"x"}
],"ouvertures":[
  {"id":1,"type":"image","fichier":"noel-1.jpg","url":"https://spot.maxofficine.fr/api/medias/accueil/noel-1.jpg","octets":3,"duree":5,"debut":"2026-12-24","fin":"2026-12-26"},
  {"id":2,"type":"video","fichier":"nouvel-an-1.mp4","url":"https://spot.maxofficine.fr/api/medias/accueil/nouvel-an-1.mp4","octets":4,"duree":4,"debut":"2026-12-25","fin":"2027-01-01"},
  {"id":7,"type":"video","fichier":"../x.mp4","url":"https://a/b","octets":4,"debut":"2026-12-25","fin":"2027-01-01"}
]}''';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('lit la réponse du site et ignore les entrées douteuses', () {
    final a = parseAnnonces(_body);
    expect(a.messages.map((m) => m.id), [3, 4, 5]);
    expect(a.messages.first.link, 'https://spot.maxofficine.fr');
    expect(a.messages[2].link, isNull);
    expect(a.ouvertures.map((o) => o.file), ['noel-1.jpg', 'nouvel-an-1.mp4']);
    expect(a.ouvertures.first.duration, const Duration(seconds: 5));
    expect(a.ouvertures.first.video, isFalse);
    expect(() => parseAnnonces('[]'), throwsFormatException);
  });

  test('ouverture du jour : la plus récemment commencée', () {
    final o = parseAnnonces(_body).ouvertures;
    expect(ouvertureFor(o, '2026-12-23'), isNull);
    expect(ouvertureFor(o, '2026-12-24')?.id, 1);
    expect(ouvertureFor(o, '2026-12-26')?.id, 2);
    expect(ouvertureFor(o, '2027-01-01')?.id, 2);
    expect(ouvertureFor(o, '2027-01-02'), isNull);
  });

  test('messages du jour, une seule fois', () {
    final m = parseAnnonces(_body).messages;
    expect(messagesToShow(m, '2026-12-25', {}).map((x) => x.id), [3, 5]);
    expect(messagesToShow(m, '2026-12-25', {3}).map((x) => x.id), [5]);
    expect(messagesToShow(m, '2027-01-11', {3, 5}).map((x) => x.id), [4]);
    expect(isoDay(DateTime(2027, 1, 2)), '2027-01-02');
  });

  test('télécharge les ouvertures à l\'avance et choisit celle du jour', () async {
    SharedPreferences.setMockInitialValues({'annonces': 'ancien'});
    final dir = await Directory.systemTemp.createTemp('ouv');
    File('${dir.path}/vieille-1.jpg').writeAsBytesSync([1]);
    final client = MockClient((r) async {
      if (r.url.queryParameters['r'] == 'annonces') {
        return http.Response.bytes(utf8.encode(_body), 200);
      }
      if (r.url.path.endsWith('noel-1.jpg')) return http.Response.bytes([1, 2, 3], 200);
      // Vidéo coupée : pas gardée.
      return http.Response.bytes([1, 2], 200);
    });
    await syncAnnonces(dir: dir, client: client);
    final names = dir.listSync().map((f) => f.uri.pathSegments.last).toSet();
    expect(names, {'noel-1.jpg'});

    final noel = await pickOuverture(dir: dir, now: DateTime(2026, 12, 24));
    expect(noel?.video, isFalse);
    expect(noel?.duration, const Duration(seconds: 5));
    // Le 26, la vidéo du nouvel an devrait passer, mais elle est incomplète :
    // ouverture habituelle.
    expect(await pickOuverture(dir: dir, now: DateTime(2026, 12, 26)), isNull);
    expect(await pickOuverture(dir: dir, now: DateTime(2027, 2, 1)), isNull);
    await dir.delete(recursive: true);
  });

  test('sans réseau : on garde la dernière réponse', () async {
    SharedPreferences.setMockInitialValues({'annonces': _body});
    final dir = await Directory.systemTemp.createTemp('ouv');
    File('${dir.path}/noel-1.jpg').writeAsBytesSync([1, 2, 3]);
    await syncAnnonces(
      dir: dir,
      client: MockClient((_) async => throw const SocketException('hors ligne')),
    );
    expect(File('${dir.path}/noel-1.jpg').existsSync(), isTrue);
    expect(
      (await pickOuverture(dir: dir, now: DateTime(2026, 12, 25)))?.video,
      isFalse,
    );
    await dir.delete(recursive: true);
  });
}

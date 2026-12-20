import 'dart:convert';

import 'package:carto_meteo_gps/src/updates.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('compareVersions ignore le v et le numéro de build', () {
    expect(compareVersions('v2.12.0', '2.11.0'), greaterThan(0));
    expect(compareVersions('2.11.0+15', 'v2.11.0'), 0);
    expect(compareVersions('2.9.0', '2.10.0'), lessThan(0));
    expect(compareVersions('3', '2.99.99'), greaterThan(0));
  });

  String release(String tag, List<String> assets) => jsonEncode({
    'tag_name': tag,
    'body': 'Nouveautés',
    'assets': [
      for (final a in assets)
        {'name': a, 'browser_download_url': 'https://exemple/$a'},
    ],
  });

  test('parseLatestRelease trouve une version plus récente', () {
    final u = parseLatestRelease(release('v2.12.0', ['spot.apk']), '2.11.0');
    expect(u, isNotNull);
    expect(u!.version, '2.12.0');
    expect(u.apkUrl, 'https://exemple/spot.apk');
    expect(u.notes, 'Nouveautés');
  });

  test('parseLatestRelease ignore une version identique ou sans APK', () {
    expect(
      parseLatestRelease(release('v2.11.0', ['spot.apk']), '2.11.0'),
      isNull,
    );
    expect(
      parseLatestRelease(release('v2.12.0', ['spot.zip']), '2.11.0'),
      isNull,
    );
  });

  String server(String v, {String min = ''}) => jsonEncode({
    'version': v,
    'apk': 'https://exemple/spot.apk',
    'notes': ' Nouveautés ',
    'minimale': min,
  });

  test('parseServerUpdate lit la réponse du serveur de Spot', () {
    final u = parseServerUpdate(server('2.21.0'), '2.20.0');
    expect(u, isNotNull);
    expect(u!.version, '2.21.0');
    expect(u.apkUrl, 'https://exemple/spot.apk');
    expect(u.notes, 'Nouveautés');
    expect(u.required, isFalse);
    expect(parseServerUpdate(server('2.21.0'), '2.21.0'), isNull);
  });

  test('parseServerUpdate : sous la version minimale, mise à jour requise', () {
    expect(
      parseServerUpdate(server('2.21.0', min: '2.21.0'), '2.20.1')!.required,
      isTrue,
    );
    expect(
      parseServerUpdate(server('2.21.0', min: '2.15.0'), '2.20.1')!.required,
      isFalse,
    );
  });

  test('parseServerUpdate refuse une réponse incomplète', () {
    expect(
      () =>
          parseServerUpdate('{"ERROR":"Dernière version inconnue"}', '2.20.0'),
      throwsFormatException,
    );
  });

  test(
    'vérification au retour : une fois par jour, ou par heure si requise',
    () {
      final now = DateTime(2026, 12, 20, 18);
      expect(shouldCheckOnResume(null, now), isTrue);
      expect(
        shouldCheckOnResume(now.subtract(const Duration(hours: 5)), now),
        isFalse,
      );
      expect(
        shouldCheckOnResume(now.subtract(const Duration(hours: 25)), now),
        isTrue,
      );
      expect(
        shouldCheckOnResume(
          now.subtract(const Duration(hours: 2)),
          now,
          required: true,
        ),
        isTrue,
      );
    },
  );

  test('texte de la fenêtre : avertissements puis nouveautés', () {
    const u = SpotUpdate(
      version: '2.21.0',
      apkUrl: 'https://exemple/spot.apk',
      notes: 'Nouveautés',
      required: true,
    );
    final t = updateDialogText(u, installed: '2.19.0', hadProblem: true);
    expect(t, contains('(2.19.0) n\'est plus prise en charge'));
    expect(t, contains('problème lors de sa dernière utilisation'));
    expect(t, endsWith('Nouveautés'));
    const simple = SpotUpdate(version: '2.21.0', apkUrl: '', notes: '');
    expect(updateDialogText(simple), 'Une nouvelle version est prête.');
  });
}

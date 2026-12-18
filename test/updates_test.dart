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
}

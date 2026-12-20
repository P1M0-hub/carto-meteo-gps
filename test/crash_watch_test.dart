import 'dart:async';
import 'dart:io';

import 'package:carto_meteo_gps/src/crash_watch.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('les erreurs de réseau ne sont pas des plantages', () {
    expect(isNetworkError(const SocketException('Failed host lookup')), isTrue);
    expect(isNetworkError(TimeoutException('trop long')), isTrue);
    expect(isNetworkError(StateError('Bad state: No element')), isFalse);
    expect(isNetworkError(TypeError()), isFalse);
  });

  test('rapport : erreur puis pile d\'appels, longueur limitée', () {
    final stack = StackTrace.fromString('#0 a (x.dart:1)\n\n#1 b (y.dart:2)\n');
    expect(
      crashReport(StateError('oups'), stack),
      'Bad state: oups\n#0 a (x.dart:1)\n#1 b (y.dart:2)',
    );
    expect(crashReport('x' * 5000, null).length, crashMessageMax);
  });
}

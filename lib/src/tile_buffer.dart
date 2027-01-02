/// Mémoire tampon des cartes OpenTopoMap : les tuiles déjà vues, prêtes à
/// afficher, gardées sur l'appareil jusqu'à une taille limite. Rien dans la
/// version web : le navigateur garde lui-même les tuiles reçues.
library;

import 'dart:math' as math;

export 'tile_buffer_io.dart'
    if (dart.library.js_interop) 'tile_buffer_web.dart';

/// Tailles proposées, en Mo.
const tileBufferChoices = [100, 300, 600, 1000];
const tileBufferDefaultMb = 300;

/// Une tuile gardée : sa taille, combien de fois elle a servi, et quand.
class KeptTile {
  KeptTile(this.size, this.uses, this.last, this.written);
  int size;
  int uses;
  DateTime last;

  /// Reçue du serveur à cette date.
  DateTime written;

  /// Une même consultation (aller-retour sur la carte) ne compte qu'une fois.
  void use(DateTime now) {
    if (now.difference(last) >= const Duration(hours: 1)) uses++;
    last = now;
  }

  /// Ce qu'elle vaut : ses consultations, divisées par deux chaque mois passé
  /// sans la revoir.
  double value(DateTime now) =>
      uses *
      math.pow(.5, now.difference(last).inMinutes / (30 * 24 * 60)) *
      1.0;
}

/// Tuiles à effacer pour que [tiles] ne dépasse plus [limit] octets : les
/// moins consultées d'abord. Un dixième de place est libéré d'avance, pour ne
/// pas recommencer à chaque tuile.
List<String> tilesToDrop(Map<String, KeptTile> tiles, int limit, DateTime now) {
  var total = tiles.values.fold(0, (n, t) => n + t.size);
  if (total <= limit) return const [];
  final order = [
    for (final e in tiles.entries) (e.key, e.value.size, e.value.value(now)),
  ]..sort((a, b) => a.$3.compareTo(b.$3));
  final out = <String>[];
  for (final (name, size, _) in order) {
    if (total <= limit * .9) break;
    out.add(name);
    total -= size;
  }
  return out;
}

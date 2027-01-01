import 'dart:math' as math;
import 'dart:typed_data';

/// Noms plus lisibles sur une tuile d'OpenTopoMap recolorée : lettres noircies
/// et épaissies d'un point, halo blanc renforcé.
///
/// Référence : source-v3/hiver_v3.py de l'essai validé par François. Ne
/// reconnaît que les noms horizontaux ; un trait sombre non reconnu n'est
/// jamais effacé : un nom manqué reste comme avant.
class TileNames {
  TileNames._(this.width, this.height, this._light, this._letters);

  /// Cherche les noms dans la tuile d'origine [rgba] ; null s'il n'y en a pas.
  static TileNames? find(Uint8List rgba, int width) {
    final height = rgba.length ~/ 4 ~/ width;
    final light = Float64List(width * height);
    final dark = Uint8List(width * height);
    for (var i = 0, p = 0; i < light.length; i++, p += 4) {
      final r = rgba[p], g = rgba[p + 1], b = rgba[p + 2];
      final l = light[i] = (30 * r + 59 * g + 11 * b) / 100;
      if (l < 165 &&
          math.max(r, math.max(g, b)) - math.min(r, math.min(g, b)) < 40) {
        dark[i] = 1;
      }
    }
    final letters = _findLetters(
      _marks(dark, light, width, height),
      width,
      height,
    );
    return letters == null ? null : TileNames._(width, height, light, letters);
  }

  final int width, height;
  final Float64List _light;
  final Uint8List _letters;

  /// Taches sombres d'un seul tenant (8 voisins), dans l'ordre de lecture.
  static List<_Mark> _marks(Uint8List dark, Float64List light, int w, int h) {
    final owner = Int32List(w * h); // numéro de la tache, 0 : aucune
    final seen = Int32List(w * h); // dernière tache dont c'est un voisin
    final out = <_Mark>[];
    for (var start = 0; start < dark.length; start++) {
      if (dark[start] == 0 || owner[start] != 0) continue;
      final id = out.length + 1;
      final px = [start];
      owner[start] = id;
      var l = w, r = 0, t = h, b = 0;
      var darkest = 255.0;
      for (var k = 0; k < px.length; k++) {
        final i = px[k], x = i % w, y = i ~/ w;
        l = math.min(l, x);
        r = math.max(r, x);
        t = math.min(t, y);
        b = math.max(b, y);
        darkest = math.min(darkest, light[i]);
        for (var yy = math.max(0, y - 1); yy <= y + 1 && yy < h; yy++) {
          for (var xx = math.max(0, x - 1); xx <= x + 1 && xx < w; xx++) {
            final j = yy * w + xx;
            if (dark[j] == 1 && owner[j] == 0) {
              owner[j] = id;
              px.add(j);
            }
          }
        }
      }
      // Halo clair du pourtour : inutile pour une tache trop grande pour être
      // une lettre.
      var around = 0, over180 = 0, over170 = 0;
      if (r - l <= 45 && b - t <= 21) {
        for (final i in px) {
          final x = i % w, y = i ~/ w;
          for (var yy = math.max(0, y - 1); yy <= y + 1 && yy < h; yy++) {
            for (var xx = math.max(0, x - 1); xx <= x + 1 && xx < w; xx++) {
              final j = yy * w + xx;
              if (owner[j] == id || seen[j] == id) continue;
              seen[j] = id;
              around++;
              if (light[j] > 180) over180++;
              if (light[j] > 170) over170++;
            }
          }
        }
      }
      out.add(
        _Mark(
          l,
          r,
          t,
          b,
          px,
          darkest,
          around == 0 ? 0 : over180 / around,
          around == 0 ? 0 : over170 / around,
        ),
      );
    }
    return out;
  }

  /// Points des noms : au moins trois lettres posées sur la même ligne.
  static Uint8List? _findLetters(List<_Mark> marks, int w, int h) {
    final found = <(int, _Mark)>[
      for (final (i, m) in marks.indexed)
        if (m.height >= 5 &&
            m.height <= 16 &&
            m.r - m.l <= 45 &&
            m.darkest <= 110 &&
            m.halo180 >= .7)
          (i, m),
    ]..sort((a, b) => a.$2.l != b.$2.l ? a.$2.l - b.$2.l : a.$1 - b.$1);
    final cand = [for (final (_, m) in found) m];
    final taken = List.filled(cand.length, false);
    Uint8List? out;
    for (var i = 0; i < cand.length; i++) {
      if (taken[i]) continue;
      final base = cand[i].b, left = cand[i].l;
      final line = [i];
      var right = cand[i].r;
      for (var j = i + 1; j < cand.length; j++) {
        if (taken[j]) continue;
        if (cand[j].l - right > 12) break;
        if ((cand[j].b - base).abs() <= 1) {
          line.add(j);
          right = math.max(right, cand[j].r);
        }
      }
      // Au bord de la tuile, la suite du nom est à côté : deux suffisent.
      final edge = left <= 1 || right >= w - 2;
      final same = line.where((k) => cand[k].b == base).length;
      final long = right - left + 1;
      if (line.length < (edge ? 2 : 3) ||
          same < .6 * line.length ||
          long < 14 ||
          long / line.length > 16) {
        continue;
      }
      var tall = 0;
      for (final k in line) {
        taken[k] = true;
        tall = math.max(tall, cand[k].height);
      }
      // Toute la ligne : points, accents, tirets et jambages compris.
      for (final m in marks) {
        if (m.l >= left - 7 &&
            m.r <= right + 7 &&
            m.t >= base - tall - 4 &&
            m.b <= base + 5 &&
            m.t <= base &&
            m.height <= tall + 5 &&
            m.r - m.l <= 45 &&
            m.halo170 >= .5) {
          out ??= Uint8List(w * h);
          for (final p in m.px) {
            out[p] = 1;
          }
        }
      }
    }
    return out;
  }

  /// Points de [from] et leurs 8 voisins.
  Uint8List _grow(Uint8List from) {
    final out = Uint8List(from.length);
    for (var i = 0; i < from.length; i++) {
      if (from[i] == 0) continue;
      final x = i % width, y = i ~/ width;
      for (var yy = math.max(0, y - 1); yy <= y + 1 && yy < height; yy++) {
        for (var xx = math.max(0, x - 1); xx <= x + 1 && xx < width; xx++) {
          out[yy * width + xx] = 1;
        }
      }
    }
    return out;
  }

  /// Écrit les noms par-dessus la tuile recolorée [rgba].
  void paint(Uint8List rgba) {
    final near1 = _grow(_letters), near2 = _grow(near1), near3 = _grow(near2);
    double ink(int i) => near1[i] == 0
        ? 0
        : ((215 - _light[i]) / 190).clamp(0.0, 1.0) *
              (_letters[i] == 1 ? 1 : .8);
    for (var i = 0; i < near3.length; i++) {
      if (near3[i] == 0) continue;
      var halo = near2[i] == 1 ? .9 : .45;
      if (_letters[i] == 0) halo *= ((_light[i] - 130) / 60).clamp(0.0, 1.0);
      // La même lettre, décalée d'un point à droite, l'épaissit.
      final e = math.max(ink(i), i % width == 0 ? 0.0 : ink(i - 1) * .7);
      for (final (k, text) in const [(0, 0), (1, 8), (2, 20)]) {
        final o = rgba[i * 4 + k] * (1 - halo) + 255 * halo;
        rgba[i * 4 + k] = (o * (1 - e) + text * e).floor().clamp(0, 255);
      }
    }
  }
}

/// Tache sombre : cadre, points, clarté la plus basse, part claire du
/// pourtour.
class _Mark {
  _Mark(
    this.l,
    this.r,
    this.t,
    this.b,
    this.px,
    this.darkest,
    this.halo180,
    this.halo170,
  );
  final int l, r, t, b;
  final List<int> px;
  final double darkest, halo180, halo170;
  int get height => b - t + 1;
}

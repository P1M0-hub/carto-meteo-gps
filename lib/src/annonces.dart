import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

/// Annonces programmées depuis la page d'administration du site
/// (spot.maxofficine.fr/moderation) :
///  - messages : une fenêtre à l'ouverture de Spot, une seule fois par
///    téléphone, entre deux dates ;
///  - ouvertures : une image ou une animation jouée à l'ouverture à la place
///    de la vidéo tuto, entre deux dates.
///
/// L'appli lit `?r=annonces` à chaque lancement et garde la réponse. Les
/// ouvertures sont téléchargées à l'avance : le jour venu, elles passent
/// même sans réseau. Sans fichier complet, l'ouverture habituelle se joue.
const _annoncesApi = String.fromEnvironment(
  'SPOT_STATS',
  defaultValue: 'https://spot.maxofficine.fr/api/index.php',
);

const _kCache = 'annonces';
const _kSeen = 'annoncesVues';

/// Au-delà, une ouverture est ignorée (le site refuse déjà plus de 15 Mo).
const maxOuvertureBytes = 15 * 1000 * 1000;

typedef AnnonceMessage = ({
  int id,
  String title,
  String text,
  String? link,
  String? start,
  String? end,
});

typedef Ouverture = ({
  int id,
  bool video,
  String file,
  Uri url,
  int bytes,
  Duration duration,
  String start,
  String end,
});

final _safeFile = RegExp(r'^[a-z0-9][a-z0-9-]*\.(mp4|jpg|png|webp)$');
final _date = RegExp(r'^\d{4}-\d{2}-\d{2}$');

String? _dateOrNull(Object? v) => v is String && _date.hasMatch(v) ? v : null;

/// « 2026-12-25 » pour [now], heure du téléphone.
String isoDay(DateTime now) =>
    '${now.year.toString().padLeft(4, '0')}-'
    '${now.month.toString().padLeft(2, '0')}-'
    '${now.day.toString().padLeft(2, '0')}';

bool _inPeriod(String day, String? start, String? end) =>
    (start == null || start.compareTo(day) <= 0) &&
    (end == null || end.compareTo(day) >= 0);

/// Lit la réponse du site. Lève une exception si ce n'en est pas une.
({List<AnnonceMessage> messages, List<Ouverture> ouvertures}) parseAnnonces(
  String body,
) {
  final json = jsonDecode(body);
  if (json is! Map) throw const FormatException('annonces');
  final messages = <AnnonceMessage>[
    for (final m in (json['messages'] as List?) ?? const [])
      if (m
          case {
            'id': final int id,
            'titre': final String title,
            'texte': final String text,
          }
          when title.trim().isNotEmpty || text.trim().isNotEmpty)
        (
          id: id,
          title: title.trim(),
          text: text.trim(),
          link: switch (m['lien']) {
            final String l when l.startsWith('https://') => l,
            _ => null,
          },
          start: _dateOrNull(m['debut']),
          end: _dateOrNull(m['fin']),
        ),
  ];
  final ouvertures = <Ouverture>[
    for (final o in (json['ouvertures'] as List?) ?? const [])
      if (o
          case {
            'id': final int id,
            'type': final String type,
            'fichier': final String file,
            'url': final String url,
            'octets': final int bytes,
            'debut': final String start,
            'fin': final String end,
          }
          when (type == 'image' || type == 'video') &&
              _safeFile.hasMatch(file) &&
              url.startsWith('https://') &&
              bytes > 0 &&
              bytes <= maxOuvertureBytes &&
              _date.hasMatch(start) &&
              _date.hasMatch(end))
        (
          id: id,
          video: type == 'video',
          file: file,
          url: Uri.parse(url),
          bytes: bytes,
          duration: Duration(
            seconds: switch (o['duree']) {
              final int s when s >= 2 && s <= 15 => s,
              _ => 4,
            },
          ),
          start: start,
          end: end,
        ),
  ];
  return (messages: messages, ouvertures: ouvertures);
}

/// L'ouverture du jour : la plus récemment commencée (puis la plus récente).
Ouverture? ouvertureFor(List<Ouverture> list, String day) {
  Ouverture? best;
  for (final o in list) {
    if (!_inPeriod(day, o.start, o.end)) continue;
    if (best == null ||
        o.start.compareTo(best.start) > 0 ||
        (o.start == best.start && o.id > best.id)) {
      best = o;
    }
  }
  return best;
}

/// Messages à montrer aujourd'hui, pas encore vus, du plus ancien au plus récent.
List<AnnonceMessage> messagesToShow(
  List<AnnonceMessage> list,
  String day,
  Set<int> seen,
) => [
  for (final m in list)
    if (!seen.contains(m.id) && _inPeriod(day, m.start, m.end)) m,
];

Future<Directory> _defaultDir() async =>
    Directory('${(await getApplicationSupportDirectory()).path}/ouvertures');

/// Les ouvertures se téléchargent sur Android seulement (pas de lecteur
/// vidéo ailleurs) ; les messages s'affichent partout.
final ouverturesSupported =
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

Future<void>? _syncing;
Future<void>? _listing;

/// Lit les annonces du site, garde la réponse et aligne les fichiers
/// d'ouverture. Sans réseau, tout reste en place.
Future<void> syncAnnonces({Directory? dir, http.Client? client}) {
  if (_syncing case final s?) return s;
  final c = client ?? http.Client();
  final listing = _fetchList(c);
  _listing = listing.then((_) {});
  return _syncing = listing
      .then((a) async {
        if (a != null && (ouverturesSupported || dir != null)) {
          await _alignFiles(a.ouvertures, dir, c);
        }
      })
      .catchError((_) {})
      .whenComplete(() {
        _syncing = null;
        if (client == null) c.close();
      });
}

/// Attend que la liste du site soit lue (sans les téléchargements), au plus [max].
Future<void> annoncesListed({Duration max = const Duration(seconds: 8)}) async {
  try {
    await (_listing ?? Future<void>.value()).timeout(max);
  } catch (_) {}
}

Future<({List<AnnonceMessage> messages, List<Ouverture> ouvertures})?>
_fetchList(http.Client c) async {
  try {
    final r = await c
        .get(
          Uri.parse(_annoncesApi).replace(queryParameters: {'r': 'annonces'}),
        )
        .timeout(const Duration(seconds: 8));
    if (r.statusCode != 200) return null;
    final body = utf8.decode(r.bodyBytes);
    final a = parseAnnonces(body);
    final p = await SharedPreferences.getInstance();
    await p.setString(_kCache, body);
    return a;
  } catch (_) {
    // Sans réseau ou site indisponible : on garde ce qu'on a.
    return null;
  }
}

Future<void> _alignFiles(
  List<Ouverture> list,
  Directory? dir,
  http.Client c,
) async {
  final d = dir ?? await _defaultDir();
  await d.create(recursive: true);
  final names = {for (final o in list) o.file};
  await for (final f in d.list()) {
    if (f is File && !names.contains(f.uri.pathSegments.last)) {
      await f.delete();
    }
  }
  for (final o in list) {
    final f = File('${d.path}/${o.file}');
    if (await f.exists()) continue;
    try {
      await _download(c, o.url, f, o.bytes);
    } catch (_) {
      // Elle reviendra au prochain lancement.
    }
  }
}

/// Le fichier ne prend son nom qu'une fois complet.
Future<void> _download(http.Client c, Uri url, File to, int bytes) async {
  final part = File('${to.path}.part');
  final sink = part.openWrite();
  var got = 0;
  try {
    final r = await c
        .send(http.Request('GET', url))
        .timeout(const Duration(seconds: 15));
    if (r.statusCode != 200) throw HttpException('${r.statusCode}', uri: url);
    await for (final chunk in r.stream.timeout(const Duration(seconds: 30))) {
      got += chunk.length;
      if (got > bytes) break;
      sink.add(chunk);
    }
  } finally {
    await sink.close();
    if (got != bytes) await part.delete();
  }
  if (got != bytes) throw const HttpException('fichier incomplet');
  await part.rename(to.path);
}

Future<({List<AnnonceMessage> messages, List<Ouverture> ouvertures})?>
_cached() async {
  try {
    final p = await SharedPreferences.getInstance();
    final body = p.getString(_kCache);
    return body == null ? null : parseAnnonces(body);
  } catch (_) {
    return null;
  }
}

/// L'ouverture à jouer aujourd'hui, si son fichier est complet sur le
/// téléphone. Null : ouverture habituelle.
Future<({File file, bool video, Duration duration})?> pickOuverture({
  Directory? dir,
  DateTime? now,
}) async {
  if (!ouverturesSupported && dir == null) return null;
  try {
    final a = await _cached();
    if (a == null) return null;
    final o = ouvertureFor(a.ouvertures, isoDay(now ?? DateTime.now()));
    if (o == null) return null;
    final f = File('${(dir ?? await _defaultDir()).path}/${o.file}');
    if (!await f.exists() || await f.length() != o.bytes) return null;
    return (file: f, video: o.video, duration: o.duration);
  } catch (_) {
    return null;
  }
}

bool _showing = false;

/// Affiche les messages du jour pas encore vus, un par un. Chacun est
/// marqué vu dès qu'il s'affiche : il ne reviendra pas.
Future<void> showAnnonceMessages(BuildContext context, {DateTime? now}) async {
  if (_showing) return;
  _showing = true;
  try {
    final a = await _cached();
    if (a == null || !context.mounted) return;
    final p = await SharedPreferences.getInstance();
    final seen = {
      for (final s in p.getStringList(_kSeen) ?? const <String>[])
        ?int.tryParse(s),
    };
    final list = messagesToShow(
      a.messages,
      isoDay(now ?? DateTime.now()),
      seen,
    );
    for (final m in list) {
      if (!context.mounted) return;
      seen.add(m.id);
      // On ne garde que les numéros récents (le site en envoie 20 au plus).
      final keep = (seen.toList()..sort()).reversed.take(100);
      await p.setStringList(_kSeen, [for (final s in keep) '$s']);
      if (!context.mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: m.title.isEmpty ? null : Text(m.title),
          content: SingleChildScrollView(child: Text(m.text)),
          actions: [
            if (m.link case final link?)
              TextButton(
                onPressed: () => launchUrl(
                  Uri.parse(link),
                  mode: LaunchMode.externalApplication,
                ),
                child: const Text('Ouvrir le lien'),
              ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('OK'),
            ),
          ],
        ),
      );
    }
  } catch (_) {
    // Préférences illisibles : pas de message cette fois.
  } finally {
    _showing = false;
  }
}

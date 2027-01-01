import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:share_plus/share_plus.dart';

import 'gpx.dart';
import 'ma_sortie.dart';
import 'ma_sortie_net.dart';
import 'ma_sortie_pick.dart';
import 'ma_sortie_store.dart';
import 'spot_brand.dart';
import 'snow_logo.dart';
import 'spot_cloud.dart';
import 'track_store.dart';

const recRed = Color(0xFFE53935);

/// Thème des écrans de Spot REC (Ma sortie) : fond noir, accents rouges.
ThemeData recTheme() => ThemeData(
  brightness: Brightness.dark,
  fontFamily: 'Roboto',
  colorScheme: ColorScheme.fromSeed(
    seedColor: recRed,
    brightness: Brightness.dark,
  ).copyWith(primary: recRed, onPrimary: Colors.white, surface: Colors.black),
  scaffoldBackgroundColor: Colors.black,
  canvasColor: Colors.black,
  dialogTheme: const DialogThemeData(backgroundColor: Color(0xFF141414)),
  bottomSheetTheme: const BottomSheetThemeData(
    backgroundColor: Color(0xFF141414),
  ),
  appBarTheme: const AppBarTheme(
    backgroundColor: Colors.black,
    foregroundColor: Colors.white,
  ),
);

/// Écran ou fenêtre de Spot REC, dans son thème noir.
/// Le texte et les icônes passent aussi en clair : dans une fenêtre du bas,
/// le fond vient du thème de l'écran d'origine (souvent clair), et le texte
/// sans couleur restait noir sur noir.
Widget recThemed(Widget child) {
  final t = recTheme();
  return Theme(
    data: t,
    child: DefaultTextStyle.merge(
      style: t.textTheme.bodyMedium!.copyWith(color: Colors.white),
      child: IconTheme.merge(
        data: const IconThemeData(color: Colors.white),
        child: child,
      ),
    ),
  );
}

/// Titre « Spot● » (point rouge) suivi de [text].
class RecTitle extends StatelessWidget {
  const RecTitle(this.text, {super.key, this.size = 22});
  final String text;
  final double size;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.center,
    children: [
      SpotSmall(size: size, rec: true),
      SizedBox(width: size * 0.5),
      Flexible(
        child: Text(
          text,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: Colors.white,
            fontSize: size * 0.8,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    ],
  );
}

// ---------------------------------------------------------- Météo du jour

/// Météo du jour d'une sortie, à partir du résumé gardé au départ
/// (« Éclaircies, -6 / 2 °C, vent 25 km/h, neige 10 cm ») : pictogramme,
/// températures, vent, neige ou pluie, et « Spot avait raison ».
class MeteoDuJour extends StatelessWidget {
  const MeteoDuJour(this.summary, {super.key, this.juste = false});
  final String summary;
  final bool juste;

  static (IconData, Color) picto(String word) => switch (word) {
    'Grand beau' => (Icons.wb_sunny, const Color(0xFFFFC107)),
    'Éclaircies' => (Icons.wb_cloudy, const Color(0xFFFFD54F)),
    'Couvert' => (Icons.cloud, const Color(0xFFB0BEC5)),
    'Brouillard' => (Icons.foggy, const Color(0xFFB0BEC5)),
    'Bruine' ||
    'Pluie' ||
    'Averses' => (Icons.water_drop, const Color(0xFF64B5F6)),
    'Neige' || 'Averses de neige' => (Icons.ac_unit, const Color(0xFF81D4FA)),
    'Orages' => (Icons.thunderstorm, const Color(0xFFFFB74D)),
    _ => (Icons.cloud_queue, const Color(0xFFB0BEC5)),
  };

  @override
  Widget build(BuildContext context) {
    final parts = summary.split(', ');
    final word = parts.first;
    final (icon, color) = picto(word);
    String? find(bool Function(String) t) => parts.skip(1).where(t).firstOrNull;
    final temp = find((p) => p.contains('°C'));
    final vent = find((p) => p.startsWith('vent'));
    final neige = find((p) => p.startsWith('neige'));
    final pluie = find((p) => p.startsWith('pluie'));
    Widget fact(IconData i, String t) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(i, size: 18, color: Colors.white70),
        const SizedBox(width: 4),
        Text(t),
      ],
    );
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF1E1E1E),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: juste ? const Color(0xFF43A047) : Colors.white24,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 40, color: color),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Météo du jour, prévue par Spot',
                      style: TextStyle(color: Colors.white60, fontSize: 12),
                    ),
                    Text(
                      word,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 16,
            runSpacing: 6,
            children: [
              if (temp != null) fact(Icons.thermostat, temp),
              if (vent != null) fact(Icons.air, vent.replaceFirst('vent ', '')),
              if (neige != null)
                fact(Icons.ac_unit, neige.replaceFirst('neige ', '')),
              if (pluie != null)
                fact(Icons.water_drop, pluie.replaceFirst('pluie ', '')),
            ],
          ),
          if (juste) ...[
            const SizedBox(height: 8),
            const Row(
              children: [
                Icon(Icons.check_circle, size: 18, color: Color(0xFF66BB6A)),
                SizedBox(width: 6),
                Text(
                  'Spot avait raison',
                  style: TextStyle(
                    color: Color(0xFF66BB6A),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

// ------------------------------------------------------------- Bouton REC

/// Icône du bouton « Ma sortie » : rond rouge dans un cercle blanc, avec
/// halo. Pendant l'enregistrement, le rond clignote ; en pause, deux barres.
class RecIcon extends StatefulWidget {
  const RecIcon({
    super.key,
    this.recording = false,
    this.paused = false,
    this.size = 30,
  });
  final bool recording;
  final bool paused;
  final double size;

  @override
  State<RecIcon> createState() => _RecIconState();
}

class _RecIconState extends State<RecIcon> with SingleTickerProviderStateMixin {
  late final AnimationController _blink = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(RecIcon old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    if (widget.recording && !widget.paused) {
      if (!_blink.isAnimating) _blink.repeat(reverse: true);
    } else {
      _blink.stop();
      _blink.value = 0;
    }
  }

  @override
  void dispose() {
    _blink.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    final inner = s * 0.56;
    return Container(
      width: s,
      height: s,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: s * 0.1),
        boxShadow: widget.paused
            ? null
            : [
                BoxShadow(
                  color: recRed.withValues(alpha: 0.35),
                  spreadRadius: s * 0.15,
                ),
                BoxShadow(
                  color: recRed.withValues(alpha: 0.55),
                  blurRadius: s * 0.45,
                  spreadRadius: s * 0.18,
                ),
              ],
      ),
      alignment: Alignment.center,
      child: widget.paused
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < 2; i++) ...[
                  if (i == 1) SizedBox(width: s * 0.12),
                  Container(width: s * 0.15, height: s * 0.45, color: recRed),
                ],
              ],
            )
          : FadeTransition(
              opacity: Tween(begin: 1.0, end: 0.25).animate(
                CurvedAnimation(parent: _blink, curve: Curves.easeInOut),
              ),
              child: Container(
                width: inner,
                height: inner,
                decoration: const BoxDecoration(
                  color: recRed,
                  shape: BoxShape.circle,
                ),
              ),
            ),
    );
  }
}

String fmtDuration(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes % 60;
  final s = d.inSeconds % 60;
  return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
}

// ------------------------------------------------------------ Menu de départ

enum SortieStart { record, noTrack }

/// Menu du bouton : démarrer l'enregistrement ou publier une sortie sans
/// trace, et la case « Partager ma position ». Renvoie (choix, partage).
Future<(SortieStart, bool)?> showSortieStartSheet(BuildContext context) {
  var share = false;
  return showModalBottomSheet<(SortieStart, bool)>(
    context: context,
    showDragHandle: true,
    backgroundColor: const Color(0xFF141414),
    builder: (ctx) => recThemed(
      StatefulBuilder(
        builder: (ctx, set) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: RecTitle('Ma sortie'),
                ),
                ListTile(
                  leading: const RecIcon(size: 28),
                  title: const Text('Démarrer l\'enregistrement'),
                  subtitle: const Text(
                    'La trace s\'enregistre, même écran éteint',
                  ),
                  onTap: () => Navigator.pop(ctx, (SortieStart.record, share)),
                ),
                if (SortieSettings.liveEnabled.value)
                  CheckboxListTile(
                    value: share,
                    controlAffinity: ListTileControlAffinity.leading,
                    title: const Text('Partager ma position'),
                    subtitle: const Text(
                      'Un proche suit votre trace en direct',
                    ),
                    secondary: IconButton(
                      tooltip: 'À quoi ça sert ?',
                      icon: const Icon(Icons.info_outline),
                      onPressed: () => explainLiveShare(ctx),
                    ),
                    onChanged: (v) async {
                      if (v == true && !await explainLiveShare(ctx)) return;
                      set(() => share = v ?? false);
                    },
                  ),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.edit_note, size: 30),
                  title: const Text('Publier une sortie sans trace'),
                  subtitle: const Text('Directement le formulaire'),
                  onTap: () => Navigator.pop(ctx, (SortieStart.noTrack, false)),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// Explique le partage de position. Renvoie true pour continuer.
Future<bool> explainLiveShare(BuildContext context) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => recThemed(
        AlertDialog(
          icon: const Icon(Icons.share_location, size: 36),
          title: const RecTitle('Partager ma position', size: 20),
          content: const SingleChildScrollView(
            child: Text(
              'En cas d\'incident ou d\'accident, un proche sait où vous êtes.\n\n'
              '• Au démarrage, Spot crée un lien que vous envoyez par SMS, '
              'WhatsApp, mail… avec le partage d\'Android.\n'
              '• Ce lien ouvre une page qui montre votre trace et votre '
              'dernière position.\n'
              '• Pour économiser la batterie et les données, Spot envoie '
              'votre position toutes les 5 minutes. Sans réseau, il envoie '
              'tout dès que le réseau revient.\n'
              '• Le lien cesse de marcher 24 h après la fin de la sortie, et '
              'les positions sont effacées du serveur.',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Annuler'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Partager'),
            ),
          ],
        ),
      ),
    ) ??
    false;

/// Ouvre le partage Android avec le lien de suivi.
Future<void> shareLiveLink(String link) => SharePlus.instance.share(
  ShareParams(
    text:
        'Suivez ma sortie en direct sur Spot : $link\n'
        'Spot, cartes et météo de montagne : https://spot.maxofficine.fr',
    subject: 'Ma sortie en direct',
  ),
);

/// Ouvre le partage avec le lien web d'une sortie publiée : les amis voient
/// la carte, la trace et les photos sans installer Spot.
Future<void> shareSortieLink(String id, String nom) => SharePlus.instance.share(
  ShareParams(
    text: 'Sortie « $nom » sur Spot (en ligne 7 jours) : ${sortieLink(id)}',
    subject: nom,
  ),
);

/// Message après une publication, avec « Envoyer le lien » si elle a réussi.
SnackBar publishedSnackBar(Sortie s, String msg) {
  final id = s.isOnline ? s.publishedId : null;
  return SnackBar(
    content: Text(msg),
    persist: false,
    action: id == null
        ? null
        : SnackBarAction(
            label: 'Envoyer le lien',
            onPressed: () => shareSortieLink(id, s.title),
          ),
  );
}

// --------------------------------------------------- Affichage de la trace

/// Sorties de « Mes sorties » affichées sur la carte (par identifiant).
final shownSorties = ValueNotifier<Map<String, List<TrackPoint>>>({});

/// Réglages d'affichage de la trace : couleur, épaisseur, départ et
/// arrivée ; avec une trace sur la carte, aussi « Centrer » et « Masquer ».
Future<void> showTraceStyleSheet(
  BuildContext context, {
  VoidCallback? onCenter,
  VoidCallback? onHide,
}) {
  void changed() => TraceStyle.save();
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    backgroundColor: const Color(0xFF141414),
    builder: (ctx) => recThemed(
      StatefulBuilder(
        builder: (ctx, set) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const RecTitle('Affichage de la trace', size: 20),
                const SizedBox(height: 16),
                const Text('Couleur'),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 12,
                  children: [
                    for (final c in TraceStyle.colors)
                      GestureDetector(
                        onTap: () => set(() {
                          TraceStyle.color.value = c;
                          changed();
                        }),
                        child: Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: Color(c),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: TraceStyle.color.value == c
                                  ? Colors.white
                                  : Colors.white24,
                              width: TraceStyle.color.value == c ? 3 : 1,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                const Text('Épaisseur'),
                const SizedBox(height: 8),
                SegmentedButton<double>(
                  segments: const [
                    ButtonSegment(value: 2.5, label: Text('Fine')),
                    ButtonSegment(value: 4.0, label: Text('Normale')),
                    ButtonSegment(value: 7.0, label: Text('Épaisse')),
                  ],
                  selected: {
                    TraceStyle.widths.contains(TraceStyle.width.value)
                        ? TraceStyle.width.value
                        : 4.0,
                  },
                  onSelectionChanged: (v) => set(() {
                    TraceStyle.width.value = v.first;
                    changed();
                  }),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: TraceStyle.ends.value,
                  title: const Text('Montrer le départ et l\'arrivée'),
                  subtitle: const Text(
                    'Point vert au départ, rouge à l\'arrivée',
                  ),
                  onChanged: (v) => set(() {
                    TraceStyle.ends.value = v;
                    changed();
                  }),
                ),
                if (onCenter != null || onHide != null) const Divider(),
                if (onCenter != null)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.center_focus_strong),
                    title: const Text('Centrer la carte sur la trace'),
                    onTap: () {
                      Navigator.pop(ctx);
                      onCenter();
                    },
                  ),
                if (onHide != null)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.visibility_off_outlined),
                    title: const Text('Masquer la trace'),
                    onTap: () {
                      Navigator.pop(ctx);
                      onHide();
                    },
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

// ------------------------------------------------------------- Fin de sortie

/// Fin de l'enregistrement : garder, publier, remplir maintenant ou plus tard.
/// Renvoie null si l'utilisateur choisit « Ne rien enregistrer » (après
/// confirmation) : la trace est alors effacée par l'appelant.
Future<({bool keep, bool publish, bool fillNow})?> askEndChoice(
  BuildContext context,
) {
  var keep = true;
  var publish = false;
  return showDialog<({bool keep, bool publish, bool fillNow})>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => recThemed(
      StatefulBuilder(
        // Le bouton retour ne doit pas effacer la sortie par erreur.
        builder: (ctx, set) => PopScope(
          canPop: false,
          child: AlertDialog(
            title: const RecTitle('Sortie terminée', size: 20),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: keep,
                  title: const Text('Garder dans mon appli'),
                  subtitle: const Text(
                    'Dans « Mes sorties », sur ce téléphone',
                  ),
                  onChanged: (v) => set(() => keep = v ?? false),
                ),
                if (SortieSettings.publishEnabled.value)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: publish,
                    title: const Text('Publier sur Spot'),
                    subtitle: const Text(
                      'Visible par tous pendant 7 jours, puis effacée',
                    ),
                    onChanged: (v) => set(() => publish = v ?? false),
                  ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: Colors.white60,
                    ),
                    icon: const Icon(Icons.delete_outline, size: 20),
                    label: const Text('Ne rien enregistrer'),
                    onPressed: () async {
                      final ok = await showDialog<bool>(
                        context: ctx,
                        builder: (c) => recThemed(
                          AlertDialog(
                            title: const Text('Ne rien enregistrer ?'),
                            content: const Text(
                              'La trace de cette sortie sera effacée du '
                              'téléphone. Impossible de revenir en arrière.',
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(c, false),
                                child: const Text('Annuler'),
                              ),
                              FilledButton(
                                onPressed: () => Navigator.pop(c, true),
                                child: const Text('Effacer'),
                              ),
                            ],
                          ),
                        ),
                      );
                      if (ok == true && ctx.mounted) Navigator.pop(ctx);
                    },
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: !keep && !publish
                    ? null
                    : () => Navigator.pop(ctx, (
                        keep: keep,
                        publish: publish,
                        fillNow: false,
                      )),
                child: const Text('Compléter plus tard'),
              ),
              FilledButton(
                onPressed: !keep && !publish
                    ? null
                    : () => Navigator.pop(ctx, (
                        keep: keep,
                        publish: publish,
                        fillNow: true,
                      )),
                child: const Text('Compléter maintenant'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

// -------------------------------------------------------------- Formulaire

/// Lit la trace GPX d'une sortie (vide si absente).
Future<List<TrackPoint>> sortieTrack(Sortie s) async {
  if (s.trackFile == null) return const [];
  for (final t in await listTracks()) {
    if (t.name == s.trackFile) return parseGpx(await t.read());
  }
  return const [];
}

/// Réduit une photo (1600 px au plus) et retire ses métadonnées (position
/// GPS, modèle du téléphone…). Tourne hors du fil de l'interface.
Future<Uint8List?> shrinkPhoto(Uint8List raw) => compute(_shrink, raw);

Uint8List? _shrink(Uint8List raw) {
  final decoded = img.decodeImage(raw);
  if (decoded == null) return null;
  var im = img.bakeOrientation(decoded);
  const maxSide = 1600;
  if (im.width > maxSide || im.height > maxSide) {
    im = im.width >= im.height
        ? img.copyResize(
            im,
            width: maxSide,
            interpolation: img.Interpolation.average,
          )
        : img.copyResize(
            im,
            height: maxSide,
            interpolation: img.Interpolation.average,
          );
  }
  im.exif = img.ExifData();
  return img.encodeJpg(im, quality: 80);
}

class SortieFormScreen extends StatefulWidget {
  const SortieFormScreen({super.key, required this.sortie});
  final Sortie sortie;

  @override
  State<SortieFormScreen> createState() => _SortieFormScreenState();
}

class _SortieFormScreenState extends State<SortieFormScreen> {
  late final Sortie s = widget.sortie;
  final _participants = TextEditingController();
  final _nom = TextEditingController();
  final _altSommet = TextEditingController();
  final _massif = TextEditingController();
  final _denivele = TextEditingController();
  final _altDepart = TextEditingController();
  final _altChaussage = TextEditingController();
  final _hDepart = TextEditingController();
  final _hArrivee = TextEditingController();
  final _meteoCom = TextEditingController();
  final _avalanches = TextEditingController();
  final _commentaire = TextEditingController();
  List<Summit> _nearby = const [];
  String? _prefillMsg;
  String? _meteoMsg;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _participants.text = s.participants;
    _nom.text = s.nom;
    _altSommet.text = s.neige.altitudeSommet?.toString() ?? '';
    _massif.text = s.massif;
    _denivele.text = s.neige.denivele?.toString() ?? '';
    _altDepart.text = s.neige.altitudeDepart?.toString() ?? '';
    _altChaussage.text = s.neige.altitudeChaussage?.toString() ?? '';
    _hDepart.text = s.heureDepart ?? '';
    _hArrivee.text = s.heureArrivee ?? '';
    _meteoCom.text = s.meteoCommentaire;
    _avalanches.text = s.neige.avalanches;
    _commentaire.text = s.commentaire;
    if (!s.infoDone && s.hasTrack) {
      _prefill();
    } else {
      _fetchDayWeather();
    }
  }

  @override
  void dispose() {
    for (final c in [
      _participants,
      _nom,
      _altSommet,
      _massif,
      _denivele,
      _altDepart,
      _altChaussage,
      _hDepart,
      _hArrivee,
      _meteoCom,
      _avalanches,
      _commentaire,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  void _setIfEmpty(TextEditingController c, Object? v) {
    if (c.text.trim().isEmpty && v != null) c.text = '$v';
  }

  /// Remplit les champs vides à partir de la trace, puis cherche le sommet.
  Future<void> _prefill() async {
    final pts = await sortieTrack(s);
    final f = trackFacts(pts);
    if (f == null || !mounted) return;
    setState(() {
      _setIfEmpty(_denivele, f.ascent);
      _setIfEmpty(_altDepart, f.startElevation?.round());
      _setIfEmpty(_altChaussage, f.startElevation?.round());
      if (f.start != null) _setIfEmpty(_hDepart, hhmm(f.start!));
      if (f.end != null) _setIfEmpty(_hArrivee, hhmm(f.end!));
      s.neige.orientation ??= f.orientation;
      _prefillMsg = 'Recherche du sommet…';
    });
    try {
      final list = await nearbySummits(f.highest);
      if (!mounted) return;
      setState(() {
        _nearby = list.take(5).toList();
        if (list.isNotEmpty && _nom.text.trim().isEmpty) {
          _applySummit(list.first);
        }
        _prefillMsg = list.isEmpty
            ? 'Aucun sommet connu près du point le plus haut'
            : null;
        if (s.sommet == null && list.isEmpty) s.sommet = f.highest;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _prefillMsg = 'Sommet non trouvé (pas de réseau ?)';
          s.sommet ??= f.highest;
        });
      }
    }
    _fetchDayWeather();
  }

  /// Sortie sans météo gardée (entrée après coup) : la météo du jour de la
  /// sortie, au sommet.
  Future<void> _fetchDayWeather() async {
    final p = s.sommet;
    if (s.meteoPrevue.isNotEmpty || p == null) return;
    setState(() => _meteoMsg = 'Recherche de la météo du jour…');
    final t = await forecastSummary(p, day: s.date);
    if (!mounted) return;
    setState(() {
      if (t != null && s.meteoPrevue.isEmpty) s.meteoPrevue = t;
      _meteoMsg = t == null
          ? 'Météo du jour introuvable (pas de réseau ?)'
          : null;
    });
  }

  void _applySummit(Summit m) {
    _nom.text = m.name;
    if (m.elevation != null) _altSommet.text = '${m.elevation}';
    if (m.massif != null) _massif.text = m.massif!;
    s.sommet = m.position;
  }

  /// Le lieu pointé sur la carte remplit le sommet, son altitude et le
  /// massif ; les autres sommets proches restent proposés.
  Future<void> _pickOnMap() async {
    // Sans trace : on pointe aussi le départ, pour l'altitude de départ,
    // le dénivelé et l'orientation.
    final withStart = s.trackFile == null;
    final r = await Navigator.push<PickedPlaces>(
      context,
      MaterialPageRoute(
        builder: (_) => PickPlaceScreen(
          initial: s.sommet,
          initialStart: withStart ? s.depart : null,
          withStart: withStart,
        ),
      ),
    );
    if (r == null || !mounted) return;
    final (:start, :summit) = r;
    setState(() {
      s.sommet = summit;
      if (withStart) s.depart = start;
      _prefillMsg = 'Recherche du sommet…';
    });
    final elev = elevations([summit, ?start]);
    List<Summit> list = const [];
    var offline = false;
    try {
      list = await nearbySummits(summit);
    } catch (_) {
      offline = true;
    }
    final alt = await elev;
    if (!mounted) return;
    setState(() {
      _nearby = list.take(5).toList();
      if (list.isNotEmpty) _applySummit(list.first);
      // Altitude du sommet : celle du sommet connu, sinon celle du terrain.
      if ((list.isEmpty || list.first.elevation == null) && alt.first != null) {
        _altSommet.text = '${alt.first}';
      }
      if (start != null) {
        final a = alt.length > 1 ? alt[1] : null;
        if (a != null) {
          _altDepart.text = '$a';
          _altChaussage.text = '$a';
          final top = _int(_altSommet);
          if (top != null && top > a) _denivele.text = '${top - a}';
        }
        s.neige.orientation =
            sortieOrientations[((bearing(summit, start) + 22.5) % 360 ~/ 45)];
      }
      _prefillMsg = offline
          ? 'Sommet non trouvé (pas de réseau ?)'
          : list.isEmpty
          ? 'Aucun sommet connu ici : lieu gardé, nom à écrire'
          : null;
    });
    _fetchDayWeather();
  }

  Future<void> _searchSummit() async {
    final q = TextEditingController(text: _nom.text);
    final m = await showDialog<Summit>(
      context: context,
      builder: (ctx) => recThemed(_SummitSearch(controller: q)),
    );
    if (m != null) setState(() => _applySummit(m));
  }

  int? _int(TextEditingController c) =>
      int.tryParse(c.text.trim().replaceAll(' ', ''));

  void _collect() {
    s
      ..participants = _participants.text
      ..nom = _nom.text
      ..massif = _massif.text
      ..heureDepart = _hDepart.text.trim().isEmpty ? null : _hDepart.text.trim()
      ..heureArrivee = _hArrivee.text.trim().isEmpty
          ? null
          : _hArrivee.text.trim()
      ..meteoCommentaire = _meteoCom.text
      ..commentaire = _commentaire.text
      ..infoDone = true;
    s.neige
      ..altitudeSommet = _int(_altSommet)
      ..denivele = _int(_denivele)
      ..altitudeDepart = _int(_altDepart)
      ..altitudeChaussage = _int(_altChaussage)
      ..avalanches = _avalanches.text;
  }

  Future<void> _addPhotos(ImageSource src) async {
    final room = 6 - s.photos.length;
    if (room <= 0) return;
    final picker = ImagePicker();
    final files = src == ImageSource.camera
        ? [?await picker.pickImage(source: ImageSource.camera)]
        : await picker.pickMultiImage(limit: room);
    if (files.isEmpty) return;
    setState(() => _busy = true);
    try {
      for (final f in files.take(room)) {
        final small = await shrinkPhoto(await f.readAsBytes());
        if (small == null) continue;
        final path = await saveSortiePhoto(
          '${s.id}_${DateTime.now().millisecondsSinceEpoch}.jpg',
          small,
        );
        s.photos.add(path);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    _collect();
    if (!s.meteoJuste && s.meteoCommentaire.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            '« Spot avait raison » est décochée : décrivez la météo rencontrée.',
          ),
        ),
      );
      return;
    }
    if (s.publish && s.sommet == null && !s.hasTrack) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Choisissez le sommet (loupe à côté du nom) pour placer la sortie sur la carte.',
          ),
        ),
      );
      return;
    }
    setState(() => _busy = true);
    await SortieStore.instance.save(s);
    String? msg;
    if (s.publish && SortieSettings.publishEnabled.value && mounted) {
      msg = await publishWithFeedback(context, s);
    }
    if (!mounted) return;
    setState(() => _busy = false);
    final messenger = ScaffoldMessenger.of(context);
    Navigator.pop(context, true);
    if (msg != null) messenger.showSnackBar(publishedSnackBar(s, msg));
  }

  @override
  Widget build(BuildContext context) {
    final fmt = DateFormat('EEEE d MMMM y', 'fr_FR');
    Widget field(
      TextEditingController c,
      String label, {
      bool number = false,
      int lines = 1,
      String? suffix,
      Widget? trailing,
    }) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: c,
        keyboardType: number
            ? TextInputType.number
            : (lines > 1 ? TextInputType.multiline : TextInputType.text),
        minLines: lines,
        maxLines: lines == 1 ? 1 : 8,
        decoration: InputDecoration(
          labelText: label,
          suffixText: suffix,
          suffixIcon: trailing,
          border: const OutlineInputBorder(),
          isDense: true,
        ),
      ),
    );
    Widget pair(Widget a, Widget b) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: a),
        const SizedBox(width: 12),
        Expanded(child: b),
      ],
    );
    Widget dropdown(
      String label,
      String? value,
      List<String> items,
      ValueChanged<String?> on,
    ) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: DropdownButtonFormField<String>(
        initialValue: value,
        isExpanded: true,
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
          isDense: true,
        ),
        items: [
          const DropdownMenuItem<String>(value: null, child: Text('—')),
          for (final i in items) DropdownMenuItem(value: i, child: Text(i)),
        ],
        onChanged: on,
      ),
    );
    Widget title(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(0, 12, 0, 8),
      child: Text(
        t,
        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
      ),
    );

    return recThemed(
      Scaffold(
        appBar: AppBar(
          title: const RecTitle('Ma sortie'),
          actions: [
            TextButton(
              onPressed: _busy ? null : _save,
              child: const Text('Enregistrer'),
            ),
          ],
        ),
        body: AbsorbPointer(
          absorbing: _busy,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
            children: [
              if (_busy) const LinearProgressIndicator(),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.event),
                title: Text(fmt.format(s.date)),
                subtitle: const Text('Date de la sortie'),
                trailing: const Icon(Icons.edit),
                onTap: () async {
                  final d = await showDatePicker(
                    context: context,
                    initialDate: s.date,
                    firstDate: DateTime(2000),
                    lastDate: DateTime.now().add(const Duration(days: 1)),
                    builder: (_, child) => recThemed(child!),
                  );
                  if (d != null) {
                    setState(
                      () => s.date = DateTime(
                        d.year,
                        d.month,
                        d.day,
                        s.date.hour,
                        s.date.minute,
                      ),
                    );
                  }
                },
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: s.anonymous,
                title: const Text('Rester anonyme'),
                subtitle: const Text('Les participants ne sont pas publiés'),
                onChanged: (v) => setState(() => s.anonymous = v ?? false),
              ),
              if (!s.anonymous)
                field(_participants, 'Participants (facultatif)'),
              // Sortie sans trace : proposer de pointer départ et sommet.
              if (s.trackFile == null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: recRed),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    icon: const Icon(Icons.add_location_alt_outlined),
                    label: Text(
                      s.depart == null && s.sommet == null
                          ? 'Pointer le départ et le sommet sur la carte'
                          : 'Modifier le départ et le sommet',
                    ),
                    onPressed: _pickOnMap,
                  ),
                ),
              field(
                _nom,
                'Nom de la sortie (souvent le sommet)',
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Pointer le lieu sur la carte',
                      icon: const Icon(Icons.add_location_alt_outlined),
                      onPressed: _pickOnMap,
                    ),
                    IconButton(
                      tooltip: 'Chercher un sommet',
                      icon: const Icon(Icons.search),
                      onPressed: _searchSummit,
                    ),
                  ],
                ),
              ),
              if (_prefillMsg != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    _prefillMsg!,
                    style: const TextStyle(
                      color: Colors.white60,
                      fontSize: 12.5,
                    ),
                  ),
                ),
              if (_nearby.length > 1)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final m in _nearby)
                        ActionChip(
                          label: Text(
                            m.elevation == null
                                ? m.name
                                : '${m.name} ${m.elevation} m',
                          ),
                          onPressed: () => setState(() => _applySummit(m)),
                        ),
                    ],
                  ),
                ),
              pair(
                field(
                  _altSommet,
                  'Altitude du sommet',
                  number: true,
                  suffix: 'm',
                ),
                field(_massif, 'Massif'),
              ),
              pair(
                field(_denivele, 'Dénivelé', number: true, suffix: 'm'),
                dropdown(
                  'Orientation',
                  s.neige.orientation,
                  sortieOrientations,
                  (v) => s.neige.orientation = v,
                ),
              ),
              pair(
                dropdown(
                  'Difficulté montée',
                  s.neige.diffMontee,
                  sortieDifficultes,
                  (v) => s.neige.diffMontee = v,
                ),
                dropdown(
                  'Difficulté descente',
                  s.neige.diffDescente,
                  sortieDifficultes,
                  (v) => s.neige.diffDescente = v,
                ),
              ),
              pair(
                field(
                  _altDepart,
                  'Altitude de départ',
                  number: true,
                  suffix: 'm',
                ),
                field(
                  _altChaussage,
                  'Altitude de chaussage',
                  number: true,
                  suffix: 'm',
                ),
              ),
              pair(
                field(_hDepart, 'Heure de départ'),
                field(_hArrivee, 'Heure d\'arrivée'),
              ),
              title('Météo'),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: s.meteoJuste,
                title: const Text('Spot avait raison'),
                subtitle: Text(
                  s.meteoJuste
                      ? 'La météo prévue par Spot est gardée. Notez dessous '
                            'ce qui a été différent.'
                      : 'Décrivez la météo rencontrée.',
                ),
                onChanged: (v) => setState(() => s.meteoJuste = v ?? false),
              ),
              // La prévision de Spot ne s'affiche que si elle était juste.
              if (s.meteoJuste && s.meteoPrevue.isNotEmpty)
                MeteoDuJour(s.meteoPrevue, juste: true)
              else if (s.meteoJuste && _meteoMsg != null)
                Text(_meteoMsg!, style: const TextStyle(color: Colors.white60)),
              field(
                _meteoCom,
                s.meteoJuste
                    ? 'Ce qui a été différent (facultatif)'
                    : 'Météo rencontrée (obligatoire)',
                lines: 2,
              ),
              title('Conditions de neige'),
              for (final b in s.neige.neige) _snowRow(b),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  icon: const Icon(Icons.add),
                  label: const Text('Ajouter une tranche d\'altitude'),
                  onPressed: () =>
                      setState(() => s.neige.neige.add(SnowBand())),
                ),
              ),
              const SizedBox(height: 8),
              field(_avalanches, 'Avalanches observées', lines: 2),
              field(_commentaire, 'Commentaire personnel', lines: 3),
              title('Photos (${s.photos.length} sur 6)'),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final p in s.photos)
                    _PhotoThumb(
                      path: p,
                      onDelete: () async {
                        await deleteSortiePhoto(p);
                        setState(() => s.photos.remove(p));
                      },
                    ),
                  if (s.photos.length < 6) ...[
                    _addTile(
                      Icons.photo_library_outlined,
                      'Galerie',
                      () => _addPhotos(ImageSource.gallery),
                    ),
                    _addTile(
                      Icons.photo_camera_outlined,
                      'Photo',
                      () => _addPhotos(ImageSource.camera),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 16),
              if (SortieSettings.publishEnabled.value)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: s.publish,
                  title: const Text('Publier sur Spot'),
                  subtitle: Text(
                    s.isOnline
                        ? 'En ligne jusqu\'au ${DateFormat('d MMMM', 'fr_FR').format(s.publishedAt!.add(const Duration(days: 7)))}'
                        : 'Visible par tous pendant 7 jours, de façon anonyme',
                  ),
                  onChanged: (v) => setState(() => s.publish = v),
                ),
              if (SortieSettings.publishEnabled.value) const PublishNotice(),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: _busy ? null : _save,
                child: const Text('Enregistrer'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _addTile(IconData i, String label, VoidCallback onTap) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(8),
    child: Container(
      width: 84,
      height: 84,
      decoration: BoxDecoration(
        border: Border.all(color: Colors.white24),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(i),
          Text(label, style: const TextStyle(fontSize: 12)),
        ],
      ),
    ),
  );

  /// Type de neige avec son logo, puis altitudes et épaisseur dessous.
  // Clé par tranche : quand une ligne au-dessus apparaît ou disparaît (carte
  // de la météo de Spot), chaque champ garde sa propre tranche.
  Widget _snowRow(SnowBand b) => Padding(
    key: ObjectKey(b),
    padding: const EdgeInsets.only(bottom: 16),
    child: Column(
      children: [
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: b.type,
                isExpanded: true,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                items: [
                  for (final t in sortieNeiges)
                    DropdownMenuItem(
                      value: t,
                      child: Row(
                        children: [
                          SnowLogo(t),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(t, overflow: TextOverflow.ellipsis),
                          ),
                        ],
                      ),
                    ),
                ],
                onChanged: (v) => setState(() => b.type = v ?? b.type),
              ),
            ),
            IconButton(
              tooltip: 'Retirer',
              icon: const Icon(Icons.close),
              onPressed: () => setState(() => s.neige.neige.remove(b)),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              flex: 3,
              child: TextFormField(
                initialValue: b.altitudes,
                decoration: const InputDecoration(
                  labelText: 'Altitudes',
                  hintText: '1800-2400 m',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                onChanged: (v) => b.altitudes = v,
              ),
            ),
            if (sortiePoudres.contains(b.type)) ...[
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: TextFormField(
                  initialValue: b.epaisseur?.toString() ?? '',
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'cm',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: (v) => b.epaisseur = int.tryParse(v.trim()),
                ),
              ),
            ],
            // Aligné sur le menu : largeur du bouton « Retirer ».
            const SizedBox(width: 48),
          ],
        ),
      ],
    ),
  );
}

/// Ce que l'on dit à l'utilisateur avant de publier.
class PublishNotice extends StatelessWidget {
  const PublishNotice({super.key});

  @override
  Widget build(BuildContext context) => const Text(
    'Spot diffuse les sorties de façon anonyme : aucun compte, aucun nom '
    'sauf celui des participants si vous le remplissez. La sortie, sa trace '
    'et ses photos sont effacées du serveur au bout de 7 jours ; Spot ne '
    'garde aucune donnée au-delà. Les photos partent réduites, sans leur '
    'position GPS. Toute personne qui reçoit le lien de la sortie peut la '
    'voir. Textes et photos publiés sous licence CC BY-SA 4.0.',
    style: TextStyle(color: Colors.white60, fontSize: 12.5, height: 1.35),
  );
}

/// Publie [s] avec un petit écran d'attente. Renvoie le message à afficher.
Future<String> publishWithFeedback(BuildContext context, Sortie s) async {
  final step = ValueNotifier<String>('Publication…');
  var open = true;
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => recThemed(
      AlertDialog(
        content: Row(
          children: [
            const CircularProgressIndicator(),
            const SizedBox(width: 20),
            Expanded(
              child: ValueListenableBuilder(
                valueListenable: step,
                builder: (_, v, _) => Text(v),
              ),
            ),
          ],
        ),
      ),
    ),
  ).whenComplete(() => open = false);
  try {
    await publishSortie(
      s,
      track: await sortieTrack(s),
      readPhoto: readSortiePhoto,
      progress: (t) => step.value = t,
    );
    await SortieStore.instance.save(s);
    return 'Sortie publiée sur Spot pour 7 jours.';
  } catch (e) {
    return 'Publication impossible pour l\'instant ($e). '
        'Réessayez depuis Mes sorties.';
  } finally {
    if (open && context.mounted) {
      Navigator.of(context, rootNavigator: true).pop();
    }
  }
}

class _PhotoThumb extends StatelessWidget {
  const _PhotoThumb({required this.path, required this.onDelete});
  final String path;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: FutureBuilder<Uint8List?>(
          future: readSortiePhoto(path),
          builder: (_, snap) => snap.data == null
              ? Container(width: 84, height: 84, color: Colors.white10)
              : Image.memory(
                  snap.data!,
                  width: 84,
                  height: 84,
                  fit: BoxFit.cover,
                ),
        ),
      ),
      Positioned(
        right: 0,
        top: 0,
        child: GestureDetector(
          onTap: onDelete,
          child: Container(
            decoration: const BoxDecoration(
              color: Colors.white60,
              shape: BoxShape.circle,
            ),
            padding: const EdgeInsets.all(2),
            child: const Icon(Icons.close, size: 16, color: Colors.white),
          ),
        ),
      ),
    ],
  );
}

class _SummitSearch extends StatefulWidget {
  const _SummitSearch({required this.controller});
  final TextEditingController controller;

  @override
  State<_SummitSearch> createState() => _SummitSearchState();
}

class _SummitSearchState extends State<_SummitSearch> {
  List<Summit> _res = const [];
  String? _msg;
  bool _loading = false;

  Future<void> _go() async {
    final q = widget.controller.text.trim();
    if (q.length < 2) return;
    setState(() => _loading = true);
    try {
      final r = await searchSummits(q);
      setState(() {
        _res = r;
        _msg = r.isEmpty ? 'Aucun sommet trouvé' : null;
      });
    } catch (e) {
      setState(() => _msg = 'Recherche impossible : $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Chercher un sommet'),
    content: SizedBox(
      width: 400,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: widget.controller,
            autofocus: true,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _go(),
            decoration: InputDecoration(
              hintText: 'Nom du sommet',
              suffixIcon: IconButton(
                icon: const Icon(Icons.search),
                onPressed: _go,
              ),
            ),
          ),
          if (_loading)
            const Padding(
              padding: EdgeInsets.all(12),
              child: CircularProgressIndicator(),
            ),
          if (_msg != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(_msg!),
            ),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final m in _res)
                  ListTile(
                    dense: true,
                    title: Text(m.name),
                    subtitle: Text(
                      [
                        if (m.elevation != null) '${m.elevation} m',
                        ?m.massif,
                      ].join(' · '),
                    ),
                    onTap: () => Navigator.pop(context, m),
                  ),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text(
              'Sommets : camptocamp.org',
              style: TextStyle(fontSize: 11, color: Colors.white60),
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Fermer'),
      ),
    ],
  );
}

// ------------------------------------------------------------- Mes sorties

/// « Mes sorties » : tableau des sorties gardées, avec affichage sur la carte.
/// Renvoie la trace à montrer sur la carte (ou le sommet seul).
class MesSortiesScreen extends StatefulWidget {
  const MesSortiesScreen({super.key});

  @override
  State<MesSortiesScreen> createState() => _MesSortiesScreenState();
}

class _MesSortiesScreenState extends State<MesSortiesScreen> {
  final store = SortieStore.instance;

  /// Le tableau a les colonnes de la neige : seulement ces sorties.
  List<Sortie> get _sorties => store.of(Sortie.modeNeige);

  /// Sorties cochées (actions groupées en haut du tableau).
  final _sel = <String>{};

  @override
  void initState() {
    super.initState();
    store.load();
  }

  Future<void> _showOnMap(Sortie s) async {
    final pts = await sortieTrack(s);
    if (!mounted) return;
    if (pts.isEmpty && s.sommet == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Ni trace ni sommet à montrer.')),
      );
      return;
    }
    final shown = pts.isNotEmpty ? pts : [TrackPoint(s.sommet!, s.date)];
    shownSorties.value = {...shownSorties.value, s.id: shown};
    Navigator.pop(context, shown);
  }

  /// Supprime une sortie : fiche, photos, trace, et publication.
  Future<void> _deleteOne(Sortie s) async {
    if (s.isOnline) {
      try {
        await unpublishSortie(s);
      } catch (_) {}
    }
    // « Mes traces » n'existe plus : la trace part avec la sortie.
    if (s.trackFile != null) {
      for (final t in await listTracks()) {
        if (t.name == s.trackFile) await t.delete();
      }
    }
    shownSorties.value = {...shownSorties.value}..remove(s.id);
    await store.remove(s);
  }

  void _snack(String m) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
    }
  }

  /// Actions sur les sorties cochées.
  Future<void> _bulk(String a) async {
    final list = [
      for (final s in _sorties)
        if (_sel.contains(s.id)) s,
    ];
    if (list.isEmpty) return;
    switch (a) {
      case 'afficher':
        final all = <TrackPoint>[];
        final add = <String, List<TrackPoint>>{};
        for (final s in list) {
          final pts = await sortieTrack(s);
          final shown = pts.isNotEmpty
              ? pts
              : s.sommet != null
              ? [TrackPoint(s.sommet!, s.date)]
              : const <TrackPoint>[];
          if (shown.isEmpty) continue;
          add[s.id] = shown;
          all.addAll(shown);
        }
        if (!mounted) return;
        if (add.isEmpty) return _snack('Ni trace ni sommet à montrer.');
        shownSorties.value = {...shownSorties.value, ...add};
        Navigator.pop(context, all);
        return;
      case 'masquer':
        shownSorties.value = {
          for (final e in shownSorties.value.entries)
            if (!_sel.contains(e.key)) e.key: e.value,
        };
        _snack('${list.length} sortie(s) retirée(s) de la carte.');
      case 'publier':
        var n = 0;
        for (final s in list.where((s) => !s.isOnline)) {
          s.publish = true;
          await publishWithFeedback(context, s);
          if (s.isOnline) n++;
          if (!mounted) return;
        }
        _snack('$n sortie(s) publiée(s) sur Spot pour 7 jours.');
      case 'retirer':
        var n = 0;
        for (final s in list.where((s) => s.isOnline)) {
          try {
            await unpublishSortie(s);
            s.publish = false;
            await store.save(s);
            n++;
          } catch (_) {}
        }
        _snack('$n sortie(s) retirée(s) de Spot.');
      case 'supprimer':
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => recThemed(
            AlertDialog(
              title: Text('Supprimer ${list.length} sortie(s) ?'),
              content: const Text(
                'Les fiches, photos et traces sont effacées de ce téléphone, '
                'et les publications sur Spot sont retirées.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Annuler'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('Supprimer'),
                ),
              ],
            ),
          ),
        );
        if (ok != true) return;
        for (final s in list) {
          await _deleteOne(s);
        }
    }
    _sel.clear();
    if (mounted) setState(() {});
  }

  Future<void> _edit(Sortie s) async {
    await Navigator.push(
      context,
      MaterialPageRoute<bool>(builder: (_) => SortieFormScreen(sortie: s)),
    );
    if (mounted) setState(() {});
  }

  Future<void> _menu(Sortie s, String action) async {
    switch (action) {
      case 'partager':
        await shareSortieLink(s.publishedId!, s.title);
      case 'publier':
        s.publish = true;
        final msg = await publishWithFeedback(context, s);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(publishedSnackBar(s, msg));
        }
      case 'retirer':
        try {
          await unpublishSortie(s);
          s.publish = false;
          await store.save(s);
        } catch (e) {
          if (mounted) {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(SnackBar(content: Text('Retrait impossible : $e')));
          }
        }
      case 'supprimer':
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => recThemed(
            AlertDialog(
              title: const Text('Supprimer cette sortie ?'),
              content: Text(
                'La fiche, ses photos${s.hasTrack ? ' et sa trace' : ''} '
                'sont effacées de ce téléphone. '
                '${s.isOnline ? 'La publication sur Spot est retirée aussi.' : ''}',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Annuler'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('Supprimer'),
                ),
              ],
            ),
          ),
        );
        if (ok != true) return;
        await _deleteOne(s);
      case 'modifier':
        await _edit(s);
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final fmt = DateFormat('d MMM y', 'fr_FR');
    return recThemed(
      Scaffold(
        appBar: AppBar(
          title: const RecTitle('Mes sorties'),
          // Sorties cochées : les actions groupées.
          bottom: _sel.isEmpty
              ? null
              : PreferredSize(
                  preferredSize: const Size.fromHeight(52),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                    child: Row(
                      children: [
                        Text(
                          '${_sel.length} cochée(s)',
                          style: const TextStyle(color: Colors.white70),
                        ),
                        const SizedBox(width: 10),
                        for (final (a, label, icon) in const [
                          ('afficher', 'Afficher sur la carte', Icons.map),
                          (
                            'masquer',
                            'Ne pas afficher',
                            Icons.visibility_off_outlined,
                          ),
                          ('publier', 'Publier sur Spot', Icons.public),
                          (
                            'retirer',
                            'Ne plus publier',
                            Icons.public_off_outlined,
                          ),
                          ('supprimer', 'Supprimer', Icons.delete_outline),
                        ])
                          if (a != 'publier' ||
                              SortieSettings.publishEnabled.value)
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: ActionChip(
                                avatar: Icon(icon, size: 18),
                                label: Text(label),
                                onPressed: () => _bulk(a),
                              ),
                            ),
                      ],
                    ),
                  ),
                ),
          actions: [
            IconButton(
              tooltip: 'Affichage de la trace',
              icon: const Icon(Icons.palette_outlined),
              onPressed: () => showTraceStyleSheet(context),
            ),
          ],
        ),
        body: ListenableBuilder(
          listenable: store,
          builder: (_, _) {
            if (_sorties.isEmpty) {
              return const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'Aucune sortie pour l\'instant.\nTouchez « Ma sortie » sur la carte (bouton rouge, menu ouvert) pour en enregistrer une.',
                    textAlign: TextAlign.center,
                  ),
                ),
              );
            }
            return SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SingleChildScrollView(
                child: DataTable(
                  showCheckboxColumn: true,
                  columnSpacing: 18,
                  columns: const [
                    // Menu ⋮ en premier : visible sans faire défiler.
                    DataColumn(label: Text('')),
                    DataColumn(label: Text('Date')),
                    DataColumn(label: Text('Sortie')),
                    DataColumn(label: Text('Alt.'), numeric: true),
                    DataColumn(label: Text('D+'), numeric: true),
                    DataColumn(label: Text('Or.')),
                    DataColumn(label: Text('Cot.')),
                  ],
                  rows: [
                    for (final s in _sorties)
                      DataRow(
                        selected: _sel.contains(s.id),
                        onSelectChanged: (v) => setState(
                          () => v == true ? _sel.add(s.id) : _sel.remove(s.id),
                        ),
                        cells: [
                          DataCell(
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                PopupMenuButton<String>(
                                  onSelected: (a) => _menu(s, a),
                                  itemBuilder: (_) => [
                                    const PopupMenuItem(
                                      value: 'modifier',
                                      child: Text('Compléter la fiche'),
                                    ),
                                    if (!s.isOnline &&
                                        SortieSettings.publishEnabled.value)
                                      const PopupMenuItem(
                                        value: 'publier',
                                        child: Text(
                                          'Publier sur Spot (7 jours)',
                                        ),
                                      ),
                                    if (s.isOnline)
                                      const PopupMenuItem(
                                        value: 'partager',
                                        child: Text('Envoyer le lien'),
                                      ),
                                    if (s.isOnline)
                                      const PopupMenuItem(
                                        value: 'retirer',
                                        child: Text('Retirer de Spot'),
                                      ),
                                    const PopupMenuItem(
                                      value: 'supprimer',
                                      child: Text('Supprimer'),
                                    ),
                                  ],
                                ),
                                IconButton(
                                  tooltip: 'Voir sur la carte',
                                  icon: const Icon(Icons.map_outlined),
                                  onPressed: () => _showOnMap(s),
                                ),
                              ],
                            ),
                          ),
                          DataCell(Text(fmt.format(s.date))),
                          DataCell(
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (s.isOnline)
                                  const Padding(
                                    padding: EdgeInsets.only(right: 4),
                                    child: Icon(
                                      Icons.public,
                                      size: 16,
                                      color: Colors.green,
                                    ),
                                  ),
                                if (s.needsInfo)
                                  const Padding(
                                    padding: EdgeInsets.only(right: 4),
                                    child: Icon(
                                      Icons.edit_note,
                                      size: 18,
                                      color: recRed,
                                    ),
                                  ),
                                Text(s.title),
                              ],
                            ),
                            onTap: () => _edit(s),
                          ),
                          DataCell(
                            Text(s.neige.altitudeSommet?.toString() ?? ''),
                          ),
                          DataCell(Text(s.neige.denivele?.toString() ?? '')),
                          DataCell(Text(s.neige.orientation ?? '')),
                          DataCell(
                            Text(
                              [
                                s.neige.diffMontee,
                                s.neige.diffDescente,
                              ].whereType<String>().join(' / '),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

// --------------------------------------------------- Sorties publiées (flux)

/// Fiche d'une sortie publiée par un utilisateur de Spot.
class PublishedSortieSheet extends StatefulWidget {
  const PublishedSortieSheet({
    super.key,
    required this.sortie,
    required this.onShowTrack,
  });
  final PublishedSortie sortie;
  final void Function(List<LatLng>) onShowTrack;

  @override
  State<PublishedSortieSheet> createState() => _PublishedSortieSheetState();
}

class _PublishedSortieSheetState extends State<PublishedSortieSheet> {
  late PublishedSortie _s = widget.sortie;
  List<TrackPoint> _track = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    fetchPublishedSortie(_s.id).then(
      (r) {
        if (!mounted) return;
        setState(() {
          _s = r.$1;
          _track = r.$2;
          _loading = false;
        });
      },
      onError: (_) {
        if (mounted) setState(() => _loading = false);
      },
    );
  }

  Future<void> _report() async {
    final motif = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => recThemed(
        AlertDialog(
          title: const Text('Signaler cette sortie'),
          content: TextField(
            controller: motif,
            maxLines: 3,
            decoration: const InputDecoration(
              hintText: 'Pourquoi ? (facultatif)',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Annuler'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Signaler'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    try {
      await reportSortie(_s.id, motif.text.trim());
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Merci, la sortie est signalée.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Signalement impossible : $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    final fmt = DateFormat('EEEE d MMMM', 'fr_FR');
    const grey = TextStyle(color: Colors.white60, fontSize: 12.5);
    final facts = [
      if (s.s('altitude_sommet') != null) '${s.s('altitude_sommet')} m',
      if (s.s('massif') != null) s.s('massif')!,
      if (s.s('denivele') != null) 'D+ ${s.s('denivele')} m',
      if (s.s('orientation') != null) s.s('orientation')!,
      if (s.s('diff_montee') != null || s.s('diff_descente') != null)
        'Cot. ${s.s('diff_montee') ?? '?'} / ${s.s('diff_descente') ?? '?'}',
    ];
    final neige = (s.data['neige'] as List? ?? const [])
        .whereType<Map>()
        .map((m) => SnowBand.fromJson(m.cast<String, dynamic>()))
        .toList();
    Widget titled(String t, List<Widget> children) => Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            t,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
          ),
          const SizedBox(height: 2),
          ...children,
        ],
      ),
    );
    Widget section(String t, String? v) =>
        v == null ? const SizedBox.shrink() : titled(t, [Text(v)]);
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.6,
      maxChildSize: 0.95,
      builder: (ctx, scroll) => ListView(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          Row(
            children: [
              const RecIcon(size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  s.nom,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '${fmt.format(s.date)} · ${s.s('participants') ?? 'Anonyme'} · Sorties Spot',
            style: grey,
          ),
          if (facts.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(facts.join(' · ')),
            ),
          if (_loading)
            const Padding(
              padding: EdgeInsets.all(12),
              child: LinearProgressIndicator(),
            ),
          section(
            'Horaires',
            s.s('heure_depart') == null
                ? null
                : '${s.s('heure_depart')} → ${s.s('heure_arrivee') ?? '?'}'
                      '${s.s('altitude_depart') != null ? ' · départ ${s.s('altitude_depart')} m' : ''}'
                      '${s.s('altitude_chaussage') != null ? ' · chaussage ${s.s('altitude_chaussage')} m' : ''}',
          ),
          // Météo du jour : pictogramme, températures, vent, neige, seulement
          // si Spot avait raison (sinon, le commentaire décrit la météo).
          if (s.s('meteo_prevue') case final m?
              when s.data['meteo_juste'] == true)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: MeteoDuJour(m, juste: s.data['meteo_juste'] == true),
            )
          else if (s.data['meteo_juste'] == true)
            section('Météo', 'Spot avait raison.'),
          section('Commentaire sur la météo', s.s('meteo_commentaire')),
          if (neige.isNotEmpty)
            titled('Neige', [
              for (final b in neige)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    children: [
                      SnowLogo(b.type),
                      const SizedBox(width: 8),
                      Expanded(child: Text(b.toString())),
                    ],
                  ),
                ),
            ]),
          section('Avalanches observées', s.s('avalanches')),
          section('Commentaire', s.s('commentaire')),
          if (s.photos > 0) ...[
            const SizedBox(height: 12),
            SizedBox(
              height: 150,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (var i = 0; i < s.photos; i++)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: GestureDetector(
                          onTap: () => showDialog<void>(
                            context: context,
                            builder: (_) => Dialog(
                              child: InteractiveViewer(
                                child: Image.network(s.photoUri(i).toString()),
                              ),
                            ),
                          ),
                          child: Image.network(
                            s.photoUri(i).toString(),
                            height: 150,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => Container(
                              width: 150,
                              color: Colors.white10,
                              child: const Icon(Icons.broken_image),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            children: [
              if (_track.length > 1)
                FilledButton.tonalIcon(
                  icon: const Icon(Icons.route, size: 18),
                  label: const Text('Voir la trace'),
                  onPressed: () =>
                      widget.onShowTrack([for (final p in _track) p.position]),
                ),
              TextButton.icon(
                icon: const Icon(Icons.share, size: 18),
                label: const Text('Envoyer le lien'),
                onPressed: () => shareSortieLink(s.id, s.nom),
              ),
              TextButton.icon(
                icon: const Icon(Icons.flag_outlined, size: 18),
                label: const Text('Signaler'),
                onPressed: _report,
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Text(
            'Publiée anonymement par un utilisateur de Spot, effacée au bout de 7 jours. '
            'Licence CC BY-SA 4.0.',
            style: grey,
          ),
        ],
      ),
    );
  }
}

/// Nouvelle sortie liée à une trace (ou sans trace).
Sortie newSortie({String? trackFile, DateTime? date, LatLng? start}) => Sortie(
  id: newSortieId(),
  date: date ?? DateTime.now(),
  trackFile: trackFile,
  createdAt: DateTime.now(),
)..anonymous = SortieSettings.anonymous.value;

import 'package:flutter/foundation.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../layers.dart';
import '../map_download.dart' show fallbackBase, maxQuickTiles;
import '../menu/choice_sheet.dart';
import '../menu/menu_theme.dart';
import '../offline.dart';
import '../spot_brand.dart';
import 'trip_frame.dart';
import 'trip_prep.dart';

/// Les fenêtres de « Préparer sa sortie » : contenu, avancement, zones.

Future<T?> _sheet<T>(
  BuildContext context,
  Widget Function(BuildContext ctx) child,
) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: true,
  barrierColor: Colors.black12,
  backgroundColor: Colors.black,
  constraints: const BoxConstraints(maxWidth: 460),
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
  ),
  builder: (ctx) => Theme(
    data: menuTheme(),
    child: Material(
      type: MaterialType.transparency,
      child: DefaultTextStyle.merge(
        style: const TextStyle(color: Colors.white, fontSize: 14.5),
        child: SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(ctx).height * 0.86,
            ),
            child: child(ctx),
          ),
        ),
      ),
    ),
  ),
);

/// Titre, partie qui défile, boutons toujours visibles.
class _Body extends StatelessWidget {
  const _Body({
    required this.title,
    required this.children,
    required this.actions,
  });
  final String title;
  final List<Widget> children;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 6, 6, 0),
        child: Row(
          children: [
            Expanded(child: PanelTitle(title)),
            IconButton(
              tooltip: 'Fermer',
              onPressed: () => Navigator.pop(context),
              icon: const Icon(Icons.close, color: Colors.white),
            ),
          ],
        ),
      ),
      Flexible(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, a) in actions.indexed) ...[
              if (i > 0) const SizedBox(height: 8),
              a,
            ],
          ],
        ),
      ),
    ],
  );
}

/// Choix du contenu de la zone [bounds]. Rend la zone à télécharger, ou null
/// pour revenir au cadre. [name] peut arriver après l'ouverture.
Future<OfflineZone?> showTripContent(
  BuildContext context, {
  required LatLngBounds bounds,
  required ValueListenable<String> name,
  required LatLng point,
  required BaseLayer base,
  required List<TripPart> parts,
}) => _sheet(
  context,
  (_) => _Content(
    bounds: bounds,
    name: name,
    point: point,
    base: base,
    parts: parts,
  ),
);

class _Content extends StatefulWidget {
  const _Content({
    required this.bounds,
    required this.name,
    required this.point,
    required this.base,
    required this.parts,
  });
  final LatLngBounds bounds;
  final ValueListenable<String> name;
  final LatLng point;
  final BaseLayer base;
  final List<TripPart> parts;

  @override
  State<_Content> createState() => _ContentState();
}

class _ContentState extends State<_Content> {
  late final _on = {...widget.parts};
  int _level = 16;
  late final bool _allowed = offlineBaseSources.any(
    (s) => s.id == widget.base.id,
  );
  late String _base = _allowed
      ? widget.base.id
      : fallbackBase(widget.bounds.center);

  LatLngBounds get _b => widget.bounds;
  OfflineSource get _map => offlineBaseSources.firstWhere((s) => s.id == _base);

  List<OfflineSource> get _mapOn => [if (_on.contains(TripPart.carte)) _map];
  List<OfflineSource> get _slopesOn => [
    if (_on.contains(TripPart.pente)) ...tripSlopes(_b),
  ];

  int _count(int level) => tripCount(_b, level, [..._mapOn, ..._slopesOn]);
  String _bytes(int level, List<OfflineSource> s) =>
      formatTripBytes(estimateBytes(_b, tripMinZoom, level, s));

  @override
  void initState() {
    super.initState();
    // Le niveau le plus détaillé permis, « Détaillé » au plus.
    while (_level > tripLevels.first.$1 && _count(_level) > maxQuickTiles) {
      _level -= 2;
    }
  }

  void _start() {
    final sources = [..._mapOn, ..._slopesOn];
    Navigator.pop(
      context,
      OfflineZone(
        name: widget.name.value,
        bounds: _b,
        minZoom: tripMinZoom,
        maxZoom: _level,
        sources: [for (final s in sources) s.id],
        date: DateTime.now(),
        point: widget.point,
        content: [for (final p in _on) p.name],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: widget.name,
    builder: (context, name, _) {
      final n = _count(_level);
      final tooBig = n > maxQuickTiles;
      final size = _bytes(_level, [..._mapOn, ..._slopesOn]);
      return _Body(
        title: '$name, ${tripSize(_b)}',
        actions: [
          TripAction(
            label: tooBig
                ? 'Zone trop grande'
                : 'Télécharger $size, ${tripDuration(n)}',
            onTap: tooBig || _on.isEmpty ? null : _start,
          ),
          TripAction(
            label: 'Changer la zone',
            second: true,
            onTap: () => Navigator.pop(context),
          ),
        ],
        children: [
          for (final p in widget.parts) ...[
            const Divider(height: 1, color: Colors.white24),
            _row(p, name),
            if (p == TripPart.carte && _on.contains(p)) _mapChoices(),
          ],
        ],
      );
    },
  );

  Widget _row(TripPart p, String name) {
    final on = _on.contains(p);
    final (title, detail) = switch (p) {
      TripPart.carte => (
        p.label,
        _allowed
            ? 'À afficher sans réseau'
            : '${widget.base.name} n\'est pas téléchargeable',
      ),
      TripPart.pente => (p.label, 'Couleurs IGN et swisstopo'),
      TripPart.meteo => (
        name == tripDefaultName ? 'Météo du lieu' : 'Météo : $name',
        'Météogramme, modèle actuel',
      ),
      TripPart.avalanche => (p.label, 'Massifs de la zone'),
      TripPart.refuges => (p.label, 'Fiches et téléphones'),
    };
    final weight = switch (p) {
      TripPart.carte => _bytes(_level, _mapOn),
      TripPart.pente => _bytes(_level, _slopesOn),
      _ => '< 1 Mo',
    };
    return MergeSemantics(
      child: InkWell(
        onTap: () => setState(() => on ? _on.remove(p) : _on.add(p)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Row(
            children: [
              Checkbox(
                value: on,
                onChanged: (_) =>
                    setState(() => on ? _on.remove(p) : _on.add(p)),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 15),
                    ),
                    Text(
                      detail,
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: Colors.white70,
                      ),
                    ),
                  ],
                ),
              ),
              if (on) Text(weight, style: const TextStyle(fontSize: 13.5)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _mapChoices() => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownButton<String>(
          value: _base,
          isExpanded: true,
          dropdownColor: const Color(0xFF222222),
          style: DefaultTextStyle.of(context).style,
          items: [
            for (final s in offlineBaseSources)
              DropdownMenuItem(
                value: s.id,
                child: Text(s.name, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (v) => setState(() => _base = v ?? _base),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            for (final (i, (zoom, label)) in tripLevels.indexed) ...[
              if (i > 0) const SizedBox(width: 6),
              Expanded(
                child: _LevelButton(
                  label: label,
                  detail: _count(zoom) > maxQuickTiles
                      ? 'trop grand'
                      : _bytes(zoom, _mapOn),
                  selected: zoom == _level,
                  onTap: _count(zoom) > maxQuickTiles
                      ? null
                      : () => setState(() => _level = zoom),
                ),
              ),
            ],
          ],
        ),
      ],
    ),
  );
}

class _LevelButton extends StatelessWidget {
  const _LevelButton({
    required this.label,
    required this.detail,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final String detail;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? Colors.black : Colors.white;
    return Semantics(
      button: true,
      selected: selected,
      child: Opacity(
        opacity: onTap == null ? 0.45 : 1,
        child: Material(
          color: selected ? spotYellow : Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: selected ? spotYellow : Colors.white54),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
              child: Column(
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      label,
                      style: TextStyle(
                        color: color,
                        fontSize: 13.5,
                        fontWeight: selected ? FontWeight.bold : null,
                      ),
                    ),
                  ),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      detail,
                      style: TextStyle(color: color, fontSize: 12),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Taille arrondie, comme « 51 Mo ».
String formatTripBytes(int b) {
  final mo = b / 1024 / 1024;
  return mo < 1 ? '< 1 Mo' : '${mo.round()} Mo';
}

/// Avancement du téléchargement ; se ferme à la fin.
Future<void> showTripProgress(BuildContext context, TripPrep prep) =>
    _sheet<void>(context, (_) => _Progress(prep));

class _Progress extends StatefulWidget {
  const _Progress(this.prep);
  final TripPrep prep;

  @override
  State<_Progress> createState() => _ProgressState();
}

class _ProgressState extends State<_Progress> {
  TripPrep get prep => widget.prep;
  bool _closed = false;

  @override
  void initState() {
    super.initState();
    prep.addListener(_changed);
  }

  @override
  void dispose() {
    prep.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (!mounted || _closed) return;
    if (prep.running) return setState(() {});
    _closed = true;
    if (ModalRoute.of(context) case final r? when r.isActive) {
      Navigator.of(context).removeRoute(r);
    }
  }

  @override
  Widget build(BuildContext context) => _Body(
    title: 'Téléchargement de ${prep.current?.name ?? 'la zone'}',
    actions: [
      TripAction(
        label: 'Continuer sur la carte',
        onTap: () => Navigator.pop(context),
      ),
      TripAction(label: 'Arrêter', second: true, onTap: prep.cancel),
    ],
    children: [
      const SizedBox(height: 4),
      LinearProgressIndicator(
        value: prep.percent / 100,
        minHeight: 8,
        borderRadius: BorderRadius.circular(4),
        color: spotYellow,
      ),
      const SizedBox(height: 12),
      Text(
        prep.cancelled
            ? 'Arrêt en cours…'
            : '${prep.percent} %, encore ${prep.remaining}. Garder Spot '
                  'ouvert jusqu\'à la fin.',
      ),
    ],
  );
}

/// Zones prêtes. [onShow] : la montre sur la carte ; [onNew] : en préparer une
/// autre ; [onUpdate] : recharger la météo, le bulletin et ce qui manque.
Future<void> showTripZones(
  BuildContext context,
  TripPrep prep, {
  required ValueChanged<OfflineZone> onShow,
  required ValueChanged<OfflineZone> onUpdate,
  required VoidCallback onNew,
}) => _sheet<void>(
  context,
  (ctx) => ListenableBuilder(
    listenable: prep,
    builder: (ctx, _) => _Body(
      title: 'Zones téléchargées',
      actions: [
        TripAction(
          label: 'Préparer une autre zone',
          onTap: () {
            Navigator.pop(ctx);
            onNew();
          },
        ),
      ],
      children: [
        for (final z in prep.zones.reversed) ...[
          const Divider(height: 14, color: Colors.white24),
          Text(
            z.name,
            style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.bold),
          ),
          for (final l in tripLines(z))
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                l,
                style: const TextStyle(fontSize: 12.5, color: Colors.white70),
              ),
            ),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            children: [
              _Link('Voir sur la carte', () {
                Navigator.pop(ctx);
                onShow(z);
              }),
              _Link(z.complete ? 'Actualiser' : 'Reprendre', () {
                Navigator.pop(ctx);
                onUpdate(z);
              }),
              _Link('Supprimer', () async {
                if (await _confirm(ctx, z)) await prep.delete(z);
                if (ctx.mounted && prep.zones.isEmpty) Navigator.pop(ctx);
              }, color: const Color(0xFFFF8A80)),
            ],
          ),
        ],
      ],
    ),
  ),
);

Future<bool> _confirm(BuildContext context, OfflineZone z) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Supprimer « ${z.name} » ?'),
        content: const Text('Cette zone ne s\'affichera plus sans réseau.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annuler'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Supprimer'),
          ),
        ],
      ),
    ) ??
    false;

/// Ce que dit la liste sous le nom d'une zone : taille, âge des données et ce
/// qui manque.
List<String> tripLines(OfflineZone z) {
  final bytes = estimateBytes(z.bounds, z.minZoom, z.maxZoom, tripSources(z));
  final dated = [
    for (final p in [TripPart.meteo, TripPart.avalanche])
      if (z.content.contains(p.name) && !z.missing.contains(p.name))
        p == TripPart.meteo ? 'météo' : 'bulletin avalanche',
  ];
  final data = dated.join(' et ');
  return [
    '${tripSize(z.bounds)}, ${formatTripBytes(bytes)} environ',
    if (data.isNotEmpty && z.updated != null)
      '${data[0].toUpperCase()}${data.substring(1)} du '
          '${DateFormat('EEE d MMM à HH:mm', 'fr_FR').format(z.updated!)}',
    if (!z.complete)
      'Téléchargement incomplet'
    else if (z.missing.isNotEmpty)
      'À recharger : ${[for (final p in TripPart.values)
        if (z.missing.contains(p.name)) p == TripPart.carte ? 'une partie des cartes' : p.label.toLowerCase()].join(', ')}',
  ];
}

class _Link extends StatelessWidget {
  const _Link(this.label, this.onTap, {this.color = spotYellow});
  final String label;
  final VoidCallback onTap;
  final Color color;

  @override
  Widget build(BuildContext context) => TextButton(
    style: TextButton.styleFrom(
      foregroundColor: color,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      minimumSize: const Size(44, 44),
    ),
    onPressed: onTap,
    child: Text(label),
  );
}

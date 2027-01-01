import 'package:material_ui/material_ui.dart';

import '../satellite_snow.dart' show askUpdate;
import '../snow_maps.dart';
import 'map_layer.dart';

/// Cartes de neige du jour, communes à la hauteur de neige et à la neige
/// fraîche, et la question posée avant de les actualiser.
class DailySnowMaps {
  final maps = SnowMaps();
  DateTime? _asked;

  /// Demande s'il faut actualiser la carte [title], lue à [checked] : une
  /// seule question toutes les 4 heures.
  Future<bool> askRefresh(MapHost host, String title, DateTime checked) async {
    final context = host.context;
    if (ModalRoute.of(context)?.isCurrent == false) return false;
    final asked = _asked, now = DateTime.now();
    if (asked != null && now.difference(asked).inHours < 4) return false;
    _asked = now;
    return askUpdate(context, title, checked);
  }

  void dispose() => maps.dispose();
}

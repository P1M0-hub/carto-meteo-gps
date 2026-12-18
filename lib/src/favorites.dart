import 'dart:convert';

import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'geocoding.dart';

/// Lieux favoris de l'utilisateur : mémorisés sur le téléphone, affichés par
/// l'étoile de la barre de recherche. On ajoute ou retire un lieu avec
/// l'étoile d'un résultat de recherche ou celle du météogramme.

/// Doré des étoiles : plus chaud et plus foncé que le jaune de Spot, pour
/// qu'on ne les confonde pas avec le logo.
const favoriteColor = Color(0xFFFFB627);

/// Deux points à moins de 150 m sont le même lieu.
const _sameSpot = 150.0;

final favorites = ValueNotifier<List<Place>>(const []);

const _key = 'favorites';

Map<String, Object?> _toJson(Place p) => {
  'name': p.name,
  'lat': p.point.latitude,
  'lon': p.point.longitude,
  'region': ?p.region,
  'country': ?p.country,
  'elevation': ?p.elevation,
};

Place? _fromJson(Object? j) {
  if (j is! Map ||
      j['name'] is! String ||
      j['lat'] is! num ||
      j['lon'] is! num) {
    return null;
  }
  return Place(
    name: j['name'] as String,
    point: LatLng((j['lat'] as num).toDouble(), (j['lon'] as num).toDouble()),
    region: j['region'] as String?,
    country: j['country'] as String?,
    elevation: (j['elevation'] as num?)?.toDouble(),
  );
}

/// Lecture des favoris au démarrage.
Future<void> loadFavorites() async {
  final p = await SharedPreferences.getInstance();
  final raw = p.getString(_key);
  if (raw == null) return;
  try {
    favorites.value = [
      for (final j in jsonDecode(raw) as List)
        ?_fromJson(j),
    ];
  } catch (_) {
    // Données illisibles : on repart d'une liste vide.
  }
}

Future<void> _save() async {
  final p = await SharedPreferences.getInstance();
  await p.setString(
    _key,
    jsonEncode([for (final f in favorites.value) _toJson(f)]),
  );
}

int _indexOf(LatLng point) {
  const d = Distance();
  return favorites.value.indexWhere(
    (f) => d.as(LengthUnit.Meter, f.point, point) <= _sameSpot,
  );
}

bool isFavorite(LatLng point) => _indexOf(point) >= 0;

/// Ajoute le lieu aux favoris (en tête), ou le retire s'il y est déjà.
Future<void> toggleFavorite(Place place) async {
  final i = _indexOf(place.point);
  final l = [...favorites.value];
  i >= 0 ? l.removeAt(i) : l.insert(0, place);
  favorites.value = l;
  await _save();
}

/// Étoile d'un lieu : pleine s'il est en favori, en contour sinon. La
/// toucher l'ajoute ou le retire.
class FavoriteStar extends StatelessWidget {
  const FavoriteStar({
    super.key,
    required this.place,
    this.size = 24,
    this.outlineColor = Colors.white70,
  });

  /// Lieu, ou null tant que son nom n'est pas connu (étoile inactive).
  final Place? place;
  final double size;
  final Color outlineColor;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<List<Place>>(
    valueListenable: favorites,
    builder: (context, _, _) {
      final p = place;
      final on = p != null && isFavorite(p.point);
      return IconButton(
        tooltip: on ? 'Retirer des favoris' : 'Ajouter aux favoris',
        visualDensity: VisualDensity.compact,
        iconSize: size,
        onPressed: p == null ? null : () => toggleFavorite(p),
        icon: Icon(
          on ? Icons.star_rounded : Icons.star_outline_rounded,
          color: on ? favoriteColor : outlineColor,
        ),
      );
    },
  );
}

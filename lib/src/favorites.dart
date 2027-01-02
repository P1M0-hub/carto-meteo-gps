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

/// Derniers lieux consultés, le plus récent en tête : le premier est choisi à
/// l'ouverture de Spot, l'étoile de la barre de recherche montre les suivants.
final recentPlaces = ValueNotifier<List<Place>>(const []);

const _recentKey = 'recentPlaces';
const _recentKept = 20;

List<Place> _decode(String? raw) {
  if (raw == null) return const [];
  try {
    return [for (final j in jsonDecode(raw) as List) ?_fromJson(j)];
  } catch (_) {
    // Données illisibles : on repart d'une liste vide.
    return const [];
  }
}

Future<void> _write(String key, List<Place> l) async {
  final p = await SharedPreferences.getInstance();
  await p.setString(key, jsonEncode([for (final f in l) _toJson(f)]));
}

/// Lecture des favoris et des lieux consultés au démarrage.
Future<void> loadFavorites() async {
  final p = await SharedPreferences.getInstance();
  favorites.value = _decode(p.getString(_key));
  recentPlaces.value = _decode(p.getString(_recentKey));
}

bool _same(LatLng a, LatLng b) =>
    const Distance().as(LengthUnit.Meter, a, b) <= _sameSpot;

/// Le lieu vient d'être consulté : il passe en tête.
Future<void> rememberPlace(Place place) async {
  recentPlaces.value = [
    place,
    for (final p in recentPlaces.value)
      if (!_same(p.point, place.point)) p,
  ].take(_recentKept).toList();
  await _write(_recentKey, recentPlaces.value);
}

/// Les trois derniers lieux consultés qui ne sont pas des favoris.
List<Place> recentOutsideFavorites() =>
    recentPlaces.value.where((p) => !isFavorite(p.point)).take(3).toList();

/// Lieu choisi à l'ouverture : le dernier consulté, sinon un favori.
Place? get lastPlace =>
    recentPlaces.value.firstOrNull ?? favorites.value.firstOrNull;

int _indexOf(LatLng point) =>
    favorites.value.indexWhere((f) => _same(f.point, point));

bool isFavorite(LatLng point) => _indexOf(point) >= 0;

/// Ajoute le lieu aux favoris (en tête), ou le retire s'il y est déjà.
Future<void> toggleFavorite(Place place) async {
  final i = _indexOf(place.point);
  final l = [...favorites.value];
  i >= 0 ? l.removeAt(i) : l.insert(0, place);
  favorites.value = l;
  await _write(_key, l);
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

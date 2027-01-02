import 'package:carto_meteo_gps/src/favorites.dart';
import 'package:carto_meteo_gps/src/geocoding.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('favoris : ajout, retrait, voisinage et relecture', () async {
    SharedPreferences.setMockInitialValues({});
    favorites.value = const [];
    const grave = Place(
      name: 'La Grave',
      point: LatLng(45.045, 6.306),
      region: 'Hautes-Alpes',
      country: 'France',
      elevation: 1526,
    );
    await toggleFavorite(grave);
    expect(isFavorite(const LatLng(45.0454, 6.3062)), isTrue); // ~50 m
    expect(isFavorite(const LatLng(45.06, 6.306)), isFalse); // ~1,7 km

    await toggleFavorite(
      const Place(name: 'Chamonix', point: LatLng(45.923, 6.869)),
    );
    expect(favorites.value.map((p) => p.name), ['Chamonix', 'La Grave']);

    // Relecture depuis le stockage.
    favorites.value = const [];
    await loadFavorites();
    expect(favorites.value.map((p) => p.name), ['Chamonix', 'La Grave']);
    expect(favorites.value.last.region, 'Hautes-Alpes');
    expect(favorites.value.last.elevation, 1526);

    await toggleFavorite(grave);
    expect(isFavorite(grave.point), isFalse);
    expect(favorites.value.length, 1);
  });

  test('derniers lieux : trois au plus, sans les favoris', () async {
    SharedPreferences.setMockInitialValues({});
    await loadFavorites();
    expect(lastPlace, isNull);
    Place at(int i) => Place(name: 'L$i', point: LatLng(45.0 + i / 10, 6));
    for (var i = 0; i < 6; i++) {
      await rememberPlace(at(i));
    }
    await rememberPlace(at(3));
    await toggleFavorite(at(5));
    expect(recentOutsideFavorites().map((p) => p.name), ['L3', 'L4', 'L2']);

    recentPlaces.value = const [];
    await loadFavorites();
    expect(lastPlace!.name, 'L3');
    expect(recentPlaces.value, hasLength(6));
  });
}

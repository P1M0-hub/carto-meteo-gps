import 'package:share_plus/share_plus.dart';

/// Une trace GPX enregistrée, quel que soit l'endroit où elle est gardée.
abstract class StoredTrack {
  /// Nom du fichier, par exemple « 20261216_101500.gpx ».
  String get name;

  Future<String> read();
  Future<void> write(String gpx);
  Future<void> delete();

  /// Fichier à partager (ou à télécharger dans le navigateur).
  Future<XFile> toXFile();
}

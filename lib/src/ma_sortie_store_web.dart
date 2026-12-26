import 'dart:typed_data';

// Version web : « Ma sortie » n'existe pas, rien n'est gardé.
Future<String?> readSortiesFile() async => null;
Future<void> writeSortiesFile(String json) async {}
Future<void> backupSortiesFile(String why) async {}
Future<String> saveSortiePhoto(String name, Uint8List jpeg) async => name;
Future<Uint8List?> readSortiePhoto(String path) async => null;
Future<void> deleteSortiePhoto(String path) async {}

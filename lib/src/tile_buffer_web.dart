import 'dart:typed_data';

class TileBuffer {
  TileBuffer._();
  static final instance = TileBuffer._();

  int get limitMb => 0;
  Future<void> setLimit(int mb) async {}
  Future<int> size() async => 0;
  Future<void> clear() async {}
  Future<Uint8List?> read(String name) async => null;
  Future<bool> isOld(String name) async => false;
  Future<void> write(String name, Uint8List data) async {}
  Future<void> flush() async {}
}

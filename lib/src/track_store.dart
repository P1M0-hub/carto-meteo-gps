/// Stockage des traces GPX : fichiers sur Android et Windows, mémoire du
/// navigateur (localStorage) dans la version web.
library;

export 'track_store_base.dart';
export 'track_store_io.dart'
    if (dart.library.js_interop) 'track_store_web.dart';

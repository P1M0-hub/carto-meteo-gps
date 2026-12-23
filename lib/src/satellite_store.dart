/// Cartes de neige satellite déjà calculées, gardées sur l'appareil. Rien dans
/// la version web : le navigateur garde lui-même les images lues.
library;

export 'satellite_store_io.dart'
    if (dart.library.js_interop) 'satellite_store_web.dart';

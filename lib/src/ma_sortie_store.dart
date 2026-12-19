/// Stockage de « Mes sorties » : fichier JSON et photos dans le dossier de
/// l'appli (Android, Windows) ; rien dans la version web (pas de bouton REC).
library;

export 'ma_sortie_store_io.dart'
    if (dart.library.js_interop) 'ma_sortie_store_web.dart';

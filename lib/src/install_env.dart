/// Ce que dit le navigateur de l'appareil, pour proposer d'installer Spot ;
/// rien en dehors de la version web.
library;

export 'install_env_none.dart'
    if (dart.library.js_interop) 'install_env_web.dart';

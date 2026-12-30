/// « Spot V3 test » : appli d'essai installée à côté de Spot, construite avec
/// `--dart-define=SPOT_V3=true` et la variable d'environnement SPOT_V3=true
/// (identifiant, nom et icône Android, voir android/app/build.gradle.kts).
///
/// Elle ne cherche pas les mises à jour de Spot, n'envoie ni comptage ni
/// rapport de plantage, et range ses copies de traces dans son propre dossier.
const isV3 = bool.fromEnvironment('SPOT_V3');

/// Dossier des copies de traces, dans Téléchargements (même nom que
/// `backupSubdir` dans MainActivity.kt).
const backupFolder = isV3 ? 'Spot V3 test' : 'Spot';

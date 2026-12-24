import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

import 'src/crash_watch.dart';
import 'src/favorites.dart';
import 'src/home_animations.dart';
import 'src/home_screen.dart';
import 'src/offline.dart';
import 'src/om_cache.dart';
import 'src/settings.dart';
import 'src/spot_server.dart';
import 'src/tutorial.dart';
import 'src/updates.dart';
import 'src/usage_ping.dart';
import 'src/weather.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initCrashWatch(); // plantages : noter, proposer la mise à jour
  await initializeDateFormatting('fr_FR');
  await loadSelectedModel();
  await loadFavorites();
  loadOmCache(); // mémoire tampon Open-Meteo, lue en arrière-plan
  await loadSettings();
  await loadTutorialSettings();
  await loadHomeAnimationSettings();
  await initOffline();
  await detectServer();
  runApp(const CartoApp());
  sendDailyUsagePing(); // comptage anonyme, en arrière-plan
}

class CartoApp extends StatefulWidget {
  const CartoApp({super.key});

  @override
  State<CartoApp> createState() => _CartoAppState();
}

class _CartoAppState extends State<CartoApp> {
  // Retour dans l'appli : nouvelle version publiée depuis la dernière
  // vérification (une fois par jour au plus) ?
  late final _lifecycle = AppLifecycleListener(
    onResume: checkForUpdateOnResume,
  );

  @override
  void initState() {
    super.initState();
    _lifecycle;
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: appNavigatorKey,
      title: 'Spot',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF2E7D32)),
      ),
      home: const HomeScreen(),
    );
  }
}

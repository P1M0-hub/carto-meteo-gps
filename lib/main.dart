import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

import 'src/favorites.dart';
import 'src/home_screen.dart';
import 'src/offline.dart';
import 'src/om_cache.dart';
import 'src/settings.dart';
import 'src/spot_server.dart';
import 'src/tutorial.dart';
import 'src/usage_ping.dart';
import 'src/weather.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('fr_FR');
  await loadSelectedModel();
  await loadFavorites();
  loadOmCache(); // mémoire tampon Open-Meteo, lue en arrière-plan
  await loadSettings();
  await loadTutorialSettings();
  await initOffline();
  await detectServer();
  runApp(const CartoApp());
  sendDailyUsagePing(); // comptage anonyme, en arrière-plan
}

class CartoApp extends StatelessWidget {
  const CartoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Spot',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF2E7D32)),
      ),
      home: const HomeScreen(),
    );
  }
}

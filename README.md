# Spot

Application Flutter (Android, Windows, macOS, Linux). L'accueil affiche seulement « Spot. » sur fond noir ; toucher l'écran ouvre la carte. Sur la carte, le point jaune (cerclé de noir, toujours au même endroit) ouvre la page noire des options : mode **Neige** ou **Vent**, fond de carte, surcouches et flux, couche colorée, traces GPS, clé webcams. Police : Inter Display Black (licence OFL, `assets/fonts`).

**Mode Neige** (page des options, point jaune) :
- **Pentes > 30°** (IGN et swisstopo) avec opacité réglable et légende.
- **Risque d'avalanche** : bulletins officiels Météo-France (BRA) et SLF, publiés au format commun EAWS. Couleur par massif, toucher un massif pour le détail (haut/bas, matin/après-midi). Bulletin du lendemain dès sa publication.
- **Webcams France et Suisse** (Windy) : toucher une webcam affiche son image. Nécessite une clé gratuite Windy, à saisir dans Options.
- **Hauteur de neige en maille fine** (~1 km) : ICON-CH1 (MétéoSuisse, 1 km) ou ICON-D2 (2 km) selon la zone. Chargée seulement quand la zone visible est assez petite ; sinon l'app demande de zoomer.
- **Ensoleillement journalier** : durée d'ensoleillement / durée du jour, en %, sur 7 jours.

**Mode Vent** : flèches de vent par défaut, plus température, précipitations, nébulosité.

Fonctions communes :

- **Cartes** : Swisstopo (carte nationale, photo aérienne, surcouche chemins de randonnée), OpenTopoMap, IGN (Plan IGN, photo aérienne). Bouton en haut de l'écran pour changer de fond. Les tuiles consultées sont gardées en cache sur l'appareil.
- **Météo par point** : touchez la carte n'importe où. Conditions actuelles, 24 prochaines heures, 4 jours, isotherme 0 °C. Source : Open-Meteo (modèles MeteoSwiss et Météo-France choisis automatiquement).
- **Traces GPS** : bouton « Enregistrer ». Sur Android l'enregistrement continue écran éteint (notification permanente). Pause/reprise, distance, durée, dénivelé positif. Traces sauvegardées en GPX, consultables et partageables via le bouton « Mes traces ».

## Télécharger une version de test

À chaque envoi de code, GitHub construit l'app (10 min environ) et la publie dans **Releases** : https://github.com/P1M0-hub/carto-meteo-gps/releases
- **Android** : sur le téléphone, ouvrir cette page, télécharger `carto-meteo-gps.apk`, l'ouvrir, autoriser « installer des applis inconnues » pour le navigateur, puis Installer. Une nouvelle version s'installe par-dessus l'ancienne.
- **Windows** : télécharger `carto-meteo-gps-windows.zip`, décompresser, lancer `carto_meteo_gps.exe`.

## Installer et lancer (pour développer)

1. Installer Flutter : https://docs.flutter.dev/get-started/install (version 3.50 ou plus récente). Pour Android, installer aussi Android Studio.
2. Dans ce dossier :
   ```
   flutter pub get
   flutter run                # sur le téléphone branché en USB (mode développeur)
   flutter run -d windows     # ou -d macos / -d linux sur le laptop
   ```
3. Pour obtenir un fichier APK à installer sur le téléphone :
   ```
   flutter build apk --release
   ```
   Le fichier est dans `build/app/outputs/flutter-apk/app-release.apk`.

Sur Android, autorisez la localisation « Toujours » ou au moins « Pendant l'utilisation », et les notifications, pour que l'enregistrement tienne écran éteint. Désactivez l'optimisation de batterie pour l'app si la trace s'interrompt.

## Conditions d'utilisation des sources

| Source | Conditions |
|---|---|
| swisstopo (geo.admin.ch) | Données ouvertes (OGD), gratuites, mention « © swisstopo ». |
| IGN Géoplateforme (data.geopf.fr) | Licence Ouverte 2.0, sans clé. Le SCAN 25 (carte topo classique IGN) demande une clé payante et n'est pas inclus. |
| OpenTopoMap | Gratuit pour un usage modéré, CC-BY-SA. Pas de téléchargement massif. |
| Open-Meteo | Gratuit sans clé pour un usage non commercial (< 10 000 appels/jour), CC BY 4.0. La hauteur de neige fine coûte un appel par point (300 points au plus par affichage, gardés en cache 1 h). |
| EAWS (static.avalanche.report, regions.avalanches.org) | Bulletins d'avalanche officiels, libres, sans clé. |
| Windy Webcams API | Clé gratuite (compte sur api.windy.com). En formule gratuite, les liens d'images expirent après quelques minutes : l'app les recharge à chaque déplacement. |

## Structure

- `lib/src/layers.dart` : fonds de carte (ajouter une couche = une entrée ici)
- `lib/src/weather.dart`, `weather_sheet.dart` : météo
- `lib/src/tracking.dart`, `gpx.dart`, `tracks_screen.dart` : GPS et traces
- `lib/src/home_screen.dart` : accueil
- `lib/src/spot_brand.dart` : logo « Spot. » et position du point jaune
- `lib/src/snow.dart` : avalanches, webcams, neige fine, ensoleillement
- `lib/src/map_screen.dart` : écran carte

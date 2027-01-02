# Spot

Application Flutter (Android, Windows, macOS, Linux). L'accueil affiche seulement « Spot. » sur fond noir, avec un point jaune qui brille ; toucher l'écran ouvre la carte. Sur la carte, le point jaune (cerclé de noir, toujours au même endroit) :
- **appui court** : volet à droite (à gauche si « Gaucher » est choisi en bas des Paramètres) avec les flux du mode (Neige ou Vent), classés selon l'usage, et les boutons Paramètres, Position et Trace ;
- **appui long** : page des paramètres (mode, fond de carte, téléchargement des cartes hors ligne, randonnée, opacité des pentes, modèle météo, traces, clé webcams).

Chaque flux affiché a sa légende dans le bandeau du bas, avec la source ou le modèle utilisé. Le logo « Spot » est dessiné dans `lib/src/spot_brand.dart`.

À l'accueil, l'appli Android joue après le logo une courte vidéo, la suivante dans l'ordre `ouverture` de la liste du site (au hasard sans cet ordre), téléchargée à l'avance depuis le site (`https://spot.maxofficine.fr/api/animations/`, code dans `lib/src/home_animations.dart`). Pour en ajouter ou en retirer sans nouvelle version de l'appli : branche `serveur` du dépôt spot-versions. Paramètres > Tuto : revoir toutes les vidéos à la suite ou une seule, dans l'ordre de la liste du site (`lib/src/tuto_page.dart`), et désactiver celle de l'ouverture.

**Cartes hors ligne** : l'icône de téléchargement à côté du menu « Fond de carte » télécharge la carte affichée, au niveau de détail choisi (10 000 tuiles au plus). Réglages complets et zones déjà téléchargées : Paramètres > Cartes > Réglages des cartes (fond swisstopo ou IGN, pentes en option, zoom choisi, 30 000 tuiles au plus). OpenTopoMap interdit le téléchargement en masse et n'est pas proposé.

**Trois modes**, choisis dans le Menu : Spot Neige, Spot Vent et Spotidien. À la première ouverture, Spot Neige du 15 octobre au 31 mars et Spot Vent du 1er avril au 14 octobre ; ensuite, toujours le dernier mode choisi. « Ma sortie » et l'enregistrement de la trace ne sont proposés qu'en Spot Neige ; un enregistrement en cours garde son bouton d'arrêt dans les autres modes. Chaque sortie porte son mode : une partie commune (date, lieu, trace, météo, photos) et des informations propres au mode (`SortieInfos` dans `lib/src/ma_sortie.dart`, où s'ajoutera un autre genre de sortie). Un court tuto (`lib/src/modes_intro.dart`), dessiné par l'appli pour marcher sans réseau, les présente une fois, avant les vidéos.

**Mode Neige** (volet du point jaune) :
- **Pentes > 30°** (IGN et swisstopo) avec opacité réglable et légende.
- **Risque d'avalanche** : bulletins officiels Météo-France (BRA) et SLF, publiés au format commun EAWS. Couleur par massif, toucher un massif affiche le bulletin complet (danger par altitude, stabilité, qualité de la neige, météo, tendance) et un lien direct vers le BRA officiel en PDF (France) ou la page du massif (Suisse, Euregio). Bulletin du lendemain dès sa publication.
- **Webcams France et Suisse** (Windy) : toucher une webcam affiche son image ; toucher l'image l'ouvre en plein écran, avec un lien vers son site et sa page Windy. Nécessite une clé gratuite Windy, à saisir dans Options.
- **Refuges et cabanes** : refuges gardés ou non, abris, bivouacs, gîtes et points d'eau de refuges.info et camptocamp.org, réunis sans doublon. Toucher un refuge affiche les places, l'eau, l'équipement, l'accès hors gardiennage, le téléphone et la météo. Fermé ou détruit : pastille grise.
- **Hauteur de neige** : carte du jour, sans barre de temps ; la vue se choisit par boutons. « Hauteur de neige » : ICON-CH1 (MétéoSuisse, 1 km) sur toutes les Alpes, dans un seul fichier d'environ 100 Ko préparé chaque matin par la tâche « Carte de hauteur de neige » du dépôt spot-versions (branche `neige`). En Suisse, les cartes du SLF (hauteur, et « Hauteur relative » à la moyenne 1991-2020) la remplacent si `cartes_slf` vaut `true` dans `neige/reglages.json` de spot-versions ; pas dans la version web. En France, le modèle met souvent trop peu de neige : la carte et les zones sont recalées, dans le même fichier du matin, sur les épaisseurs des bulletins de Météo-France (lus chez Camptocamp, licence ouverte 2.0). Un relief embarqué (`assets/neige/relief.webp`, 190 Ko, refait par `tool/build_relief.py`) ajuste le modèle à l'altitude réelle et ombre les couleurs : plus lisible, pas plus exact. « Skiabilité » : note de 0 à 5 de chaque zone de bulletin d'avalanche, moyenne de trois tranches (500 à 1000 m, 1000 à 2000 m, 2000 à 3000 m) dont les paliers d'épaisseur sont dans `SKIABILITE` de `neige/preparer.py` ; hauteurs moyennes calculées dans le même fichier du matin (chaque pas de 250 m compte autant) et corrigées près des stations du SLF ; toucher une zone donne son nom, sa note et ses hauteurs ; les contours (`assets/neige/zones.json.gz`) viennent de `neige/construire_zones.py` de spot-versions et sont à refaire si les zones EAWS changent. Les cartes sont gardées sur l'appareil, avec la règle d'âge de Copernicus ci-dessous. Code : `lib/src/snow_maps.dart`.
- **Enneigement satellite** : dans le bandeau de la hauteur de neige, bouton « Vue satellite Copernicus » : neige ou sol nu, vus par Sentinel-2 à 20 m. Sous les nuages, image précédente (30 jours au plus). De loin (zooms 7 à 9), carte simplifiée : images réduites (160 à 320 m), pentes à l'ombre estimées d'après leurs voisines. Images publiques lues directement (dépôt `sentinel-cogs` sur AWS), sans clé. La carte calculée est gardée sur l'appareil (quelques Ko par tuile, 30 jours) : une zone déjà vue s'affiche même sans réseau, et seuls les nouveaux passages du satellite sont téléchargés. Moins de 24 h après la dernière vérification, rien n'est demandé au réseau ; de 24 h à 4 jours, Spot donne l'heure des données et demande s'il faut les actualiser ; au-delà, il les actualise de lui-même. Même règle dans la vue 3D. Code : `lib/src/satellite_snow.dart`.
- **Neige fraîche** : chute de neige par jour (cm) dans les Alpes, de minuit à minuit, avec le même rendu que la hauteur de neige. MétéoSuisse seul : ICON-CH1 aujourd'hui, ICON-CH2 les 4 jours suivants, et 2 jours passés (la prévision de ces jours-là, gardée). Un fichier par jour préparé par `neige/preparer_fraiche.py` de spot-versions ; 1 cm par mm d'eau.
- **Neige dans la fiche d'un point** : hauteur de neige, neige fraîche des 3 jours passés et des 3 jours à venir, eau contenue dans la neige (mm) sur une échelle de faible à très importante (limites : 100, 250 et 500 mm), type de neige probable (petite poudre, poudreuse, super powder, super canadian powder, vieille neige froide, tassée, travaillée par le vent, croûte, béton, moquette, soupe). Le bouton « i » explique le calcul, les limites et les sources. L'évolution du jour (« béton puis moquette puis soupe ») est dans la case ; la toucher donne les heures et le lendemain. Chaque type a son logo, aussi dans la saisie des sorties (`tool/logos_neige.js`). L'orientation n'est pas prise en compte, un message le rappelle. Règles : `lib/src/snow_type.dart` et `lib/src/snow_day.dart`.
- **Ensoleillement journalier** : durée d'ensoleillement / durée du jour, sur 7 jours.

Les couches colorées sont lissées (fondu entre les cases). Le curseur du temps, dans le bandeau, a une échelle de tirets par heure et par jour. Fond de carte par défaut : OpenTopoMap.

**Mode Vent** : flèches de vent par défaut, plus température, précipitations, nébulosité. **Balises de vent en direct** : mesures des réseaux SLF, OpenWindMap (Pioupiou), FFVL, Holfuy, MétéoSuisse… (flèche, moyenne et rafale), actualisées toutes les 5 minutes. winds.mobi, qui les réunit, interdit toute monétisation de l'appli (vente, publicité).

**Limite pluie-neige** (mode Neige) : trait orange sur le météogramme, sous l'isotherme 0 °C, et sur le relief de la vue 3D, à son altitude. Règle dans `lib/src/rain_snow.dart`.

**Alerte vent** : « Attention vent fort » au-dessus de 25 nœuds de vent moyen, sur le météogramme et dans la vue 3D. Seuil dans `lib/src/wind_alert.dart`.

**Position en direct** : une sortie garde le même lien après une fermeture de Spot, une coupure du réseau ou un arrêt du partage ; les points manqués partent ensuite. Code : `lib/src/live_share.dart`.

**Spotidien** (« La météo au quotidien ») : comme le mode Vent, sans les balises. Hors du mode Neige, le météogramme, la fiche d'un point et la 3D ne montrent plus la neige au sol, les cumuls, l'isotherme 0 °C ni les avalanches ; la neige qui tombe reste affichée.

Fonctions communes :

- **Cartes** : Swisstopo (carte nationale, photo aérienne, surcouche chemins de randonnée), OpenTopoMap, IGN (Plan IGN, photo aérienne). Bouton en haut de l'écran pour changer de fond. Les tuiles consultées sont gardées en cache sur l'appareil.
- **Météo par point** : touchez la carte n'importe où. Conditions actuelles, 24 prochaines heures, 4 jours, isotherme 0 °C. Source : Open-Meteo (modèles MeteoSwiss et Météo-France choisis automatiquement).
- **Traces GPS** : bouton « Enregistrer ». Sur Android l'enregistrement continue écran éteint (notification permanente). Pause/reprise, distance, durée, dénivelé positif. Traces sauvegardées en GPX, consultables et partageables via le bouton « Mes traces ».

## Comptage anonyme des utilisateurs

Depuis la 2.19, Spot envoie au plus un signal par jour au serveur (https://spot.maxofficine.fr) : un numéro tiré au hasard à l'installation, la plateforme (Android, web…) et la version. Ni position, ni donnée personnelle ; le serveur ne garde pas l'adresse IP. Les chiffres (utilisateurs par jour, semaine, mois, nouveaux, versions) sont sur https://spot.maxofficine.fr/stats. Désactivable dans Paramètres > Comptes. Code : `lib/src/usage_ping.dart` ; côté serveur, branche `serveur` du dépôt spot-versions.

## Télécharger une version de test

À chaque envoi de code, GitHub construit l'app (10 min environ) et la publie dans **Releases** : https://github.com/P1M0-hub/carto-meteo-gps/releases
- **Android** : sur le téléphone, ouvrir cette page, télécharger `carto-meteo-gps.apk`, l'ouvrir, autoriser « installer des applis inconnues » pour le navigateur, puis Installer. Une nouvelle version s'installe par-dessus l'ancienne.
- **Windows** : télécharger `carto-meteo-gps-windows.zip`, décompresser, lancer `carto_meteo_gps.exe`.

## Version web (iPhone, Windows, Mac)

Spot s'ouvre aussi dans un navigateur, sans rien installer : https://spot.maxofficine.fr (version complète). Copie de secours, sans webcams ni sorties ski de rando : https://p1m0-hub.github.io/spot-versions/
Elle est mise à jour en même temps que l'APK, par le workflow « Publier une version ».

Ce qui change par rapport à l'appli Android :
- les boutons « Enregistrer » et « Ma position » sont grisés : un appui explique qu'ils ne marchent que dans l'appli Android et propose de la télécharger (`lib/src/app_only.dart`) ;
- pas de cartes hors ligne ni de mises à jour dans l'appli (le site est toujours à jour) ;
- sur GitHub Pages, pas de sorties ski de rando ni de stations SLF, et refuges de refuges.info seulement : Camptocamp, Skitour et l'API des stations SLF refusent les appels depuis un site web (voir « Avec le serveur PHP » ci-dessous) ;
- pas de clé Windy ni Skitour intégrées (elles seraient lisibles par tous) : pour les webcams, chacun saisit sa clé Windy dans Paramètres > Comptes, sauf avec le serveur PHP.

**Sur votre propre hébergement** : télécharger `spot-web.zip` dans la Release de la version (dépôt spot-versions), le décompresser tel quel dans un dossier du site, à la racine ou dans un sous-dossier (par exemple `https://exemple.fr/spot/`). Rien à régler : les chemins sont relatifs. Le site doit être en **HTTPS**, sinon le navigateur refuse le GPS.

### Avec le serveur PHP (webcams, sorties, stations de neige)

`spot-web-serveur.zip` (même Release) contient le site et un petit serveur PHP dans `api/` (code dans `server/`). Il relaie Camptocamp, Skitour, Windy et les stations SLF, garde les clés Skitour et Windy dans `api/config.php` (jamais envoyées au navigateur) et met les réponses en cache : SQLite par défaut (aucune base à créer), MySQL en option, fichiers en dernier recours. Le cache ménage le quota Skitour (1000 appels/jour, garde-fou réglable) et, si une source tombe en panne, sert la dernière réponse connue.

- Prérequis : hébergement HTTPS avec PHP 8.1 ou plus (offre mutualisée OVH, o2switch… suffisante).
- Installation : voir `INSTALLER.txt` dans le zip (copier `config.exemple.php` en `config.php`, y coller les clés, tout envoyer par FTP, ouvrir `…/api/` pour vérifier).
- La version web cherche le serveur à `api/index.php` à côté d'elle. Sans réponse (GitHub Pages), elle reste comme avant. Pour un serveur ailleurs : `--dart-define=SPOT_API=https://…/api/index.php` et l'adresse du site dans `allowed_origins` de `config.php`.
- Ce n'est pas un relais ouvert : seuls les points d'accès utiles à Spot, avec leurs paramètres, sont transmis.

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
| swisstopo (geo.admin.ch) | Données ouvertes (OGD), gratuites, mention « © swisstopo ». Usage raisonnable : 600 tuiles par minute au plus, les téléchargements restent en dessous. |
| IGN Géoplateforme (data.geopf.fr) | Licence Ouverte 2.0, sans clé. Le SCAN 25 (carte topo classique IGN) demande une clé payante et n'est pas inclus. |
| OpenTopoMap | Gratuit pour un usage modéré, CC-BY-SA. Pas de téléchargement massif. |
| Open-Meteo | Gratuit sans clé pour un usage non commercial (< 10 000 appels/jour), CC BY 4.0. |
| EAWS (static.avalanche.report, regions.avalanches.org) | Bulletins d'avalanche officiels, libres, sans clé. |
| Copernicus GLO-90 (relief) | Accès libre, mention « © DLR e.V. 2010-2014, © Airbus Defence and Space GmbH 2014-2018, fourni par l'Union européenne et l'ESA dans le cadre de Copernicus ; tous droits réservés ». |
| Camptocamp (api.camptocamp.org) | BRA de Météo-France par massif, texte et PDF, sans clé. En secours : le texte EAWS. |
| Camptocamp, sommets | Liste embarquée (`assets/places/sommets.tsv.gz`), CC BY-SA 3.0, mention affichée sous les résultats. Mise à jour : `python3 tool/build_summits.py`. |
| SLF (aws.slf.ch) | Bulletin suisse en français, CC BY 4.0, sans clé. |
| Windy Webcams API | Clé gratuite (compte sur api.windy.com). En formule gratuite, les liens d'images expirent après quelques minutes : l'app les recharge à chaque déplacement. |

## Structure

- `lib/src/layers.dart` : fonds de carte (ajouter une couche = une entrée ici)
- `lib/src/weather.dart`, `weather_sheet.dart` : météo
- `lib/src/tracking.dart`, `gpx.dart`, `tracks_screen.dart` : GPS et traces
- `lib/src/huts.dart`, `hut_sheet.dart` : refuges et cabanes
- `lib/src/home_screen.dart` : accueil
- `lib/src/spot_brand.dart` : logo « Spot. » et position du point jaune
- `lib/src/offline.dart` : cartes hors ligne
- `lib/src/snow.dart` : avalanches, webcams, ensoleillement
- `lib/src/avalanche_bulletin.dart`, `avalanche_sheet.dart` : texte complet des bulletins d'avalanche et fiche du massif
- `lib/src/map_screen.dart` : écran carte (fond, recherche, GPS et « Ma sortie », assemblage)
- `lib/src/couches/` : les couches (bloc 2 de la V3), une par fichier : ses données, son dessin, ce que le panneau du bas en montre (`layer_info.dart`), ses réglages et ses crédits. `map_layers.dart` les réunit et fixe leur ordre ; `map_layer.dart` : le modèle commun. Ajouter une couche = son fichier, sa place dans `map_layers.dart`, son nom dans `menu/flux.dart`
- `lib/src/alps_overview.dart` : fond de Spot Neige vu de loin, la carte d'ensemble des Alpes livrée avec l'appli (`assets/carte-alpes/`, zooms 5 à 9) et ses noms ; OpenTopoMap apparaît en fondu entre les zooms 9,3 et 9,8
- `lib/src/tile_tints.dart` : couleurs d'OpenTopoMap selon le mode, d'hiver pour Spot Neige (routes en couleur), adoucies pour Spot Vent. `lib/src/tile_names.dart` : noms plus lisibles sur la carte d'hiver
- `lib/src/ski_routes.dart` : itinéraires de ski de rando de la Fondation Petzl (IGN), vue « Traces » de la couche Sorties
- `lib/src/tile_buffer.dart` : mémoire tampon des tuiles OpenTopoMap déjà vues, prêtes à afficher (Android ; taille au choix dans Réglages des cartes, 300 Mo au départ ; les moins consultées sont remplacées)
- `lib/src/trip/` : « Préparer sa sortie » (sac à dos) : cadre sur la carte, contenu, téléchargement et liste des zones. `lib/src/kept_files.dart` garde les bulletins d'avalanche et les fiches des refuges pour les relire sans réseau.
- `lib/src/rain_snow.dart` : pluie ou neige, la seule règle, donnée aussi à la vue 3D
- `lib/src/logos.dart` : dessins des logos météogramme, météo 3D et face
- `lib/src/menu/` : menu et réglages (bloc 5 de la V3), séparés de l'écran carte. `map_settings.dart` garde le mode, le fond et les réglages des cartes, propres à chaque mode : le menu les change, la carte les écoute. `flux.dart` : couches proposées par chaque mode. `bottom_panel.dart` : panneau du bas, avec la ligne des logos (météogramme, 3D, faces, sac à dos, position ; cachée sans lieu choisi : un message dans la recherche invite à en choisir un), puis la recherche, l'étoile et le soleil (tout sur une ligne sur un téléphone couché). `icon_column.dart` : menu latéral, ouvert par le soleil ; ses lignes se partagent la hauteur, sans défilement (deux colonnes sur un écran très bas). La légende s'ouvre à part, par son bouton dans le panneau du bas. `choice_sheet.dart`, `map_panels.dart` : panneau des choix (fond, modèle, couches affichées, sources). `settings_page.dart`, `map_settings_page.dart` : pages de réglages

Comparer l'écran de deux versions après un rangement : `test/zz_menu_preview_test.dart` (menu et réglages) et `test/zz_couches_preview_test.dart` (toutes les couches, avec des données inventées).

## Droits d'auteur

© 2026 Jérôme PETER. Tous droits réservés.

Spot (code, application Android, version web, applications de bureau, nom, logo et écrans) est protégé par le droit d'auteur. Toute copie, modification, rediffusion ou exploitation commerciale est interdite sans accord écrit. Le code est consultable publiquement, mais ce n'est pas un logiciel libre : le lire n'autorise pas à le copier ni à le réutiliser. Conditions complètes : [LICENSE](LICENSE), reprises dans l'appli (Paramètres > Droits d'auteur et conditions d'utilisation).

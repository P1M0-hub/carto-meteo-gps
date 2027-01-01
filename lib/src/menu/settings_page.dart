import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';

import '../contact.dart';
import '../home_animations.dart';
import '../install_spot.dart';
import '../legal.dart';
import '../ma_sortie.dart';
import '../ma_sortie_ui.dart';
import '../modes_logo.dart';
import '../om_cache.dart';
import '../settings.dart';
import '../share_spot.dart';
import '../sources_page.dart';
import '../spot_brand.dart';
import '../track_backup.dart';
import '../tuto_page.dart';
import '../updates.dart';
import '../usage_ping.dart';
import '../v3.dart';
import '../weather.dart';
import '../weather_sheet.dart';
import 'hand_band.dart';
import 'map_settings.dart';
import 'menu_theme.dart';

/// Ouvre [page] en fondu : page noire des paramètres (appui long sur le point
/// jaune, ou « Menu » dans le volet). Le point reste à sa place et la referme.
void openSettings(BuildContext context, SettingsPage page) =>
    Navigator.of(context).push(
      PageRouteBuilder<void>(
        opaque: true,
        transitionDuration: const Duration(milliseconds: 250),
        reverseTransitionDuration: const Duration(milliseconds: 200),
        transitionsBuilder: (_, anim, _, child) =>
            FadeTransition(opacity: anim, child: child),
        pageBuilder: (_, _, _) => Theme(data: menuTheme(), child: page),
      ),
    );

/// Paramètres de Spot. La page ne connaît pas la carte : elle lit [settings]
/// et prévient par ses fonctions « on… ».
class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.settings,
    required this.attribution,
    required this.onMode,
    required this.onSorties,
    required this.onSortieSettings,
    required this.onRestoreTracks,
    required this.onMapSettings,
    required this.onWeatherModel,
  });

  final MapSettings settings;

  /// Sources de la carte affichée, en bas de la page.
  final String Function() attribution;
  final Future<void> Function(SpotMode) onMode;

  /// Ouvrir « Mes sorties » (la page est déjà refermée).
  final Future<void> Function() onSorties;

  /// Un réglage de « Ma sortie » a changé.
  final VoidCallback onSortieSettings;
  final VoidCallback onRestoreTracks;
  final Future<void> Function() onMapSettings;

  /// Le modèle météo a changé : recharger la couche affichée.
  final VoidCallback onWeatherModel;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  SettingsPage get w => widget;

  void _refresh() {
    if (mounted) setState(() {});
  }

  Widget _settingSwitch(
    ValueNotifier<bool> n,
    String title,
    String subtitle,
    Widget icon,
  ) => SwitchListTile(
    secondary: icon,
    title: Text(title),
    subtitle: Text(subtitle),
    value: n.value,
    onChanged: (v) async {
      await SortieSettings.set(n, v);
      _refresh();
      w.onSortieSettings();
    },
  );

  @override
  Widget build(BuildContext ctx) {
    final mode = w.settings.mode;
    final size = MediaQuery.sizeOf(ctx);
    final spot = handLayout(size);
    final title = Theme.of(ctx).textTheme.titleSmall
        ?.copyWith(color: spotYellow, letterSpacing: 1.5);
    Widget section(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 22, 16, 6),
      child: Text(t.toUpperCase(), style: title),
    );
    // Parties repliées : seul le titre s'affiche, un appui les ouvre.
    // Point rouge de Spot REC, à côté des titres « Ma sortie ».
    Widget recTitle(String t) => Row(
      children: [
        Flexible(child: Text(t.toUpperCase(), style: title)),
        const SizedBox(width: 6),
        Container(
          width: 9,
          height: 9,
          decoration: const BoxDecoration(
            color: recRed,
            shape: BoxShape.circle,
          ),
        ),
      ],
    );
    List<Widget> fold(String t, List<Widget> kids, {bool rec = false}) {
      final open = w.settings.openParts.contains(t);
      return [
        InkWell(
          onTap: () => setState(
            () => open
                ? w.settings.openParts.remove(t)
                : w.settings.openParts.add(t),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 18, 8, 6),
            child: Row(
              children: [
                Expanded(
                  child: rec
                      ? recTitle(t)
                      : Text(t.toUpperCase(), style: title),
                ),
                Icon(
                  open ? Icons.expand_less : Icons.expand_more,
                  color: spotYellow,
                ),
              ],
            ),
          ),
        ),
        if (open) ...kids,
        const Divider(color: Colors.white12, height: 1, indent: 16),
      ];
    }

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          SafeArea(
            bottom: false,
            child: ListView(
              padding: EdgeInsets.only(bottom: size.height - spot.dot.top + 24),
              children: [
                // Le mot « Spot » ramène à la carte.
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Semantics(
                      button: true,
                      label: 'Revenir à la carte',
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => Navigator.of(ctx).maybePop(),
                        child: const SpotSmall(),
                      ),
                    ),
                  ),
                ),
                // Tout en haut : partager le lien de téléchargement.
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 18, 16, 0),
                  child: ShareSpotButton(),
                ),
                // Version web : installer Spot sur ce téléphone.
                if (installOffer case final offer?)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: ListTile(
                      leading: const Icon(
                        Icons.install_mobile,
                        color: spotYellow,
                      ),
                      title: Text(offer.target.label),
                      subtitle: Text(offer.target.detail.replaceAll('\n', ' ')),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => showInstallHelp(ctx, offer.target),
                    ),
                  ),
                section('Mode'),
                // Le logo du mode choisi ; toucher ouvre le panneau des trois.
                InkWell(
                  onTap: () async {
                    final m = await chooseMode(ctx, mode);
                    if (m == null || m == mode) return;
                    await w.onMode(m);
                    _refresh();
                  },
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 420),
                        child: ModeLogo(mode),
                      ),
                      const Padding(
                        padding: EdgeInsets.fromLTRB(16, 8, 16, 12),
                        child: Text(
                          'Changer',
                          style: TextStyle(color: spotYellow, fontSize: 15),
                        ),
                      ),
                    ],
                  ),
                ),
                // « Mes sorties » : titre jaune comme les autres parties,
                // un appui ouvre le tableau. En Spot Neige seulement.
                if (!kIsWeb && mode == SpotMode.neige) ...[
                  const SizedBox(height: 4),
                  const Divider(color: Colors.white12, height: 1, indent: 16),
                  InkWell(
                    onTap: () async {
                      Navigator.pop(ctx);
                      await w.onSorties();
                    },
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 18, 8, 6),
                      child: Row(
                        children: [
                          Expanded(child: recTitle('Mes sorties')),
                          const Icon(Icons.chevron_right, color: spotYellow),
                        ],
                      ),
                    ),
                  ),
                  const Divider(color: Colors.white12, height: 1, indent: 16),
                ],
                if (!kIsWeb && mode == SpotMode.neige)
                  ...fold('Enregistrer ma sortie', [
                    _settingSwitch(
                      SortieSettings.enabled,
                      'Module « Ma sortie »',
                      'Désactivé : le bouton enregistre une simple trace',
                      const Padding(
                        padding: EdgeInsets.all(3),
                        child: RecIcon(size: 20),
                      ),
                    ),
                    _settingSwitch(
                      SortieSettings.publishEnabled,
                      'Partage sur Spot',
                      'Proposer de publier la sortie 7 jours',
                      const Icon(Icons.public),
                    ),
                    _settingSwitch(
                      SortieSettings.liveEnabled,
                      'Partage en temps réel',
                      'Proposer d\'envoyer un lien qui suit ma position',
                      const Icon(Icons.share_location),
                    ),
                    _settingSwitch(
                      SortieSettings.anonymous,
                      'Rester anonyme',
                      'Ne pas publier les participants (par défaut)',
                      const Icon(Icons.visibility_off_outlined),
                    ),
                    if (TrackBackup.available) ...[
                      _settingSwitch(
                        SortieSettings.backup,
                        'Sauvegarde des traces',
                        'Copie automatique dans Téléchargements/$backupFolder',
                        const Icon(Icons.save_alt),
                      ),
                      ListTile(
                        leading: const Icon(Icons.restore),
                        title: const Text('Restaurer mes traces'),
                        subtitle: const Text(
                          'Après une réinstallation : choisir le dossier '
                          'Téléchargements/$backupFolder',
                        ),
                        onTap: w.onRestoreTracks,
                      ),
                    ],
                    const Padding(
                      padding: EdgeInsets.fromLTRB(16, 4, 16, 4),
                      child: Text(
                        'Spot diffuse les sorties de façon anonyme et ne garde '
                        'aucune donnée au-delà de 7 jours : sorties publiées, '
                        'photos et positions partagées sont effacées du '
                        'serveur. Les sorties gardées restent sur ce téléphone.',
                        style: TextStyle(color: Colors.white70, height: 1.35),
                      ),
                    ),
                  ], rec: true),
                ...fold('Cartes', [
                  ListTile(
                    leading: const SpotLogo(size: 26, mono: true),
                    title: const Text('Réglages des cartes'),
                    subtitle: const Text(
                      'Cartes proposées, carte des couches, téléchargements',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () async {
                      await w.onMapSettings();
                      _refresh();
                    },
                  ),
                ]),
                ...fold('Météo', [
                  ListTile(
                    leading: const Icon(Icons.auto_awesome),
                    title: const Text('Choix des modèles'),
                    subtitle: Text(
                      '${modelMode.value.label} · ${modelMode.value.detail}',
                    ),
                    onTap: () async {
                      if (await showModelModePicker(ctx)) w.onWeatherModel();
                      _refresh();
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.tune),
                    title: Text(
                      modelMode.value == ModelMode.pimo
                          ? 'Pays par défaut'
                          : 'Modèle météo par défaut',
                    ),
                    subtitle: Text(
                      '${selectedModel.value.name} · '
                      '${selectedModel.value.detail}',
                    ),
                    onTap: () async {
                      if (await showModelPicker(ctx)) w.onWeatherModel();
                      _refresh();
                    },
                  ),
                  if (modelMode.value == ModelMode.pimo)
                    ListTile(
                      leading: const Icon(Icons.flag_outlined),
                      title: const Text('Pays utilisés'),
                      subtitle: Text(
                        [
                          for (final c in modelCountries)
                            if (enabledCountries.value.contains(c.code)) c.name,
                        ].join(', '),
                      ),
                      onTap: () async {
                        await showCountriesPicker(ctx);
                        _refresh();
                      },
                    )
                  else
                    ListTile(
                      leading: const Icon(Icons.checklist),
                      title: Text(
                        modelMode.value == ModelMode.auto
                            ? 'Modèles compilés'
                            : 'Modèles proposés',
                      ),
                      subtitle: Text(
                        '${enabledModelIds.value.length} sur '
                        '${weatherModels.length}'
                        '${modelMode.value == ModelMode.auto ? ' · du plus précis au moins précis' : ' · dans le bandeau et le météogramme'}',
                      ),
                      onTap: () async {
                        await showEnabledModelsPicker(ctx);
                        _refresh();
                      },
                    ),
                  ValueListenableBuilder<double>(
                    valueListenable: omCallsToday,
                    builder: (_, n, _) => ListTile(
                      leading: const Icon(Icons.data_usage),
                      title: Text(
                        'Appels Open-Meteo aujourd\'hui : ${n.round()} '
                        'sur 10 000',
                      ),
                      subtitle: const Text(
                        'Les données déjà chargées sont gardées et ne sont '
                        'redemandées qu\'à la sortie d\'un nouveau calcul du modèle.',
                      ),
                    ),
                  ),
                ]),
                ...fold('Sources', [
                  const Padding(
                    padding: EdgeInsets.fromLTRB(16, 0, 16, 4),
                    child: Text(
                      'Spot fonctionne avec des flux de données libres. '
                      'Les modèles les plus précis pour l\'arc alpin sont '
                      'disponibles. La limitation des modèles gratuits est la '
                      'durée de la prévision.',
                      style: TextStyle(color: Colors.white70, height: 1.35),
                    ),
                  ),
                  ListTile(
                    leading: const Icon(Icons.info_outline),
                    title: const Text(
                      'Voir tous les modèles disponibles, leur période et '
                      'leurs pas',
                    ),
                    onTap: () => Navigator.of(ctx).push(
                      MaterialPageRoute<void>(
                        builder: (_) => Theme(
                          data: menuTheme(),
                          child: const SourcesPage(),
                        ),
                      ),
                    ),
                  ),
                  ListTile(
                    leading: const Icon(Icons.copyright),
                    title: const Text(
                      'Droits d\'auteur et conditions d\'utilisation',
                    ),
                    onTap: () => Navigator.of(ctx).push(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            Theme(data: menuTheme(), child: const LegalPage()),
                      ),
                    ),
                  ),
                ]),
                ...fold('Contact', [
                  ListTile(
                    leading: const Icon(Icons.mail_outline),
                    title: const Text('Envoyer un message à Spot'),
                    subtitle: const Text('Une idée, un problème, une remarque'),
                    onTap: () => showContactDialog(ctx),
                  ),
                ]),
                if (updatesSupported)
                  ...fold('Mises à jour', [
                    FutureBuilder<String>(
                      future: installedVersion(),
                      builder: (_, snap) => ListTile(
                        leading: const Icon(Icons.system_update_outlined),
                        title: const Text('Rechercher une mise à jour'),
                        subtitle: Text(
                          snap.hasData
                              ? 'Version installée : ${snap.data}'
                              : 'Version installée : …',
                        ),
                        onTap: () => checkForUpdateManually(ctx),
                      ),
                    ),
                  ]),
                if (tutosSupported)
                  ...fold('Tuto', [
                    ListTile(
                      leading: const Icon(Icons.play_circle_outline),
                      title: const Text('Voir le tuto'),
                      subtitle: const Text(
                        'Tous les tutos à la suite, ou un seul',
                      ),
                      onTap: () => Navigator.of(ctx).push(
                        MaterialPageRoute<void>(
                          builder: (_) =>
                              Theme(data: menuTheme(), child: const TutoPage()),
                        ),
                      ),
                    ),
                    ValueListenableBuilder<bool>(
                      valueListenable: homeAnimationsEnabled,
                      builder: (_, on, _) => SwitchListTile(
                        secondary: const Icon(Icons.movie_outlined),
                        title: const Text('Tuto à l\'ouverture'),
                        subtitle: const Text(
                          'Une vidéo à chaque lancement, à tour de rôle. '
                          'Toucher l\'écran ouvre la carte.',
                        ),
                        value: on,
                        onChanged: setHomeAnimationsEnabled,
                      ),
                    ),
                  ]),
                ...fold('Comptes', [
                  ValueListenableBuilder<bool>(
                    valueListenable: usageEnabled,
                    builder: (_, on, _) => SwitchListTile(
                      secondary: const Icon(Icons.bar_chart_outlined),
                      title: const Text('Compter mon utilisation'),
                      subtitle: const Text(
                        'Anonyme : un signal par jour et les plantages, '
                        'sans position ni donnée personnelle',
                      ),
                      value: on,
                      onChanged: setUsageEnabled,
                    ),
                  ),
                ]),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: Text(
                    'Sources : ${w.attribution()}',
                    style: const TextStyle(fontSize: 11, color: Colors.white54),
                  ),
                ),
                // Tout en bas : conception PIMO (logo sans fond).
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
                  child: Row(
                    children: [
                      const Text(
                        'Conception :',
                        style: TextStyle(fontSize: 12, color: Colors.white60),
                      ),
                      const SizedBox(width: 8),
                      Image.asset(
                        'assets/images/pimo.png',
                        height: 26,
                        semanticLabel: 'PIMO',
                      ),
                      const SizedBox(width: 8),
                      const Text(
                        'Jérôme PETER',
                        style: TextStyle(fontSize: 12, color: Colors.white),
                      ),
                    ],
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Text(
                    spotCopyright,
                    style: TextStyle(fontSize: 11, color: Colors.white54),
                  ),
                ),
              ],
            ),
          ),
          const HandBand(),
        ],
      ),
    );
  }
}

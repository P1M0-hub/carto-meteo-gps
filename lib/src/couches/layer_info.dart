import 'package:material_ui/material_ui.dart';

import '../menu/flux.dart';
import '../snow_info.dart' show InfoSections;

/// Ce qu'une couche affichée dit d'elle au panneau du bas : sa source ou son
/// modèle, sa légende, ses messages et ses réglages. Le panneau ne connaît
/// pas les couches, il montre ce qu'on lui donne.
class LayerInfo {
  const LayerInfo({
    required this.id,
    required this.source,
    required this.onClose,
    this.choices = const [],
    this.views = const [],
    this.choicesTitle = 'Modèle',
    this.choice,
    this.onChoice,
    this.onRefresh,
    this.busy = false,
    this.opacity = false,
    this.switches = const [],
    this.info,
    this.legend,
    this.controls,
    this.message,
    this.alert,
    this.zoomIn = false,
  });

  /// Identifiant de la couche, dans menu/flux.dart.
  final String id;

  /// Source, ou modèle choisi.
  final String source;
  final VoidCallback onClose;

  /// Modèles à choisir dans une liste : identifiant et nom. [choice] : celui
  /// qui est affiché.
  final List<(String, String)> choices;

  /// Vues à choisir par des boutons, à la place de la liste : noms courts.
  final List<(String, String)> views;
  final String choicesTitle;
  final String? choice;
  final ValueChanged<String>? onChoice;

  final VoidCallback? onRefresh;
  final bool busy;

  /// La transparence se règle.
  final bool opacity;

  /// Réglages propres à la couche : nom, état, changement.
  final List<(String, bool, ValueChanged<bool>)> switches;

  /// Fonctionnement et limites, dans « Sources et infos ».
  final InfoSections? info;

  /// Montrés légende ouverte : la légende, et un texte court.
  final Widget? legend;
  final String? message;

  /// Montrés aussi légende fermée : des boutons, et ce qui empêche de voir la
  /// couche. [zoomIn] : il faut zoomer.
  final Widget? controls;
  final String? alert;
  final bool zoomIn;

  String get title => fluxInfo(id).name;
}

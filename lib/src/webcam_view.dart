import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'snow.dart';

/// Ouvre une page de la webcam dans le navigateur.
Future<void> _openPage(BuildContext context, String url) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  var ok = false;
  try {
    ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  } catch (_) {
    // Aucun navigateur : message ci-dessous.
  }
  if (!ok) {
    messenger?.showSnackBar(
      const SnackBar(content: Text('Impossible d\'ouvrir le site.')),
    );
  }
}

/// Liens vers la page Windy de la webcam et, s'il est connu, son propre site.
class _WebcamLinks extends StatelessWidget {
  const _WebcamLinks(this.w);
  final Webcam w;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    children: [
      if (w.providerUrl case final url?)
        TextButton.icon(
          icon: const Icon(Icons.open_in_new, size: 18),
          label: const Text('Site de la webcam'),
          onPressed: () => _openPage(context, url),
        ),
      TextButton.icon(
        icon: const Icon(Icons.open_in_new, size: 18),
        label: const Text('Voir sur Windy'),
        onPressed: () => _openPage(context, w.pageUrl),
      ),
    ],
  );
}

const _unavailable = SizedBox(
  height: 120,
  child: Center(child: Text('Image indisponible')),
);

/// Fiche d'une webcam : toucher l'image l'ouvre en plein écran.
void showWebcamDialog(BuildContext context, Webcam w) {
  final fmt = DateFormat('EEE d MMM · HH:mm', 'fr_FR');
  final url = w.preview ?? w.thumbnail;
  showDialog<void>(
    context: context,
    builder: (ctx) => Dialog(
      clipBehavior: Clip.antiAlias,
      insetPadding: const EdgeInsets.all(12),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (url == null)
              _unavailable
            else
              Semantics(
                button: true,
                label: 'Agrandir l\'image',
                child: GestureDetector(
                  onTap: () => Navigator.of(ctx).push(
                    MaterialPageRoute<void>(
                      fullscreenDialog: true,
                      builder: (_) => WebcamFullScreen(webcam: w, url: url),
                    ),
                  ),
                  child: Stack(
                    alignment: Alignment.bottomRight,
                    children: [
                      SizedBox(
                        width: double.infinity,
                        child: Image.network(
                          url,
                          fit: BoxFit.fitWidth,
                          frameBuilder: (_, child, frame, _) => frame != null
                              ? child
                              : const SizedBox(
                                  height: 200,
                                  child: Center(
                                    child: CircularProgressIndicator(),
                                  ),
                                ),
                          errorBuilder: (_, _, _) => _unavailable,
                        ),
                      ),
                      const Padding(
                        padding: EdgeInsets.all(8),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: Colors.black54,
                            shape: BoxShape.circle,
                          ),
                          child: Padding(
                            padding: EdgeInsets.all(6),
                            child: Icon(Icons.fullscreen, color: Colors.white),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ListTile(
              title: Text(w.title),
              subtitle: Text(
                [
                  if (w.updated != null)
                    'Mise à jour ${fmt.format(w.updated!)}',
                  'Webcams fournies par Windy.com',
                ].join(' · '),
              ),
              trailing: IconButton(
                tooltip: 'Fermer',
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.pop(ctx),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
              child: _WebcamLinks(w),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Image en plein écran, téléphone à l'horizontale : pincer ou toucher deux
/// fois pour zoomer.
class WebcamFullScreen extends StatefulWidget {
  const WebcamFullScreen({super.key, required this.webcam, required this.url});
  final Webcam webcam;
  final String url;

  @override
  State<WebcamFullScreen> createState() => _WebcamFullScreenState();
}

class _WebcamFullScreenState extends State<WebcamFullScreen> {
  final _zoom = TransformationController();
  Offset _tap = Offset.zero;

  @override
  void initState() {
    super.initState();
    // Les images sont en largeur : à la verticale, elles ne seraient pas
    // plus grandes que dans la fiche.
    SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
  }

  @override
  void dispose() {
    SystemChrome.setPreferredOrientations(const []);
    _zoom.dispose();
    super.dispose();
  }

  void _toggleZoom() {
    const s = 2.5;
    _zoom.value = _zoom.value.getMaxScaleOnAxis() > 1.01
        ? Matrix4.identity()
        : (Matrix4.identity()
            ..translateByDouble(_tap.dx * (1 - s), _tap.dy * (1 - s), 0, 1)
            ..scaleByDouble(s, s, 1, 1));
  }

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: ThemeData.dark().copyWith(
        textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(foregroundColor: Colors.white),
        ),
      ),
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          fit: StackFit.expand,
          children: [
            GestureDetector(
              onDoubleTapDown: (d) => _tap = d.localPosition,
              onDoubleTap: _toggleZoom,
              child: InteractiveViewer(
                transformationController: _zoom,
                maxScale: 6,
                child: SizedBox.expand(
                  child: Image.network(
                    widget.url,
                    fit: BoxFit.contain,
                    filterQuality: FilterQuality.medium,
                    // Le lien d'une image Windy expire après 10 minutes.
                    errorBuilder: (_, _, _) => _unavailable,
                  ),
                ),
              ),
            ),
            SafeArea(
              child: Align(
                alignment: Alignment.topRight,
                child: IconButton.filled(
                  tooltip: 'Fermer',
                  style: IconButton.styleFrom(
                    backgroundColor: Colors.black54,
                    foregroundColor: Colors.white,
                  ),
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(context),
                ),
              ),
            ),
            SafeArea(
              child: Align(
                alignment: Alignment.bottomLeft,
                child: Container(
                  margin: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.black54,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: _WebcamLinks(widget.webcam),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

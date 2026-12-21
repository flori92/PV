import 'package:material_ui/material_ui.dart';
import 'package:web/web.dart' as web;

/// Lecteur YouTube dans la page. Chargé seulement quand le joueur a touché la vidéo.
class YouTubeFrame extends StatelessWidget {
  const YouTubeFrame(this.video, {super.key});
  final String video;
  @override
  Widget build(BuildContext context) => HtmlElementView.fromTagName(tagName: 'iframe', onElementCreated: (e) {
    // Le site envoie « no-referrer » partout ; YouTube exige de savoir quelle page lit la vidéo.
    (e as web.HTMLIFrameElement)
      ..referrerPolicy = 'strict-origin-when-cross-origin'
      ..allow = 'autoplay; encrypted-media; picture-in-picture; fullscreen'
      ..allowFullscreen = true
      ..src = 'https://www.youtube-nocookie.com/embed/$video?autoplay=1&playsinline=1&rel=0';
    e.style.setProperty('border', '0');
  });
}

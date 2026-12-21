import 'dart:io' show Platform;

import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

const _site = String.fromEnvironment('PV_APP_URL', defaultValue: 'https://app.predvibe.app');

/// Lecteur YouTube, par notre page lecteur.html qui identifie l'app auprès de YouTube.
class YouTubeFrame extends StatefulWidget {
  const YouTubeFrame(this.video, {super.key});
  final String video;
  @override
  State<YouTubeFrame> createState() => _YouTubeFrameState();
}

class _YouTubeFrameState extends State<YouTubeFrame> {
  WebViewController? _web;

  @override
  void initState() {
    super.initState();
    if (!Platform.isAndroid && !Platform.isIOS) return;
    final page = Uri.parse('$_site/lecteur.html').replace(queryParameters: {'v': widget.video});
    _web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFF0B1018))
      ..setNavigationDelegate(NavigationDelegate(
        // Le cadre reste sur la vidéo : aucun lien ne peut remplacer la page.
        onNavigationRequest: (r) {
          final u = Uri.tryParse(r.url);
          final ok = u?.scheme == 'https' && (u!.host == page.host || (!r.isMainFrame && u.host == 'www.youtube-nocookie.com'));
          return ok || r.url == 'about:blank' ? NavigationDecision.navigate : NavigationDecision.prevent;
        },
      ))
      ..loadRequest(page);
  }

  @override
  Widget build(BuildContext context) => _web == null ? const ColoredBox(color: Color(0xFF0B1018)) : WebViewWidget(controller: _web!);
}

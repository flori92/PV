import 'dart:io' show Platform;

import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

const _page = String.fromEnvironment('PV_APP_URL', defaultValue: 'https://app.predvibe.app');

/// Navigateur racine : la vérification s'ouvre par-dessus n'importe quel écran.
final captchaNavigator = GlobalKey<NavigatorState>();

/// Jeton Turnstile à usage unique, ou null : c'est le serveur qui refuse alors.
Future<String?> captchaToken(String action) async {
  final context = captchaNavigator.currentContext;
  if (context == null || !(Platform.isAndroid || Platform.isIOS)) return null;
  final token = await showModalBottomSheet<String>(context: context, backgroundColor: const Color(0xFF0B1018), builder: (_) => _CaptchaSheet(action));
  return token == null || token.isEmpty ? null : token;
}

class _CaptchaSheet extends StatefulWidget {
  const _CaptchaSheet(this.action);
  final String action;
  @override
  State<_CaptchaSheet> createState() => _CaptchaSheetState();
}

class _CaptchaSheetState extends State<_CaptchaSheet> {
  late final WebViewController _web;
  bool _done = false;

  void _close(String? token) {
    if (_done || !mounted) return;
    _done = true;
    Navigator.of(context).pop(token);
  }

  @override
  void initState() {
    super.initState();
    final page = Uri.parse('$_page/captcha.html').replace(queryParameters: {'action': widget.action});
    _web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFF0B1018))
      ..addJavaScriptChannel('PVCaptcha', onMessageReceived: (m) => _close(m.message))
      ..setNavigationDelegate(NavigationDelegate(
        // Rien d'autre que la page de vérification et le cadre de Cloudflare.
        onNavigationRequest: (r) {
          final u = Uri.tryParse(r.url);
          final ok = u?.scheme == 'https' && (u!.host == page.host || u.host == 'challenges.cloudflare.com');
          return ok || r.url == 'about:blank' || r.url == 'about:srcdoc' ? NavigationDecision.navigate : NavigationDecision.prevent;
        },
        onWebResourceError: (e) {
          if (e.isForMainFrame ?? false) _close(null);
        },
      ))
      ..loadRequest(page);
  }

  @override
  Widget build(BuildContext context) => SafeArea(child: SizedBox(height: 220, child: WebViewWidget(controller: _web)));
}

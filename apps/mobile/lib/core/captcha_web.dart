import 'dart:js_interop';

import 'package:flutter/widgets.dart';

@JS('pvCaptcha')
external JSPromise<JSString> _captcha(JSString action);

/// Sans effet sur le web : la vérification s'affiche dans la page.
final captchaNavigator = GlobalKey<NavigatorState>();

/// Jeton Turnstile à usage unique, ou null : c'est le serveur qui refuse alors.
Future<String?> captchaToken(String action) async {
  try {
    final token = (await _captcha(action.toJS).toDart).toDart;
    return token.isEmpty ? null : token;
  } catch (_) {
    return null;
  }
}

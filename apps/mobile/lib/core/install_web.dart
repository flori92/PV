import 'dart:js_interop';

@JS('pvCanPrompt')
external JSBoolean? _canPrompt();
@JS('pvPrompt')
external JSPromise<JSString>? _prompt();
@JS('pvStandalone')
external JSBoolean? _standalone();
@JS('pvIOS')
external JSBoolean? _ios();

// Les appels sont protégés : la page du back-office n'a pas le script d'installation.
bool _safe(bool Function() f) {
  try {
    return f();
  } catch (_) {
    return false;
  }
}

/// Vrai dans un navigateur, faux une fois l'app ouverte depuis l'écran d'accueil.
bool get installable {
  try {
    return _standalone() != null && !_standalone()!.toDart;
  } catch (_) {
    return false;
  }
}

bool get canPrompt => _safe(() => _canPrompt()?.toDart ?? false);
bool get isIOS => _safe(() => _ios()?.toDart ?? false);

Future<bool> promptInstall() async {
  try {
    return (await _prompt()?.toDart)?.toDart == 'accepted';
  } catch (_) {
    return false;
  }
}

/// Hors navigateur : l'app est déjà installée.
bool get installable => false;
bool get canPrompt => false;
bool get isIOS => false;
Future<bool> promptInstall() async => false;

import 'dart:js_interop';

@JS('pvPushSupported')
external JSBoolean _supported();
@JS('pvPushSet')
external JSPromise<JSString> _configure(JSString key);
bool get web => true;
bool get supported {
  try { return _supported().toDart; } catch (_) { return false; }
}
Future<String> configure(String key) async => (await _configure(key.toJS).toDart).toDart;

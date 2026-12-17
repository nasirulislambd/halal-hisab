/// The web version's Google sign-in ([WebAuth]); an empty stand-in in the phone and
/// computer apps.
library;

export 'web_auth_stub.dart' if (dart.library.js_interop) 'web_auth_web.dart';

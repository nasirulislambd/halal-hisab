/// The computer app's Google sign-in ([DesktopAuth]); an empty stand-in on the web,
/// which cannot use dart:ffi / dart:io (the web version signs in with [WebAuth]).
library;

export 'desktop_auth.dart' if (dart.library.js_interop) 'desktop_auth_stub.dart';

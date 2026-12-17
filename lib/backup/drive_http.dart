/// Sends one HTTP request for the Drive client: dart:io in the phone and computer apps,
/// the browser's fetch() in the web version.
library;

export 'drive_http_io.dart' if (dart.library.js_interop) 'drive_http_web.dart';

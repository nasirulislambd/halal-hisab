/// Saving and sharing files the app made (backups, CSV, reports): the phone and
/// computer apps use real files; the web version hands them to the browser.
library;

export 'files_io.dart' if (dart.library.js_interop) 'files_web.dart';

/// Remembers the app's Light / Dark choice where the web version's loading screen can read
/// it before the app starts (web/boot.js). Does nothing in the phone and computer apps.
library;

export 'theme_memory_io.dart' if (dart.library.js_interop) 'theme_memory_web.dart';

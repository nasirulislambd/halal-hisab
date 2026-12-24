/// Is the web version running from the Home Screen (installed), and on which kind of device?
/// The phone and computer apps are always "installed".
library;

export 'install_state_io.dart' if (dart.library.js_interop) 'install_state_web.dart';

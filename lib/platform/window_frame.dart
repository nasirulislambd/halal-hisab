/// The Windows app's own title bar: taller than Windows' standard one, like Chrome's or
/// File Explorer's. Nothing changes in the phone app and the web version.
library;

export 'window_frame_io.dart' if (dart.library.js_interop) 'window_frame_web.dart';

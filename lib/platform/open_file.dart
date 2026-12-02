import 'dart:io';

/// Opens a saved file with its usual program (Windows app: the PDF viewer, Excel…).
Future<void> openWithDefaultApp(String path) async {
  try {
    if (Platform.isWindows) {
      await Process.run('rundll32', ['url.dll,FileProtocolHandler', path]);
    } else if (Platform.isMacOS) {
      await Process.run('open', [path]);
    } else if (Platform.isLinux) {
      await Process.run('xdg-open', [path]);
    }
  } catch (_) {
    // nothing else to do: the file is saved anyway
  }
}

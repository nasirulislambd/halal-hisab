import 'dart:io';

/// The full path of a Windows program in System32. Starting it by name alone would
/// first look in the app's own folder and the current folder, where another file with
/// the same name could be waiting (for example in Downloads, next to the portable app).
String windowsTool(String exe) {
  final root = Platform.environment['SystemRoot'] ?? Platform.environment['windir'] ?? r'C:\Windows';
  return '$root\\System32\\$exe';
}

/// Opens a saved file with its usual program (Windows app: the PDF viewer, Excel…).
Future<void> openWithDefaultApp(String path) async {
  try {
    if (Platform.isWindows) {
      await Process.run(windowsTool('rundll32.exe'), ['url.dll,FileProtocolHandler', path]);
    } else if (Platform.isMacOS) {
      await Process.run('open', [path]);
    } else if (Platform.isLinux) {
      await Process.run('xdg-open', [path]);
    }
  } catch (_) {
    // nothing else to do: the file is saved anyway
  }
}

import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Opens the share sheet with the file (phone app).
Future<void> shareFile(String name, Uint8List bytes, String mime, {String? subject}) async {
  final dir = await getTemporaryDirectory();
  final f = File(p.join(dir.path, name));
  await f.writeAsBytes(bytes, flush: true);
  await SharePlus.instance.share(
    ShareParams(
      files: [XFile(f.path, mimeType: mime)],
      subject: subject,
    ),
  );
}

/// Asks where to save and saves. Returns the saved file's path, or null if canceled.
Future<String?> saveFile(String name, Uint8List bytes, String mime, {required String dialogTitle}) async {
  final saved = await FilePicker.saveFile(dialogTitle: dialogTitle, fileName: name, bytes: bytes, mimeType: mime);
  return saved?.toFilePath();
}


/// Keeps a copy of [content] inside the app's own storage (a safety copy before a
/// restore replaces everything).
Future<void> keepSafetyCopy(String name, String content) async {
  final dir = await getApplicationDocumentsDirectory();
  await File(p.join(dir.path, name)).writeAsString(content);
}

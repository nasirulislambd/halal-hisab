import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

web.File _file(String name, Uint8List bytes, String mime) =>
    web.File([bytes.toJS].toJS, name, web.FilePropertyBag(type: mime));

/// Opens the device's share sheet with the file (iPhone: Save to Files, AirDrop, apps…).
/// Falls back to a download where the browser cannot share files.
///
/// Must run straight from a tap (browsers allow sharing only then), so nothing is
/// awaited before navigator.share().
Future<void> shareFile(String name, Uint8List bytes, String mime, {String? subject}) async {
  final f = _file(name, bytes, mime);
  final data = web.ShareData(files: [f].toJS, title: subject ?? name);
  var canShare = false;
  try {
    canShare = web.window.navigator.canShare(data);
  } catch (_) {}
  if (!canShare) {
    _download(name, bytes, mime);
    return;
  }
  try {
    await web.window.navigator.share(data).toDart;
  } catch (e) {
    // AbortError = the user closed the share sheet: nothing to do.
    if (!'$e'.contains('AbortError')) _download(name, bytes, mime);
  }
}

/// Downloads the file (iPhone: Safari asks, then it goes to Files → Downloads).
/// Returns the file name (there is no path on the web).
Future<String?> saveFile(String name, Uint8List bytes, String mime, {required String dialogTitle}) async {
  _download(name, bytes, mime);
  return name;
}

void _download(String name, Uint8List bytes, String mime) {
  final blob = web.Blob([bytes.toJS].toJS, web.BlobPropertyBag(type: mime));
  final url = web.URL.createObjectURL(blob);
  final a = web.HTMLAnchorElement()
    ..href = url
    ..download = name
    ..style.display = 'none';
  web.document.body?.append(a);
  a.click();
  a.remove();
  // Give the browser time to start the download before the address is freed.
  Future<void>.delayed(const Duration(minutes: 1), () => web.URL.revokeObjectURL(url));
}

/// The web version keeps the safety copy in the browser's storage for this site
/// (best effort: very large data may not fit).
Future<void> keepSafetyCopy(String name, String content) async {
  try {
    web.window.localStorage.setItem('hh_safety_$name', content);
  } catch (_) {}
}

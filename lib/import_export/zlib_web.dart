import 'dart:typed_data';

import 'package:archive/archive.dart' as a;

/// zlib for the web version (the browser has no dart:io): pure Dart from package:archive.
Uint8List inflate(
  Uint8List data, {
  required bool raw,
  required bool lenient,
  required int max,
  required Exception Function() tooBig,
}) {
  final out = a.OutputMemoryStream();
  try {
    const a.ZLibDecoder().decodeStream(
      a.InputMemoryStream(data),
      out,
      raw: raw,
      throwOnError: !lenient,
      maxOutputSize: max,
    );
  } on a.ArchiveLimitException {
    throw tooBig();
  } catch (_) {
    if (!lenient) rethrow;
  }
  return out.getBytes();
}

Uint8List deflate(List<int> data, {required bool raw, required int level}) =>
    raw ? a.Deflate(data, level: level).getBytes() : const a.ZLibEncoder().encodeBytes(data, level: level);

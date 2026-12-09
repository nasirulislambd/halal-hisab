import 'dart:typed_data';

import 'zlib_io.dart' if (dart.library.js_interop) 'zlib_web.dart' as z;

/// Unpacks zlib / deflate data (inside .xlsx and .pdf files) with a size limit, so a
/// tiny file that unpacks to gigabytes (a "zip bomb") cannot freeze or crash the app.
const maxInflatedBytes = 64 * 1024 * 1024;

class InflateTooBig implements Exception {
  @override
  String toString() => 'The file unpacks to more than ${maxInflatedBytes ~/ (1024 * 1024)} MB';
}

/// [raw]: deflate without the zlib header (zip / xlsx). [lenient]: on damaged data
/// keep what could be read instead of failing (PDF streams).
Uint8List inflateCapped(Uint8List data, {bool raw = false, bool lenient = false, int max = maxInflatedBytes}) =>
    z.inflate(data, raw: raw, lenient: lenient, max: max, tooBig: InflateTooBig.new);

/// Packs data with deflate ([raw]: without the zlib header, as inside zip / xlsx files).
Uint8List deflateBytes(List<int> data, {bool raw = false, int level = 6}) => z.deflate(data, raw: raw, level: level);

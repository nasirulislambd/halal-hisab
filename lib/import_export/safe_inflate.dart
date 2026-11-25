import 'dart:io' show ZLibDecoder;
import 'dart:math' as math;
import 'dart:typed_data';

/// Unpacks zlib / deflate data (inside .xlsx and .pdf files) with a size limit, so a
/// tiny file that unpacks to gigabytes (a "zip bomb") cannot freeze or crash the app.
const maxInflatedBytes = 64 * 1024 * 1024;

class InflateTooBig implements Exception {
  @override
  String toString() => 'The file unpacks to more than ${maxInflatedBytes ~/ (1024 * 1024)} MB';
}

/// [raw]: deflate without the zlib header (zip / xlsx). [lenient]: on damaged data
/// keep what could be read instead of failing (PDF streams).
Uint8List inflateCapped(Uint8List data, {bool raw = false, bool lenient = false, int max = maxInflatedBytes}) {
  final out = _CappedSink(max);
  try {
    final sink = ZLibDecoder(raw: raw).startChunkedConversion(out);
    for (var i = 0; i < data.length; i += 16384) {
      sink.add(Uint8List.sublistView(data, i, math.min(data.length, i + 16384)));
    }
    sink.close();
  } on InflateTooBig {
    rethrow;
  } catch (_) {
    if (!lenient) rethrow;
  }
  return out.builder.takeBytes();
}

class _CappedSink implements Sink<List<int>> {
  _CappedSink(this.max);
  final int max;
  final builder = BytesBuilder(copy: false);

  @override
  void add(List<int> data) {
    if (builder.length + data.length > max) throw InflateTooBig();
    builder.add(data);
  }

  @override
  void close() {}
}

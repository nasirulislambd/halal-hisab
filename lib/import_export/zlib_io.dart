import 'dart:io' show ZLibDecoder, ZLibEncoder;
import 'dart:math' as math;
import 'dart:typed_data';

/// zlib for the phone and the computer: dart:io's own (native, fast) one.
Uint8List inflate(
  Uint8List data, {
  required bool raw,
  required bool lenient,
  required int max,
  required Exception Function() tooBig,
}) {
  final out = _CappedSink(max, tooBig);
  try {
    final sink = ZLibDecoder(raw: raw).startChunkedConversion(out);
    for (var i = 0; i < data.length; i += 16384) {
      sink.add(Uint8List.sublistView(data, i, math.min(data.length, i + 16384)));
    }
    sink.close();
  } on _TooBig {
    throw tooBig();
  } catch (_) {
    if (!lenient) rethrow;
  }
  return out.builder.takeBytes();
}

Uint8List deflate(List<int> data, {required bool raw, required int level}) =>
    Uint8List.fromList(ZLibEncoder(raw: raw, level: level).convert(data));

class _TooBig implements Exception {}

class _CappedSink implements Sink<List<int>> {
  _CappedSink(this.max, this.tooBig);
  final int max;
  final Exception Function() tooBig;
  final builder = BytesBuilder(copy: false);

  @override
  void add(List<int> data) {
    if (builder.length + data.length > max) throw _TooBig();
    builder.add(data);
  }

  @override
  void close() {}
}

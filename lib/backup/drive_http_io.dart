import 'dart:io';
import 'dart:typed_data';

/// HTTP for the phone and computer apps (dart:io).
class DriveHttp {
  DriveHttp() : _http = HttpClient()..connectionTimeout = const Duration(seconds: 20);
  final HttpClient _http;

  /// Returns (status, body). Throws on network problems.
  Future<(int, Uint8List)> send(String method, Uri url, Map<String, String> headers, List<int>? body) async {
    final req = await _http.openUrl(method, url);
    headers.forEach(req.headers.set);
    if (body != null) {
      req.contentLength = body.length;
      req.add(body);
    }
    final res = await req.close().timeout(const Duration(seconds: 60));
    final b = BytesBuilder(copy: false);
    await for (final chunk in res) {
      b.add(chunk);
    }
    return (res.statusCode, b.takeBytes());
  }

  void close() => _http.close(force: true);
}

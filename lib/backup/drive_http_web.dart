import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

/// HTTP for the web version: the browser's fetch(). Google's Drive API allows calls from
/// web pages (CORS) with the access token in the Authorization header.
class DriveHttp {
  final _aborts = <web.AbortController>{};

  /// Returns (status, body). Throws on network problems.
  Future<(int, Uint8List)> send(String method, Uri url, Map<String, String> headers, List<int>? body) async {
    final abort = web.AbortController();
    _aborts.add(abort);
    final timer = Timer(const Duration(seconds: 60), () => abort.abort());
    try {
      final h = web.Headers();
      headers.forEach((k, v) => h.set(k, v));
      final init = web.RequestInit(
        method: method,
        headers: h,
        signal: abort.signal,
        cache: 'no-store',
        body: body == null ? null : (body is Uint8List ? body : Uint8List.fromList(body)).toJS,
      );
      final res = await web.window.fetch(url.toString().toJS, init).toDart;
      final buf = await res.arrayBuffer().toDart;
      return (res.status, buf.toDart.asUint8List());
    } finally {
      timer.cancel();
      _aborts.remove(abort);
    }
  }

  void close() {
    for (final a in _aborts.toList()) {
      a.abort();
    }
    _aborts.clear();
  }
}

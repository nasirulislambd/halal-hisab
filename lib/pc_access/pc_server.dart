import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../data/models.dart';
import '../l10n/lang.dart';
import '../state/app_state.dart';

/// "Use from PC": a small web server that runs inside the app, only while the
/// user has it switched on.
///
/// A computer on the same WiFi opens `http://<phone address>:8080`, types the
/// 4-digit code shown on the phone, and gets a web page to see, add, edit and
/// delete entries. Every change goes through [AppState], so it is saved straight
/// into the phone's own database and the phone screen updates at once.
///
/// Safety:
/// * Only devices on the local network are answered (private addresses such as
///   192.168.x.x / 10.x.x.x). Nothing is ever sent to the internet.
/// * Without the right code nothing can be read. After [maxWrongTries] wrong
///   codes a new code is made, so guessing does not work.
/// * The code and every paired computer are forgotten when the server stops.
///   It stops when the switch is turned off, when the app closes, and after
///   [idleTimeout] with no use.
class PcServer extends ChangeNotifier {
  PcServer._(this.state, this._loadAsset, this._allowLoopback);

  /// For tests: a server whose assets come from [loadAsset] and which also
  /// answers this computer (127.0.0.1).
  @visibleForTesting
  factory PcServer.forTest(AppState state, Future<List<int>> Function(String path) loadAsset) =>
      PcServer._(state, loadAsset, true);

  static final _instances = Expando<PcServer>();

  /// The one server for the app.
  static PcServer of(AppState state) => _instances[state] ??= PcServer._(state, _bundleAsset, false);

  static Future<List<int>> _bundleAsset(String path) async {
    final data = await rootBundle.load(path);
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  }

  final AppState state;
  final Future<List<int>> Function(String path) _loadAsset;
  final bool _allowLoopback;

  static const defaultPort = 8080;
  static const maxWrongTries = 5;
  static const idleTimeout = Duration(minutes: 30);

  HttpServer? _server;
  String? _address;
  String _code = '';
  final _tokens = <String>{};
  int _wrongTries = 0;
  int _rev = 0;
  Timer? _idle;
  final _rng = Random.secure();

  /// Why the last start failed (null = no problem).
  String? error;

  bool get running => _server != null;

  /// Phone address on the WiFi, for example "192.168.1.7".
  String? get address => _address;
  int get port => _server?.port ?? defaultPort;

  /// What to type in the computer's browser.
  String get url => 'http://${_address ?? 'localhost'}:$port';

  /// 4-digit pairing code.
  String get code => _code;

  /// How many computers are paired right now.
  int get pairedCount => _tokens.length;

  // ---------------- start / stop ----------------

  /// Starts the server. Returns false (and sets [error]) when it could not start.
  Future<bool> start({int port = defaultPort}) async {
    if (running) return true;
    error = null;
    final ip = _allowLoopback ? '127.0.0.1' : await findWifiAddress();
    if (ip == null) {
      error = 'no_wifi';
      notifyListeners();
      return false;
    }
    HttpServer? server;
    // Try 8080 first, then a few others in case something else uses it.
    for (final p in [port, port + 1, port + 2, port + 3, if (port != 0) 0]) {
      try {
        server = await HttpServer.bind(_allowLoopback ? InternetAddress.loopbackIPv4 : InternetAddress.anyIPv4, p);
        break;
      } on SocketException {
        continue;
      }
    }
    if (server == null) {
      error = 'port';
      notifyListeners();
      return false;
    }
    server.autoCompress = true;
    server.idleTimeout = const Duration(seconds: 20);
    _server = server;
    _address = ip;
    _newCode();
    state.addListener(_onDataChanged);
    _touch();
    server.listen(_handle, onError: (_) {});
    notifyListeners();
    return true;
  }

  Future<void> stop() async {
    final s = _server;
    if (s == null) return;
    _server = null;
    _idle?.cancel();
    _idle = null;
    _tokens.clear();
    _code = '';
    state.removeListener(_onDataChanged);
    notifyListeners();
    await s.close(force: true);
  }

  /// Makes a new code and disconnects every paired computer.
  void resetCode() {
    _tokens.clear();
    _newCode();
    notifyListeners();
  }

  void _newCode() {
    var c = _code;
    while (c == _code) {
      c = (1000 + _rng.nextInt(9000)).toString();
    }
    _code = c;
    _wrongTries = 0;
  }

  void _onDataChanged() => _rev++;

  void _touch() {
    _idle?.cancel();
    _idle = Timer(idleTimeout, stop);
  }

  /// The phone's address on the WiFi (or on its own hotspot). null when there is none.
  static Future<String?> findWifiAddress() async {
    List<NetworkInterface> list;
    try {
      list = await NetworkInterface.list(type: InternetAddressType.IPv4);
    } catch (_) {
      return null;
    }
    int rank(NetworkInterface i) {
      final n = i.name.toLowerCase();
      if (n.startsWith('wlan')) return 0; // WiFi
      if (n.startsWith('ap') || n.startsWith('swlan') || n.contains('softap')) return 1; // phone hotspot
      if (n.startsWith('eth')) return 2;
      if (n.startsWith('rmnet') || n.startsWith('ccmni') || n.startsWith('tun')) return 9; // mobile data / VPN
      return 5;
    }

    final found = <(int, String)>[];
    for (final i in list) {
      for (final a in i.addresses) {
        if (isLocalNetwork(a) && !a.isLoopback) found.add((rank(i), a.address));
      }
    }
    found.sort((a, b) => a.$1.compareTo(b.$1));
    return found.where((f) => f.$1 < 9).firstOrNull?.$2;
  }

  /// true for addresses that can only exist inside a home network.
  static bool isLocalNetwork(InternetAddress a) {
    if (a.type != InternetAddressType.IPv4) {
      return a.isLinkLocal;
    }
    final b = a.rawAddress;
    return b[0] == 10 ||
        (b[0] == 172 && b[1] >= 16 && b[1] <= 31) ||
        (b[0] == 192 && b[1] == 168) ||
        (b[0] == 169 && b[1] == 254);
  }

  // ---------------- requests ----------------

  Future<void> _handle(HttpRequest req) async {
    final res = req.response;
    try {
      final remote = req.connectionInfo?.remoteAddress;
      final allowed = remote != null && (isLocalNetwork(remote) || (_allowLoopback && remote.isLoopback));
      if (!allowed) {
        res.statusCode = HttpStatus.forbidden;
        await res.close();
        return;
      }
      _touch();
      res.headers
        ..set('Cache-Control', 'no-store')
        ..set('X-Content-Type-Options', 'nosniff')
        ..set('X-Frame-Options', 'DENY')
        ..set('Referrer-Policy', 'no-referrer');

      final path = req.uri.path;
      if (!path.startsWith('/api/')) {
        await _static(req, path);
        return;
      }
      if (path == '/api/pair' && req.method == 'POST') {
        await _pair(req);
        return;
      }
      final token = req.headers.value('x-token');
      if (token == null || !_tokens.contains(token)) {
        await _json(res, {'error': 'not_paired'}, status: HttpStatus.unauthorized);
        return;
      }
      await _api(req, path);
    } catch (e) {
      try {
        await _json(res, {'error': 'server', 'message': '$e'}, status: HttpStatus.internalServerError);
      } catch (_) {}
    }
  }

  static const _files = {
    '/': ('assets/web/index.html', 'text/html; charset=utf-8'),
    '/index.html': ('assets/web/index.html', 'text/html; charset=utf-8'),
    '/logo.png': ('assets/brand/logo_mark.png', 'image/png'),
    '/fonts/inter-400.ttf': ('assets/fonts/Inter-Latin-400.ttf', 'font/ttf'),
    '/fonts/inter-600.ttf': ('assets/fonts/Inter-Latin-600.ttf', 'font/ttf'),
    '/fonts/inter-700.ttf': ('assets/fonts/Inter-Latin-700.ttf', 'font/ttf'),
    '/fonts/montserrat-800.ttf': ('assets/fonts/Montserrat-Latin-800.ttf', 'font/ttf'),
    '/fonts/hind-400.ttf': ('assets/fonts/HindSiliguri-Bengali-400.ttf', 'font/ttf'),
    '/fonts/hind-600.ttf': ('assets/fonts/HindSiliguri-Bengali-600.ttf', 'font/ttf'),
  };

  Future<void> _static(HttpRequest req, String path) async {
    final res = req.response;
    final f = _files[path];
    if (f == null || req.method != 'GET') {
      res.statusCode = HttpStatus.notFound;
      await res.close();
      return;
    }
    final bytes = await _loadAsset(f.$1);
    res.headers.contentType = ContentType.parse(f.$2);
    if (f.$2.startsWith('font/') || f.$2.startsWith('image/')) {
      res.headers.set('Cache-Control', 'max-age=86400');
    }
    res.add(bytes);
    await res.close();
  }

  Future<void> _pair(HttpRequest req) async {
    final body = await _body(req);
    final given = '${body['code'] ?? ''}'.trim();
    if (given.isNotEmpty && given == _code) {
      final token = List.generate(24, (_) => _rng.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
      _tokens.add(token);
      _wrongTries = 0;
      notifyListeners();
      await _json(req.response, {'token': token, ..._settings()});
      return;
    }
    _wrongTries++;
    if (_wrongTries >= maxWrongTries) {
      // Too many guesses: this code is finished. The phone shows the new one.
      _newCode();
      notifyListeners();
      await _json(req.response, {'error': 'new_code'}, status: HttpStatus.tooManyRequests);
      return;
    }
    await _json(req.response, {
      'error': 'wrong_code',
      'triesLeft': maxWrongTries - _wrongTries,
    }, status: HttpStatus.forbidden);
  }

  Map<String, Object?> _settings() => {'lang': Lang.isBn ? 'bn' : 'en', 'bnDigits': Lang.bnDigits};

  Future<void> _api(HttpRequest req, String path) async {
    final res = req.response;
    final m = req.method;
    final seg = path.substring(5).split('/'); // after "/api/"

    // GET /api/rev  (the page asks every few seconds whether anything changed)
    if (m == 'GET' && path == '/api/rev') return _json(res, {'rev': _rev, ..._settings()});

    // GET /api/data
    if (m == 'GET' && path == '/api/data') return _json(res, _data());

    // POST /api/bye  (forget this computer)
    if (m == 'POST' && path == '/api/bye') {
      _tokens.remove(req.headers.value('x-token'));
      notifyListeners();
      return _json(res, {'ok': true});
    }

    if (seg.first == 'txns') {
      // POST /api/txns/delete {ids: [..]}
      if (m == 'POST' && seg.length == 2 && seg[1] == 'delete') {
        final body = await _body(req);
        final ids = (body['ids'] as List? ?? const []).whereType<int>().toSet();
        var n = 0;
        for (final id in ids) {
          if (await state.deleteTxn(id) != null) n++;
        }
        return _json(res, {'deleted': n, 'rev': _rev});
      }
      // POST /api/txns
      if (m == 'POST' && seg.length == 1) {
        final body = await _body(req);
        final t = _readTxn(body, null);
        if (t == null) return _bad(res);
        final saved = await state.addTxn(t);
        return _json(res, {'txn': _txnJson(saved), 'rev': _rev});
      }
      // PUT /api/txns/<id>
      if (m == 'PUT' && seg.length == 2) {
        final id = int.tryParse(seg[1]);
        final old = state.allTransactions.where((t) => t.id == id).firstOrNull;
        if (old == null) return _json(res, {'error': 'not_found'}, status: HttpStatus.notFound);
        final t = _readTxn(await _body(req), old);
        if (t == null) return _bad(res);
        await state.updateTxn(t);
        return _json(res, {'txn': _txnJson(t), 'rev': _rev});
      }
    }

    if (seg.first == 'categories') {
      // POST /api/categories {name}
      if (m == 'POST' && seg.length == 1) {
        final name = _name((await _body(req))['name']);
        if (name == null) return _bad(res);
        final c = await state.addCategory(name);
        return _json(res, {'category': _catJson(c), 'rev': _rev});
      }
      final id = seg.length == 2 ? int.tryParse(seg[1]) : null;
      final cat = id == null ? null : state.categoryById[id];
      if (cat == null) return _json(res, {'error': 'not_found'}, status: HttpStatus.notFound);
      // PUT /api/categories/<id> {name}
      if (m == 'PUT') {
        final name = _name((await _body(req))['name']);
        if (name == null) return _bad(res);
        final same = state.findCategoryByName(name);
        if (same != null && same.id != cat.id) {
          return _json(res, {'error': 'exists'}, status: HttpStatus.conflict);
        }
        await state.updateCategory(cat.copyWith(name: name));
        return _json(res, {'category': _catJson(state.categoryById[cat.id]!), 'rev': _rev});
      }
      // DELETE /api/categories/<id>  (only when no entry uses it)
      if (m == 'DELETE') {
        final ok = await state.deleteCategory(cat.id!);
        if (!ok) return _json(res, {'error': 'in_use'}, status: HttpStatus.conflict);
        return _json(res, {'ok': true, 'rev': _rev});
      }
    }

    return _json(res, {'error': 'not_found'}, status: HttpStatus.notFound);
  }

  Map<String, Object?> _data() => {
    'rev': _rev,
    ..._settings(),
    'categories': [for (final c in state.categories) _catJson(c)],
    'txns': [for (final t in state.allTransactions) _txnJson(t)],
  };

  Map<String, Object?> _catJson(TxCategory c) => {
    'id': c.id,
    'name': c.name,
    'color': c.color,
    'archived': c.archived,
    'count': state.usage[c.id] ?? 0,
  };

  static Map<String, Object?> _txnJson(Txn t) => {
    'id': t.id,
    'type': t.type == TxType.credit ? 'credit' : 'debit',
    'amount': t.amount,
    'time': t.dateTime.millisecondsSinceEpoch,
    'cat': t.categoryId,
    'note': t.note,
  };

  /// A new entry (old == null) or the edited [old] one. null when something is wrong.
  Txn? _readTxn(Map<String, Object?> b, Txn? old) {
    final type = switch (b['type']) {
      'credit' => TxType.credit,
      'debit' => TxType.debit,
      _ => null,
    };
    final amount = b['amount'];
    final time = b['time'];
    final cat = b['cat'];
    final note = b['note'] is String ? (b['note'] as String).trim() : '';
    if (type == null || amount is! int || amount <= 0 || amount > 100000000000000) return null;
    if (time is! int || cat is! int || !state.categoryById.containsKey(cat)) return null;
    if (note.length > 1000) return null;
    final when = DateTime.fromMillisecondsSinceEpoch(time);
    if (when.year < 1970 || when.year > 2200) return null;
    if (old != null) {
      return old.copyWith(type: type, amount: amount, dateTime: when, categoryId: cat, note: note);
    }
    return Txn(
      type: type,
      amount: amount,
      dateTime: when,
      categoryId: cat,
      note: note,
      source: 'pc',
      createdAt: DateTime.now(),
    );
  }

  static String? _name(Object? v) {
    if (v is! String) return null;
    final s = v.trim();
    return s.isEmpty || s.length > 60 ? null : s;
  }

  static Future<Map<String, Object?>> _body(HttpRequest req) async {
    final bytes = <int>[];
    await for (final chunk in req) {
      bytes.addAll(chunk);
      if (bytes.length > 64 * 1024) throw const FormatException('too big');
    }
    if (bytes.isEmpty) return {};
    final v = jsonDecode(utf8.decode(bytes));
    return v is Map<String, Object?> ? v : {};
  }

  static Future<void> _bad(HttpResponse res) => _json(res, {'error': 'bad_request'}, status: HttpStatus.badRequest);

  static Future<void> _json(HttpResponse res, Object body, {int status = HttpStatus.ok}) async {
    res.statusCode = status;
    res.headers.contentType = ContentType.json;
    res.write(jsonEncode(body));
    await res.close();
  }
}

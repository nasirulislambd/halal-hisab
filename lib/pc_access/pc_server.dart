import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../data/models.dart';
import '../l10n/lang.dart';
import '../state/app_state.dart';

/// "Use from PC": a small web server that runs inside the app.
///
/// A computer on the same WiFi opens `http://<phone address>:8080`, types the
/// 4-digit code shown on the phone, and gets a web page to see, add, edit and
/// delete entries. Every change goes through [AppState], so it is saved straight
/// into the phone's own database and the phone screen updates at once.
///
/// When it runs:
/// * The switch on the "Use from PC" screen is remembered. While it is on, the server
///   listens whenever the app is open, so a computer can connect with the code.
/// * Once a computer is connected, the app keeps serving it in the background, even
///   after the app is closed (Android shows a small notification with a Disconnect
///   button). See `PcService.kt`.
/// * When the last computer disconnects (Disconnect on the page or in the
///   notification, or [pcIdle] without hearing from it) the background part stops.
///   If the app is not open at that moment the server stops too, so nothing runs in
///   the background when no computer is using it.
///
/// Safety:
/// * Only devices on the local network are answered (private addresses such as
///   192.168.x.x / 10.x.x.x). Nothing is ever sent to the internet.
/// * Without the right code nothing can be read. The code changes every
///   [codeLifetime]; a computer that is already connected stays connected, a new or
///   returning one needs the current code. After [maxWrongTries] wrong codes a new
///   code is made at once, so guessing does not work.
/// * The codes and every paired computer are forgotten when the server stops.
class PcServer extends ChangeNotifier {
  PcServer._(this.state, this._loadAsset, this._allowLoopback, this._native) {
    _native?.setMethodCallHandler((call) async {
      // The notification's Disconnect button.
      if (call.method == 'disconnectAll') disconnectAll();
      return null;
    });
  }

  /// For tests: a server whose assets come from [loadAsset], which also answers this
  /// computer (127.0.0.1) and has no Android parts.
  @visibleForTesting
  factory PcServer.forTest(AppState state, Future<List<int>> Function(String path) loadAsset) =>
      PcServer._(state, loadAsset, true, null);

  static final _instances = Expando<PcServer>();

  /// The one server for the app.
  static PcServer of(AppState state) =>
      _instances[state] ??= PcServer._(state, _bundleAsset, false, const MethodChannel('halal_hisab/pc'));

  static Future<List<int>> _bundleAsset(String path) async {
    final data = await rootBundle.load(path);
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  }

  final AppState state;
  final Future<List<int>> Function(String path) _loadAsset;
  final bool _allowLoopback;
  final MethodChannel? _native;

  static const defaultPort = 8080;
  static const maxWrongTries = 5;

  /// At most this many computers at the same time.
  static const maxComputers = 5;

  /// A new code is made this often (for new connections only).
  static const codeLifetime = Duration(minutes: 5);

  /// A computer that has not been heard from for this long counts as gone.
  /// (The page checks in every few seconds while it is open.)
  static const pcIdle = Duration(minutes: 10);

  static const _kOn = 'pc_on';

  HttpServer? _server;
  String? _address;
  String _code = '';
  DateTime _codeMadeAt = DateTime.now();
  final _tokens = <String, DateTime>{}; // token -> last heard from
  int _wrongTries = 0;
  int _lockRounds = 0;
  DateTime? _blockedUntil;
  int _rev = 0;

  /// Wrong codes typed since the server started (shown on the phone as a warning).
  int wrongCodeCount = 0;

  /// After many wrong codes, new connections must wait this long.
  Duration? get pairingBlockedFor {
    final b = _blockedUntil;
    if (b == null) return null;
    final left = b.difference(DateTime.now());
    return left.isNegative ? null : left;
  }

  Timer? _codeTimer;
  Timer? _sweep;
  bool _background = false; // PcService is running
  bool _appVisible = true;
  bool _enabled = false;
  final _rng = Random.secure();

  /// Why the last start failed (null = no problem).
  String? error;

  /// The user's switch (remembered).
  bool get enabled => _enabled;

  bool get running => _server != null;

  /// Phone address on the WiFi, for example "192.168.1.7".
  String? get address => _address;
  int get port => _server?.port ?? defaultPort;

  /// What to type in the computer's browser.
  String get url => 'http://${_address ?? 'localhost'}:$port';

  /// 4-digit pairing code.
  String get code => _code;

  /// When the current code is replaced by a new one.
  DateTime get codeExpiresAt => _codeMadeAt.add(codeLifetime);

  /// How many computers are connected right now.
  int get pairedCount => _tokens.length;

  // ---------------- the switch and the app's life ----------------

  /// At app start: turn the server on again if the switch was left on.
  Future<void> restore() async {
    _enabled = await state.db.getMeta(_kOn) == '1';
    if (_enabled) await start();
  }

  /// The switch on the "Use from PC" screen.
  Future<bool> setEnabled(bool on) async {
    _enabled = on;
    await state.db.setMeta(_kOn, on ? '1' : '0');
    if (on) return start();
    await stop();
    return true;
  }

  /// The app went to the background or was closed.
  void appHidden() {
    _appVisible = false;
    // Nobody connected: nothing needs to run in the background.
    if (_tokens.isEmpty) stop();
  }

  /// The app is on screen again.
  void appShown() {
    _appVisible = true;
    if (_enabled && !running) start();
  }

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
    wrongCodeCount = 0;
    _lockRounds = 0;
    _blockedUntil = null;
    _newCode();
    state.addListener(_onDataChanged);
    _sweep = Timer.periodic(const Duration(seconds: 30), (_) => _forgetQuietPcs());
    server.listen(_handle, onError: (_) {});
    notifyListeners();
    return true;
  }

  Future<void> stop() async {
    final s = _server;
    if (s == null) return;
    _server = null;
    _codeTimer?.cancel();
    _sweep?.cancel();
    _tokens.clear();
    _code = '';
    state.removeListener(_onDataChanged);
    _setBackground(false);
    notifyListeners();
    await s.close(force: true);
  }

  /// Makes a new code and disconnects every computer.
  void resetCode() {
    disconnectAll();
  }

  /// Disconnects every computer (they need the new code to come back).
  void disconnectAll() {
    _tokens.clear();
    // Done by the owner on the phone: also lifts a wait caused by wrong codes.
    _blockedUntil = null;
    _lockRounds = 0;
    if (running) _newCode();
    _lastPcGone();
    notifyListeners();
  }

  void _newCode() {
    var c = _code;
    while (c == _code) {
      c = (1000 + _rng.nextInt(9000)).toString();
    }
    _code = c;
    _codeMadeAt = DateTime.now();
    _wrongTries = 0;
    _codeTimer?.cancel();
    _codeTimer = Timer(codeLifetime, () {
      if (!running) return;
      _newCode();
      notifyListeners();
    });
  }

  void _onDataChanged() => _rev++;

  void _forgetQuietPcs() {
    if (_tokens.isEmpty) return;
    final now = DateTime.now();
    _tokens.removeWhere((_, seen) => now.difference(seen) > pcIdle);
    if (_tokens.isEmpty) {
      _lastPcGone();
      notifyListeners();
    }
  }

  void _lastPcGone() {
    _setBackground(false);
    if (!_appVisible) stop();
  }

  /// The Android part that keeps the app alive while a computer is connected.
  void _setBackground(bool on) {
    if (on == _background) return;
    _background = on;
    final n = _native;
    if (n == null) return;
    if (on) {
      n
          .invokeMethod('start', {
            'text': tr('একটি কম্পিউটার যুক্ত আছে', 'A computer is connected'),
            'action': tr('সংযোগ বন্ধ', 'Disconnect'),
          })
          .catchError((_) => null);
    } else {
      n.invokeMethod('stop').catchError((_) => null);
    }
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
      res.headers
        ..set('Cache-Control', 'no-store')
        ..set('X-Content-Type-Options', 'nosniff')
        ..set('X-Frame-Options', 'DENY')
        ..set('Referrer-Policy', 'no-referrer')
        ..set(
          'Content-Security-Policy',
          "default-src 'self'; script-src 'self' 'unsafe-inline'; style-src 'self' 'unsafe-inline'; "
              "img-src 'self' data:; connect-src 'self'; font-src 'self'; frame-ancestors 'none'; "
              "base-uri 'none'; form-action 'none'",
        );

      // Only http://<phone IP>:<port>. A web site that points its own name at the
      // phone's address ("DNS rebinding") is refused, and so is any request sent by
      // a page from another address (checked with the Origin header).
      if (!_sameSite(req)) {
        res.statusCode = HttpStatus.forbidden;
        await res.close();
        return;
      }

      final path = req.uri.path;
      if (!path.startsWith('/api/')) {
        await _static(req, path);
        return;
      }
      // Every API call carries JSON: a plain HTML form from another page cannot send that.
      if ((req.method == 'POST' || req.method == 'PUT') && req.headers.contentType?.mimeType != 'application/json') {
        await _json(res, {'error': 'bad_request'}, status: HttpStatus.unsupportedMediaType);
        return;
      }
      if (path == '/api/pair' && req.method == 'POST') {
        await _pair(req);
        return;
      }
      final token = req.headers.value('x-token');
      if (token == null || !_tokens.containsKey(token)) {
        await _json(res, {'error': 'not_paired'}, status: HttpStatus.unauthorized);
        return;
      }
      _tokens[token] = DateTime.now();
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
    final wait = pairingBlockedFor;
    if (wait != null) {
      await _json(req.response, {'error': 'wait', 'seconds': wait.inSeconds + 1}, status: HttpStatus.tooManyRequests);
      return;
    }
    final body = await _body(req);
    final given = '${body['code'] ?? ''}'.trim();
    if (given.length == 4 && given == _code && _tokens.length < maxComputers) {
      final token = List.generate(32, (_) => _rng.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
      _tokens[token] = DateTime.now();
      _wrongTries = 0;
      _lockRounds = 0;
      _setBackground(true);
      notifyListeners();
      await _json(req.response, {'token': token, ..._settings()});
      return;
    }
    if (given == _code) {
      await _json(req.response, {'error': 'too_many_computers'}, status: HttpStatus.forbidden);
      return;
    }
    _wrongTries++;
    wrongCodeCount++;
    if (_wrongTries >= maxWrongTries) {
      // Too many guesses: this code is finished, and new tries must wait, longer each
      // time (1, 2, 4, 8 ... up to 30 minutes). Guessing 4 digits this way takes years.
      _lockRounds++;
      final mins = min(30, 1 << (_lockRounds - 1));
      _blockedUntil = DateTime.now().add(Duration(minutes: mins));
      _newCode();
      notifyListeners();
      await _json(req.response, {'error': 'wait', 'seconds': mins * 60}, status: HttpStatus.tooManyRequests);
      return;
    }
    notifyListeners();
    await _json(req.response, {
      'error': 'wrong_code',
      'triesLeft': maxWrongTries - _wrongTries,
    }, status: HttpStatus.forbidden);
  }

  bool _sameSite(HttpRequest req) {
    final host = req.headers.host;
    final hostIp = host == null ? null : InternetAddress.tryParse(host);
    if (hostIp == null) return false;
    if (!(isLocalNetwork(hostIp) || (_allowLoopback && hostIp.isLoopback))) return false;
    final origin = req.headers.value('origin');
    if (origin == null) return true;
    final o = Uri.tryParse(origin);
    return o != null && o.scheme == 'http' && o.host == host && (o.hasPort ? o.port : 80) == (req.headers.port ?? 80);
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
      await _json(res, {'ok': true});
      // Answer first: this may stop the server when the app is not open.
      if (_tokens.isEmpty) _lastPcGone();
      notifyListeners();
      return;
    }

    if (seg.first == 'txns') {
      // POST /api/txns/delete {ids: [..]}
      if (m == 'POST' && seg.length == 2 && seg[1] == 'delete') {
        final body = await _body(req);
        final ids = (body['ids'] as List? ?? const []).whereType<int>().take(100000).toSet();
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
        // The page shows a sub-category as "Main › Sub"; only the part after "›" is its own name.
        final (main, sub) = AppState.splitPath(name);
        final own = AppState.cleanName(cat.isSub ? (sub ?? main) : name);
        if (own.isEmpty) return _bad(res);
        final same = state.findChild(cat.parentId, own);
        if (same != null && same.id != cat.id) {
          return _json(res, {'error': 'exists'}, status: HttpStatus.conflict);
        }
        await state.updateCategory(cat.copyWith(name: own));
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
    'name': state.categoryLabel(c), // "Main › Sub" for a sub-category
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

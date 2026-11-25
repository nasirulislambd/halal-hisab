import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:halal_hisab/data/database.dart';
import 'package:halal_hisab/data/models.dart';
import 'package:halal_hisab/pc_access/pc_server.dart';
import 'package:halal_hisab/state/app_state.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory dir;
  late AppState state;
  late PcServer server;
  final client = HttpClient();

  Future<(int, Map<String, dynamic>)> call(String method, String path, {Object? body, String? token}) async {
    final req = await client.openUrl(method, Uri.parse('${server.url}$path'));
    if (token != null) req.headers.set('X-Token', token);
    if (body != null) {
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode(body));
    }
    final res = await req.close();
    final text = await utf8.decodeStream(res);
    return (res.statusCode, text.isEmpty ? <String, dynamic>{} : jsonDecode(text) as Map<String, dynamic>);
  }

  Future<String> pair() async {
    final (status, j) = await call('POST', '/api/pair', body: {'code': server.code});
    expect(status, 200);
    return j['token'] as String;
  }

  setUp(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    dir = await Directory.systemTemp.createTemp('hh_pc');
    await databaseFactory.setDatabasesPath(dir.path);
    state = AppState(await AppDatabase.open());
    await state.load();
    server = PcServer.forTest(state, (path) => File(path).readAsBytes());
    expect(await server.start(port: 0), isTrue);
  });

  tearDown(() async {
    await server.stop();
    await state.db.db.close();
    await dir.delete(recursive: true);
  });

  test('serves the web page and its fonts without a code', () async {
    final req = await client.getUrl(Uri.parse('${server.url}/'));
    final res = await req.close();
    final html = await utf8.decodeStream(res);
    expect(res.statusCode, 200);
    expect(html, contains('Halal Hisab'));
    final font = await (await client.getUrl(Uri.parse('${server.url}/fonts/montserrat-800.ttf'))).close();
    expect(font.statusCode, 200);
    await font.drain<void>();
    final missing = await (await client.getUrl(Uri.parse('${server.url}/../pubspec.yaml'))).close();
    expect(missing.statusCode, 404);
    await missing.drain<void>();
  });

  test('nothing can be read without pairing', () async {
    final (status, _) = await call('GET', '/api/data');
    expect(status, 401);
    final (s2, _) = await call('GET', '/api/data', token: 'made-up');
    expect(s2, 401);
  });

  test('a wrong code is refused; too many wrong codes make a new code and a wait', () async {
    final first = server.code;
    final wrong = first == '1111' ? '2222' : '1111';
    for (var i = 1; i < PcServer.maxWrongTries; i++) {
      final (status, j) = await call('POST', '/api/pair', body: {'code': wrong});
      expect(status, 403);
      expect(j['triesLeft'], PcServer.maxWrongTries - i);
    }
    final (status, j) = await call('POST', '/api/pair', body: {'code': wrong});
    expect(status, 429);
    expect(j['error'], 'wait');
    expect(server.code, isNot(first));
    expect(server.wrongCodeCount, PcServer.maxWrongTries);
    // Even the right (new) code must wait now.
    final (s2, j2) = await call('POST', '/api/pair', body: {'code': server.code});
    expect(s2, 429);
    expect(j2['error'], 'wait');
    // The owner pressing "New code" on the phone lifts the wait.
    server.disconnectAll();
    await pair();
  });

  test('a connected computer stays connected when the code changes', () async {
    final token = await pair();
    server.disconnectAll(); // also makes a new code
    final (s1, _) = await call('GET', '/api/data', token: token);
    expect(s1, 401); // disconnect all really disconnects
    final token2 = await pair();
    final wrong = server.code == '1111' ? '2222' : '1111';
    for (var i = 0; i < PcServer.maxWrongTries; i++) {
      await call('POST', '/api/pair', body: {'code': wrong});
    }
    // The code changed after the wrong tries, but the connected computer still works.
    final (s2, _) = await call('GET', '/api/data', token: token2);
    expect(s2, 200);
  });

  test('requests through another host name or from another site are refused', () async {
    final token = await pair();
    Future<int> raw(String method, String path, Map<String, String> headers, {String? body}) async {
      final req = await client.openUrl(method, Uri.parse('${server.url}$path'));
      headers.forEach(req.headers.set);
      if (body != null) req.write(body);
      final res = await req.close();
      await res.drain<void>();
      return res.statusCode;
    }

    // DNS rebinding: a web site's own name pointing at the phone.
    expect(await raw('GET', '/api/data', {'host': 'evil.example:${server.port}', 'x-token': token}), 403);
    expect(await raw('GET', '/', {'host': 'evil.example'}), 403);
    // A page from another address.
    expect(
      await raw('GET', '/api/data', {'origin': 'http://192.168.1.50:8080', 'x-token': token}),
      403,
    );
    // Same page is fine.
    expect(await raw('GET', '/api/data', {'origin': server.url, 'x-token': token}), 200);
    // A plain form post (not JSON) is refused.
    expect(
      await raw('POST', '/api/pair', {'content-type': 'text/plain'}, body: '{"code":"${server.code}"}'),
      415,
    );
  });

  test('add, edit and delete entries from the PC; the phone state follows', () async {
    final token = await pair();
    expect(server.pairedCount, 1);

    var (status, j) = await call('POST', '/api/categories', body: {'name': 'Bajar'}, token: token);
    expect(status, 200);
    final catId = j['category']['id'] as int;
    expect(state.categories.single.name, 'Bajar');

    final when = DateTime(2026, 11, 20, 9, 30);
    (status, j) = await call(
      'POST',
      '/api/txns',
      body: {'type': 'debit', 'amount': 15050, 'time': when.millisecondsSinceEpoch, 'cat': catId, 'note': 'Rice'},
      token: token,
    );
    expect(status, 200);
    final id = j['txn']['id'] as int;
    final saved = state.allTransactions.single;
    expect(saved.amount, 15050);
    expect(saved.type, TxType.debit);
    expect(saved.dateTime, when);
    expect(saved.note, 'Rice');
    expect(saved.source, 'pc');
    // Saved in the phone's database too, not only in memory.
    expect((await state.db.transactions()).single.note, 'Rice');

    (status, j) = await call(
      'PUT',
      '/api/txns/$id',
      body: {'type': 'credit', 'amount': 20000, 'time': when.millisecondsSinceEpoch, 'cat': catId, 'note': 'Salary'},
      token: token,
    );
    expect(status, 200);
    expect(state.allTransactions.single.type, TxType.credit);
    expect(state.allTransactions.single.note, 'Salary');

    (status, j) = await call('GET', '/api/data', token: token);
    expect((j['txns'] as List).single['amount'], 20000);
    expect((j['categories'] as List).single['count'], 1);

    // A used category cannot be deleted.
    (status, j) = await call('DELETE', '/api/categories/$catId', token: token);
    expect(status, 409);

    (status, j) = await call('POST', '/api/txns/delete', body: {'ids': [id, 9999]}, token: token);
    expect(j['deleted'], 1);
    expect(state.allTransactions, isEmpty);

    (status, j) = await call('DELETE', '/api/categories/$catId', token: token);
    expect(status, 200);
    expect(state.categories, isEmpty);
  });

  test('bad entries are refused', () async {
    final token = await pair();
    final (_, c) = await call('POST', '/api/categories', body: {'name': 'Food'}, token: token);
    final catId = c['category']['id'];
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final body in [
      {'type': 'debit', 'amount': 0, 'time': now, 'cat': catId},
      {'type': 'debit', 'amount': -5, 'time': now, 'cat': catId},
      {'type': 'other', 'amount': 100, 'time': now, 'cat': catId},
      {'type': 'debit', 'amount': 100, 'time': now, 'cat': 12345},
      {'type': 'debit', 'amount': '100', 'time': now, 'cat': catId},
    ]) {
      final (status, _) = await call('POST', '/api/txns', body: body, token: token);
      expect(status, 400, reason: '$body');
    }
    expect(state.allTransactions, isEmpty);
  });

  test('changes made on the phone raise the revision the page watches', () async {
    final token = await pair();
    final (_, a) = await call('GET', '/api/rev', token: token);
    await state.addCategory('Travel');
    final (_, b) = await call('GET', '/api/rev', token: token);
    expect(b['rev'], greaterThan(a['rev'] as int));
  });

  test('stopping forgets the code and every paired computer', () async {
    final token = await pair();
    await server.stop();
    expect(server.running, isFalse);
    expect(server.pairedCount, 0);
    await server.start(port: 0);
    final (status, _) = await call('GET', '/api/data', token: token);
    expect(status, 401);
  });

  test('only local network addresses are allowed', () {
    bool local(String a) => PcServer.isLocalNetwork(InternetAddress(a));
    expect(local('192.168.1.7'), isTrue);
    expect(local('10.0.0.5'), isTrue);
    expect(local('172.20.3.4'), isTrue);
    expect(local('172.32.0.1'), isFalse);
    expect(local('8.8.8.8'), isFalse);
    expect(local('103.4.5.6'), isFalse);
  });
}

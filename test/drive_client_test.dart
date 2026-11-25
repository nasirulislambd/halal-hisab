import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:halal_hisab/backup/drive_backup.dart';
import 'package:halal_hisab/backup/drive_client.dart';

/// A tiny fake of the Drive REST API, enough to check what the client sends.
class FakeDrive {
  late HttpServer server;
  final files = <String, Map<String, dynamic>>{};
  final contents = <String, List<int>>{};
  final log = <String>[];
  var next = 1;

  Uri get api => Uri.parse('http://127.0.0.1:${server.port}/drive/v3/');
  Uri get upload => Uri.parse('http://127.0.0.1:${server.port}/upload/drive/v3/');

  Future<void> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen(_handle);
  }

  Future<void> _handle(HttpRequest req) async {
    final body = await req.fold<List<int>>([], (a, b) => a..addAll(b));
    final path = req.uri.path;
    log.add('${req.method} $path');
    final res = req.response..headers.contentType = ContentType.json;
    if (req.headers.value('authorization') != 'Bearer tok') {
      res.statusCode = 401;
      res.write(
        jsonEncode({
          'error': {'message': 'bad token'},
        }),
      );
      return res.close();
    }
    if (req.method == 'GET' && path.endsWith('/files')) {
      final q = req.uri.queryParameters['q'] ?? '';
      final list = files.values.where((f) {
        if (q.contains("mimeType='application/vnd.google-apps.folder'"))
          return f['mimeType'] == 'application/vnd.google-apps.folder';
        final m = RegExp(r"'([^']+)' in parents").firstMatch(q);
        return m != null && (f['parents'] as List).contains(m.group(1));
      }).toList()..sort((a, b) => (b['createdTime'] as String).compareTo(a['createdTime'] as String));
      res.write(jsonEncode({'files': list}));
    } else if (req.method == 'POST' && path == '/drive/v3/files') {
      final meta = jsonDecode(utf8.decode(body)) as Map<String, dynamic>;
      final id = 'f${next++}';
      files[id] = {...meta, 'id': id, 'parents': <String>[], 'createdTime': DateTime.now().toIso8601String()};
      res.write(jsonEncode({'id': id}));
    } else if (req.method == 'POST' && path.startsWith('/upload/')) {
      final ct = req.headers.contentType!;
      expect(ct.mimeType, 'multipart/related');
      final boundary = ct.parameters['boundary']!;
      final text = utf8.decode(body);
      final parts = text.split('--$boundary');
      final meta = jsonDecode(parts[1].split('\r\n\r\n')[1].trim()) as Map<String, dynamic>;
      final content = parts[2].split('\r\n\r\n').sublist(1).join('\r\n\r\n');
      final id = 'f${next++}';
      final created = DateTime.now().add(Duration(seconds: next)).toIso8601String();
      files[id] = {...meta, 'id': id, 'size': '${content.length - 2}', 'createdTime': created};
      contents[id] = utf8.encode(content.substring(0, content.length - 2));
      res.write(jsonEncode(files[id]));
    } else if (req.method == 'GET' && path.contains('/files/') && req.uri.queryParameters['alt'] == 'media') {
      final id = path.split('/').last;
      res.headers.contentType = ContentType.binary;
      res.add(contents[id]!);
    } else if (req.method == 'GET' && path.contains('/files/')) {
      final id = path.split('/').last;
      if (!files.containsKey(id)) {
        res.statusCode = 404;
        res.write(
          jsonEncode({
            'error': {'message': 'not found'},
          }),
        );
      } else {
        res.write(jsonEncode({'id': id, 'trashed': false}));
      }
    } else if (req.method == 'DELETE') {
      files.remove(path.split('/').last);
      res.statusCode = 204;
    } else if (path.endsWith('/about')) {
      res.write(
        jsonEncode({
          'user': {'emailAddress': 'someone@example.com'},
        }),
      );
    } else {
      res.statusCode = 400;
    }
    await res.close();
  }
}

void main() {
  late FakeDrive fake;

  setUp(() async {
    fake = FakeDrive();
    await fake.start();
  });
  tearDown(() => fake.server.close(force: true));

  test('creates the folder once, uploads, lists newest first, downloads and deletes', () async {
    final c = DriveClient('tok', apiBase: fake.api, uploadBase: fake.upload);
    final folder = await c.ensureFolder();
    expect(await c.ensureFolder(), folder, reason: 'found again by name');
    expect(await c.ensureFolder(knownId: folder), folder);
    expect(fake.files[folder]!['name'], DriveClient.folderName);

    final content = utf8.encode('{"app":"halal_hisab","note":"বাজার"}');
    final a = await c.upload(folder, 'halal_hisab_backup_1.json', content);
    final b = await c.upload(folder, 'halal_hisab_backup_2.json', content);
    expect(fake.files[a.id]!['parents'], [folder]);

    final list = await c.list(folder);
    expect(list.map((f) => f.name), ['halal_hisab_backup_2.json', 'halal_hisab_backup_1.json']);
    expect(utf8.decode(await c.download(b.id)), '{"app":"halal_hisab","note":"বাজার"}');

    await c.delete(a.id);
    expect((await c.list(folder)).length, 1);
    expect(await c.userEmail(), 'someone@example.com');
    c.close();
  });

  test('a wrong token is reported as unauthorized', () async {
    final c = DriveClient('nope', apiBase: fake.api, uploadBase: fake.upload);
    await expectLater(
      c.ensureFolder(),
      throwsA(isA<DriveException>().having((e) => e.unauthorized, 'unauthorized', true)),
    );
    c.close();
  });

  test('a missing server is a network problem (status 0)', () async {
    final port = fake.server.port;
    await fake.server.close(force: true);
    final c = DriveClient('tok', apiBase: Uri.parse('http://127.0.0.1:$port/drive/v3/'));
    await expectLater(c.ensureFolder(), throwsA(isA<DriveException>().having((e) => e.status, 'status', 0)));
    c.close();
  });

  test('backup schedule', () {
    final last = DateTime(2026, 1, 31, 10);
    expect(BackupFrequency.daily.next(last), DateTime(2026, 2, 1, 10));
    expect(BackupFrequency.every3Days.next(last), DateTime(2026, 2, 3, 10));
    expect(BackupFrequency.weekly.next(last), DateTime(2026, 2, 7, 10));
    expect(BackupFrequency.monthly.next(DateTime(2026, 3, 15, 9)), DateTime(2026, 4, 15, 9));
    expect(BackupFrequency.fromKey('3days'), BackupFrequency.every3Days);
    expect(BackupFrequency.fromKey(null), BackupFrequency.weekly);
  });
}

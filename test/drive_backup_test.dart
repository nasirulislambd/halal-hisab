// The automatic Drive backup: an empty app never backs up, and the backups that matter stay.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:halal_hisab/backup/drive_backup.dart';
import 'package:halal_hisab/backup/drive_client.dart';
import 'package:halal_hisab/data/database.dart';
import 'package:halal_hisab/data/models.dart';
import 'package:halal_hisab/state/app_state.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _Client extends DriveClient {
  _Client(this.files) : super('token');

  /// The newest first, like Drive's answer
  final List<(String id, String name, Uint8List content)> files;

  @override
  Future<String?> userEmail() async => 'me@example.com';
  @override
  Future<String> ensureFolder({String? knownId}) async => 'folder';
  @override
  Future<DriveFile> upload(String folderId, String name, List<int> content) async {
    final id = 'new${files.length}';
    files.insert(0, (id, name, Uint8List.fromList(content)));
    return DriveFile(id: id, name: name, size: content.length, created: null);
  }

  @override
  Future<List<DriveFile>> list(String folderId) async => [
    for (final f in files) DriveFile(id: f.$1, name: f.$2, size: f.$3.length, created: null),
  ];
  @override
  Future<void> delete(String fileId) async => files.removeWhere((f) => f.$1 == fileId);
}

void main() {
  late Directory dir;
  late AppState state;
  late List<(String, String, Uint8List)> files;

  setUp(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    dir = await Directory.systemTemp.createTemp('hh_backup');
    await databaseFactory.setDatabasesPath(dir.path);
    state = AppState(await AppDatabase.open());
    await state.load();
    files = [];
    DriveBackup.authOverride = ({required bool interactive}) async =>
        DriveAuthResult(DriveAuthStatus.ok, token: 'token');
    DriveBackup.clientOverride = (_) => _Client(files);
  });

  tearDown(() async {
    DriveBackup.authOverride = null;
    DriveBackup.clientOverride = null;
    await state.db.db.close();
    await dir.delete(recursive: true);
  });

  Future<void> addOne() async => state.addTxn(
    Txn(
      type: TxType.debit,
      amount: 100,
      dateTime: DateTime(2026, 5, 1),
      categoryId: (await state.addCategory('Food')).id!,
      createdAt: DateTime(2026, 5, 1),
    ),
  );

  void old(int n, {required int size}) {
    for (var i = 0; i < n; i++) {
      files.add(('old$i', '${DriveBackup.filePrefix}2026_$i.json', Uint8List(size)));
    }
  }

  test('a new, empty phone backs up nothing until the first entry', () async {
    old(10, size: 500000);
    final b = DriveBackup.of(state);
    expect((await b.enable()).$1, BackupOutcome.empty);
    expect(b.settings.enabled, isTrue);
    expect(await b.runIfDue(force: true), BackupOutcome.empty);
    expect(files, hasLength(10));

    // The first entry is backed up, and the ten big ones of before all stay.
    await addOne();
    expect(await b.runIfDue(), BackupOutcome.done);
    expect(files, hasLength(11));
    expect(utf8.decode(files.first.$3), contains('Food'));
  });

  test('with backups of about the same size only the newest ten stay', () async {
    await addOne();
    old(12, size: 700);
    final b = DriveBackup.of(state);
    expect((await b.enable()).$1, BackupOutcome.done);
    expect(files, hasLength(10));
    expect(files.first.$1, startsWith('new'));
    expect(files.last.$1, 'old8');
  });
}

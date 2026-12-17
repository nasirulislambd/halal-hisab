import 'dart:js_interop';

import 'package:sqflite/sqflite.dart' show databaseFactory;
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart';
import 'package:web/web.dart' as web;

/// Web version: SQLite compiled to WebAssembly (web/sqlite3.wasm), running in a worker
/// (web/sqflite_sw.js). The database is saved in the browser's own storage for this site
/// (the "origin private file system" where the browser has it, IndexedDB otherwise), so
/// it stays on this device only.
///
/// The choice is made once and remembered: the two kinds of storage hold separate
/// databases, so switching later would look like an empty app.
Future<void> setUpDatabaseFactory() async {
  const key = 'hh_db_store';
  final storage = web.window.localStorage;
  var kind = storage.getItem(key);
  if (kind != 'opfs' && kind != 'idb') {
    var opfs = false;
    try {
      opfs = await sqfliteFfiWebOpfsSupported();
    } catch (_) {}
    kind = opfs ? 'opfs' : 'idb';
    storage.setItem(key, kind);
  }
  databaseFactory = kind == 'opfs' ? databaseFactoryFfiWebOpfs : databaseFactoryFfiWeb;

  // Ask the browser to keep this site's data even when the device runs low on space.
  // (Safari keeps a Home Screen app's data anyway; this helps on other browsers.)
  try {
    await web.window.navigator.storage.persist().toDart;
  } catch (_) {}
}

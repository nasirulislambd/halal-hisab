import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'platform.dart';

/// Where the database lives. Phone: Android's own SQLite (sqflite), nothing to set up.
/// Computer app: SQLite through FFI, in the user's own app data folder
/// (%APPDATA%\com.nasirulislam\Halal Hisab).
Future<void> setUpDatabaseFactory() async {
  if (!isDesktop) return;
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  await databaseFactory.setDatabasesPath((await getApplicationSupportDirectory()).path);
}

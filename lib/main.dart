import 'dart:ui' show AppExitResponse;

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'app.dart';
import 'backup/drive_backup.dart';
import 'data/database.dart';
import 'pc_access/pc_server.dart';
import 'platform/platform.dart';
import 'security/app_lock.dart';
import 'state/app_state.dart';
import 'sync/drive_sync.dart';

// Kept here so the listener lives as long as the app.
AppLifecycleListener? backupLifecycleListener;
AppLifecycleListener? visibilityListener;
AppLifecycleListener? exitListener;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (isDesktop) {
    // The Windows app: SQLite through FFI, the database in the user's own app data
    // folder (%APPDATA%\com.nasirulislam\Halal Hisab).
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    await databaseFactory.setDatabasesPath((await getApplicationSupportDirectory()).path);
  }
  final db = await AppDatabase.open();
  final state = AppState(db);
  await state.loadSettings();
  await state.load();
  // App lock (if the user set a password): locked from the start.
  final lock = AppLock.of(db);
  await lock.load();
  // Computer app: also locks after a few minutes without use and when Windows is locked.
  if (isDesktop) lock.startDesktopAutoLock();
  runApp(HalalHisabApp(state: state));

  // Automatic Google Drive backup (only if the user turned it on): checked a few
  // seconds after start, and whenever the app goes to the background or comes back.
  final backup = DriveBackup.of(state);
  await backup.load();
  backupLifecycleListener = AppLifecycleListener(onHide: () => backup.runIfDue(), onResume: () => backup.runIfDue());

  // Google Drive sync between the phone app and the Windows app (only if turned on).
  final sync = DriveSync.of(state);
  await sync.load();
  if (isDesktop) {
    // Closing the window sends changes that are still waiting first (a few seconds at most).
    exitListener = AppLifecycleListener(
      onExitRequested: () async {
        await sync.flush();
        return AppExitResponse.exit;
      },
    );
  }

  // "Use from PC" (phone only): listens while the app is open (if its switch is on), and
  // keeps running in the background only while a computer is connected.
  final pc = PcServer.of(state);
  // On screen or not. (onStateChange, because coming back after the screen was
  // closed with Back goes from "detached" straight to "resumed", without onShow.)
  var visible = true;
  visibilityListener = AppLifecycleListener(
    onStateChange: (s) {
      final now = s == AppLifecycleState.resumed || s == AppLifecycleState.inactive;
      if (now == visible) return;
      visible = now;
      if (now) {
        lock.appShown();
        if (!isDesktop) pc.appShown();
        sync.appShown();
      } else {
        lock.appHidden();
        if (!isDesktop) pc.appHidden();
        sync.appHidden();
      }
    },
  );
  if (!isDesktop) await pc.restore();
  Future.delayed(const Duration(seconds: 2), () => sync.check());
  Future.delayed(const Duration(seconds: 4), () => backup.runIfDue());
}

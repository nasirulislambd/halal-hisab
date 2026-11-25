import 'package:flutter/material.dart';

import 'app.dart';
import 'backup/drive_backup.dart';
import 'data/database.dart';
import 'pc_access/pc_server.dart';
import 'security/app_lock.dart';
import 'state/app_state.dart';

// Kept here so the listener lives as long as the app.
AppLifecycleListener? backupLifecycleListener;
AppLifecycleListener? visibilityListener;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final db = await AppDatabase.open();
  final state = AppState(db);
  await state.loadSettings();
  await state.load();
  // App lock (if the user set a password): locked from the start.
  final lock = AppLock.of(db);
  await lock.load();
  runApp(HalalHisabApp(state: state));

  // Automatic Google Drive backup (only if the user turned it on): checked a few
  // seconds after start, and whenever the app goes to the background or comes back.
  final backup = DriveBackup.of(state);
  await backup.load();
  backupLifecycleListener = AppLifecycleListener(
    onHide: () => backup.runIfDue(),
    onResume: () => backup.runIfDue(),
  );

  // "Use from PC": listens while the app is open (if its switch is on), and keeps
  // running in the background only while a computer is connected.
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
        pc.appShown();
      } else {
        lock.appHidden();
        pc.appHidden();
      }
    },
  );
  await pc.restore();
  Future.delayed(const Duration(seconds: 4), () => backup.runIfDue());
}

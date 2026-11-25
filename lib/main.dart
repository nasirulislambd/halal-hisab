import 'package:flutter/material.dart';

import 'app.dart';
import 'backup/drive_backup.dart';
import 'data/database.dart';
import 'pc_access/pc_server.dart';
import 'state/app_state.dart';

// Kept here so the listener lives as long as the app.
AppLifecycleListener? backupLifecycleListener;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final db = await AppDatabase.open();
  final state = AppState(db);
  await state.loadSettings();
  await state.load();
  runApp(HalalHisabApp(state: state));

  // Automatic Google Drive backup (only if the user turned it on): checked a few
  // seconds after start, and whenever the app goes to the background or comes back.
  final backup = DriveBackup.of(state);
  await backup.load();
  backupLifecycleListener = AppLifecycleListener(
    onHide: () => backup.runIfDue(),
    onResume: () => backup.runIfDue(),
    // "Use from PC" never outlives the app.
    onDetach: () => PcServer.of(state).stop(),
  );
  Future.delayed(const Duration(seconds: 4), () => backup.runIfDue());
}

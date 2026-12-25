import 'dart:ui' show AppExitResponse;

import 'package:flutter/material.dart';

import 'app.dart';
import 'backup/drive_backup.dart';
import 'backup/web_auth.dart';
import 'data/database.dart';
import 'pc_access/pc_server.dart';
import 'platform/db_setup.dart';
import 'platform/platform.dart';
import 'platform/window_frame.dart';
import 'security/app_lock.dart';
import 'state/app_state.dart';
import 'sync/drive_sync.dart';

// Kept here so the listener lives as long as the app.
AppLifecycleListener? backupLifecycleListener;
AppLifecycleListener? visibilityListener;
AppLifecycleListener? exitListener;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Windows app: SQLite through FFI; web version: SQLite in the browser (see db_setup).
  await setUpDatabaseFactory();
  // Web version: the app may have just come back from Google's sign-in page.
  WebAuth.takeRedirectResult();
  final db = await AppDatabase.open();
  // Web version: Drive's 1-hour sign-in ran out and backup or sync is on: get a new one
  // first (the page goes to Google and comes straight back, nothing to tap).
  Future<bool> driveInUse() async => await db.getMeta('sync_on') == '1' || await db.getMeta('drive_on') == '1';
  if (isWeb && await driveInUse() && WebAuth.refreshSilentlyIfNeeded()) return;
  final state = AppState(db);
  await state.loadSettings();
  await state.load();
  // App lock (if the user set a password): locked from the start.
  final lock = AppLock.of(db);
  await lock.load();
  // Computer app: also locks after a few minutes without use and when Windows is locked.
  if (isDesktop) lock.startDesktopAutoLock();
  // Backup and sync settings are read before the app shows, so a page that opens straight
  // away (the web version coming back from Google's sign-in) never sees them half-loaded.
  final backup = DriveBackup.of(state);
  await backup.load();
  final sync = DriveSync.of(state);
  await sync.load();
  // Windows app: its own, taller title bar (see window_frame_io.dart).
  await setUpWindowFrame();
  runApp(HalalHisabApp(state: state));

  // Automatic Google Drive backup (only if the user turned it on): checked a few
  // seconds after start, and whenever the app goes to the background or comes back.
  backupLifecycleListener = AppLifecycleListener(onHide: () => backup.runIfDue(), onResume: () => backup.runIfDue());

  // Google Drive sync between the phone app, the Windows app and the web version (only if
  // turned on).
  if (isDesktop) {
    // Closing the window sends changes that are still waiting first (a few seconds at most).
    exitListener = AppLifecycleListener(
      onExitRequested: () async {
        await sync.flush();
        return AppExitResponse.exit;
      },
    );
  }

  // "Use from PC" (Android phone app only): listens while the app is open (if its switch is on), and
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
        if (isPhoneApp) pc.appShown();
        if (isWeb) {
          // Web version: a new Drive sign-in first if the old one ran out (see above).
          driveInUse().then((inUse) {
            if (!inUse || !WebAuth.refreshSilentlyIfNeeded()) sync.appShown();
          });
        } else {
          sync.appShown();
        }
      } else {
        lock.appHidden();
        if (isPhoneApp) pc.appHidden();
        sync.appHidden();
      }
    },
  );
  if (isPhoneApp) await pc.restore();
  Future.delayed(const Duration(seconds: 2), () => sync.check());
  Future.delayed(const Duration(seconds: 4), () => backup.runIfDue());
}

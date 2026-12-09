import 'package:flutter/foundation.dart';

import 'drive_client.dart';

/// Stand-in for [DesktopAuth] in the web version (never used there).
class DesktopAuth {
  DesktopAuth._();

  static bool get configured => false;
  static final waiting = ValueNotifier<bool>(false);
  static void cancel() {}
  static Future<DriveAuthResult> authorize({required bool interactive}) async =>
      DriveAuthResult(DriveAuthStatus.unsupported);
  static Future<void> signOut() async {}
}

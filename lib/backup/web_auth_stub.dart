import 'package:flutter/foundation.dart';

import 'drive_client.dart';

/// Stand-in for the web version's Google sign-in in the phone and computer apps.
class WebAuth {
  WebAuth._();

  static bool get configured => false;
  static final resume = ValueNotifier<String?>(null);
  static String? resumeError;
  static String? nextResume;
  static String get redirectUri => '';
  static void takeRedirectResult() {}
  static bool refreshSilentlyIfNeeded() => false;
  static void rememberAccount(String? email) {}
  static Future<DriveAuthResult> authorize({required bool interactive}) async =>
      DriveAuthResult(DriveAuthStatus.unsupported);
  static Future<void> signOut() async {}
}

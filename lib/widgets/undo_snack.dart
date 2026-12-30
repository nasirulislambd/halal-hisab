import 'package:flutter/material.dart';

import '../l10n/lang.dart';

/// The app's one ScaffoldMessenger, so snack bars can be closed from anywhere.
final appMessengerKey = GlobalKey<ScaffoldMessengerState>();

/// Shows "Deleted · Undo" (or any message with an Undo button).
///
/// Since Flutter 3.29 a snack bar with a button stays until it is tapped unless
/// `persist` is false, which is why the old Undo bar never went away. This one
/// always closes by itself after a few seconds, and also when another page or
/// tab opens ([SnackBarCloser]).
void showUndoSnack(ScaffoldMessengerState messenger, String message, VoidCallback onUndo, {int seconds = 4}) {
  messenger.clearSnackBars();
  messenger.showSnackBar(
    SnackBar(
      content: Text(message),
      duration: Duration(seconds: seconds),
      persist: false,
      action: SnackBarAction(label: tr('ফেরত নিন', 'Undo'), onPressed: onUndo),
    ),
  );
}

/// A plain message (with a button if [action] is given) that closes by itself.
void showInfoSnack(ScaffoldMessengerState messenger, String message, {int seconds = 3, SnackBarAction? action}) {
  messenger.clearSnackBars();
  messenger.showSnackBar(
    SnackBar(
      content: Text(message),
      duration: Duration(seconds: seconds),
      persist: false,
      action: action,
    ),
  );
}

/// Closes any snack bar when a new page, sheet or dialog opens.
class SnackBarCloser extends NavigatorObserver {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    // Not for the app's own first page.
    if (previousRoute != null) appMessengerKey.currentState?.hideCurrentSnackBar();
  }
}

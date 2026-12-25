import 'package:flutter/widgets.dart';

/// Web version: the browser has its own title bar.
Future<void> setUpWindowFrame() async {}

/// Web version: the page as it is.
Widget withTitleBar(Widget child) => child;

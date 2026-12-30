import 'package:flutter/foundation.dart';

/// Running as the Windows (or other computer) app instead of the phone app.
///
/// Uses [defaultTargetPlatform], so tests can pretend to be a computer with
/// `debugDefaultTargetPlatformOverride`.
bool get isDesktop =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.linux ||
        defaultTargetPlatform == TargetPlatform.macOS);

bool get isWindows => !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

/// Running in a browser (the web version, for example on an iPhone from the Home Screen).
bool get isWeb => kIsWeb;

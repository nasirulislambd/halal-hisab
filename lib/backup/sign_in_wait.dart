import 'package:flutter/material.dart';

import '../l10n/lang.dart';
import '../platform/platform.dart';
import '../theme/app_colors.dart';
import 'desktop_auth_any.dart';
import 'web_auth.dart';

/// Runs [job], which may need a Google sign-in. In the Windows app the sign-in happens in
/// the browser, so while the app waits for it a small window explains that (with Cancel).
/// On the phone Google shows its own account picker and this just runs [job].
///
/// In the web version the sign-in leaves the app for Google's page and the app opens
/// again afterwards: [webResume] names what to carry on with then (see [WebAuth.resume]).
Future<T> withGoogleSignIn<T>(BuildContext context, Future<T> Function() job, {String? webResume}) async {
  if (isWeb) {
    WebAuth.nextResume = webResume;
    try {
      return await job();
    } finally {
      WebAuth.nextResume = null;
    }
  }
  if (!isDesktop) return job();
  final nav = Navigator.of(context, rootNavigator: true);
  var open = false;
  void onWaiting() {
    if (DesktopAuth.waiting.value && !open && nav.mounted) {
      open = true;
      showDialog<void>(context: nav.context, barrierDismissible: false, builder: (ctx) => const _BrowserWait());
    } else if (!DesktopAuth.waiting.value && open && nav.mounted) {
      open = false;
      nav.pop();
    }
  }

  DesktopAuth.waiting.addListener(onWaiting);
  try {
    return await job();
  } finally {
    DesktopAuth.waiting.removeListener(onWaiting);
    if (open && nav.mounted) {
      open = false;
      nav.pop();
    }
  }
}

class _BrowserWait extends StatelessWidget {
  const _BrowserWait();

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      icon: const Icon(Icons.open_in_browser_rounded, color: AppColors.brandGreen, size: 34),
      title: Text(tr('ব্রাউজারে Google-এ লগইন করুন', 'Sign in to Google in your browser')),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              tr(
                'ব্রাউজারে Google-এর পাতা খুলেছে। ফোনে যে অ্যাকাউন্ট দিয়েছেন সেটাই বেছে নিন এবং Halal Hisab-কে Drive-এর অনুমতি দিন। তারপর এখানে ফিরে আসুন।',
                'Google\'s page has opened in your browser. Choose the same account as on the phone and allow Halal Hisab to use Drive. Then come back here.',
              ),
              style: const TextStyle(height: 1.45),
            ),
            const SizedBox(height: 18),
            const LinearProgressIndicator(),
          ],
        ),
      ),
      actions: [TextButton(onPressed: DesktopAuth.cancel, child: Text(tr('বাতিল', 'Cancel')))],
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/lang.dart';
import '../platform/platform.dart';
import 'web_auth.dart';

const _package = 'com.nasirulislam.halal_hisab';
const _sha1 = '5B:43:57:EF:43:A8:B5:5C:0D:3F:19:C4:E4:41:88:2D:E8:41:AC:72';

/// Shown when Google did not give the Drive permission. Most often the one-time
/// Google Cloud setup (README) is missing or does not match this app.
Future<void> showGoogleHelp(BuildContext context, {required bool notConfigured, String? detail}) {
  Widget copyRow(BuildContext ctx, String label, String value) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: Theme.of(ctx).textTheme.labelMedium),
              SelectableText(value, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
            ],
          ),
        ),
        IconButton(
          tooltip: tr('কপি', 'Copy'),
          icon: const Icon(Icons.copy_rounded, size: 20),
          onPressed: () {
            Clipboard.setData(ClipboardData(text: value));
            ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content: Text(tr('কপি হয়েছে', 'Copied'))));
          },
        ),
      ],
    ),
  );

  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(
        notConfigured
            ? tr('Google সেটআপ বাকি', 'Google setup needed')
            : tr('Google অনুমতি দেয়নি', 'Google did not give permission'),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (isWeb) ...[
              Text(
                notConfigured
                    ? tr(
                        'ওয়েব ভার্সনের জন্য Google সেটআপ এখনো শেষ হয়নি। Google Cloud-এর "Halal Hisab" প্রজেক্টে একবার "Web application" OAuth client তৈরি করতে হবে, নিচের ঠিকানা দিয়ে।',
                        'Google setup for the web version is not finished yet. Create a "Web application" OAuth client once in the "Halal Hisab" Google Cloud project, with the address below.',
                      )
                    : tr(
                        'Google অনুমতি দেয়নি। আবার চেষ্টা করুন এবং Google-এর পাতায় Drive-এর অনুমতির ঘরে টিক দিন। তারপরও না হলে দেখে নিন "Web application" client-এ নিচের ঠিকানাটা হুবহু আছে।',
                        'Google did not give the permission. Try again and tick the Drive permission on Google\'s page. If it still fails, check that the "Web application" client has exactly the address below.',
                      ),
              ),
              copyRow(
                ctx,
                tr('ঠিকানা (origin ও redirect URI)', 'Address (origin and redirect URI)'),
                WebAuth.redirectUri,
              ),
            ] else if (isDesktop) ...[
              Text(
                notConfigured
                    ? tr(
                        'কম্পিউটারের অ্যাপের জন্য Google সেটআপ এখনো শেষ হয়নি (Google Cloud-এ "Desktop app" OAuth client)। সেটআপ হলে নতুন ভার্সন নামিয়ে নিন।',
                        'Google setup for the computer app is not finished yet (a "Desktop app" OAuth client in Google Cloud). Download the new version after the setup.',
                      )
                    : tr(
                        'Google অনুমতি দেয়নি। আবার চেষ্টা করুন এবং Google-এর পাতায় Drive-এর অনুমতির ঘরে টিক দিন।',
                        'Google did not give the permission. Try again and tick the Drive permission on Google\'s page.',
                      ),
              ),
            ] else ...[
              Text(
                notConfigured
                    ? tr(
                        'Google এই অ্যাপটি চিনতে পারছে না। Google Cloud-এ একবার "Halal Hisab" প্রজেক্টে Android client তৈরি করতে হবে, নিচের প্যাকেজ নাম ও SHA-1 দিয়ে।',
                        'Google does not recognise this app yet. Create an Android client once in the "Halal Hisab" Google Cloud project, with the package name and SHA-1 below.',
                      )
                    : tr(
                        'অ্যাকাউন্ট বেছে নেওয়ার পরও এটা দেখালে Google Cloud সেটআপ এখনো শেষ হয়নি বা মিলছে না। দেখে নিন: Google Drive API চালু আছে, Audience-এ "Publish app" করা, আর Android client-এ নিচের প্যাকেজ নাম ও SHA-1 হুবহু আছে।',
                        'If you did choose an account, the Google Cloud setup is not finished or does not match. Check that the Google Drive API is enabled, the app is published (Audience → Publish app), and the Android client has exactly this package name and SHA-1.',
                      ),
              ),
              copyRow(ctx, tr('প্যাকেজ নাম', 'Package name'), _package),
              copyRow(ctx, 'SHA-1', _sha1),
            ],
            if (detail != null && detail.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  '${tr('বিস্তারিত', 'Details')}: $detail',
                  style: Theme.of(ctx).textTheme.bodySmall?.copyWith(color: Theme.of(ctx).colorScheme.onSurfaceVariant),
                ),
              ),
          ],
        ),
      ),
      actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('ঠিক আছে', 'OK')))],
    ),
  );
}

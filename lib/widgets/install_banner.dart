import 'package:flutter/material.dart';

import '../l10n/lang.dart';
import '../platform/install_state.dart';
import '../platform/platform.dart';
import '../state/app_state.dart';
import '../theme/app_colors.dart';
import 'glass.dart';

/// Web version opened in a browser tab (not from the Home Screen): asks to add it to the
/// Home Screen, because Safari may clear a website's saved data after some weeks without a
/// visit. "Later" hides it for 7 days. The phone and computer apps never show it.
class InstallBanner extends StatefulWidget {
  const InstallBanner({super.key});

  static const _metaKey = 'install_hint_until';

  @override
  State<InstallBanner> createState() => _InstallBannerState();
}

class _InstallBannerState extends State<InstallBanner> {
  bool _show = false;

  @override
  void initState() {
    super.initState();
    if (isWeb && !runningInstalled) _check();
  }

  Future<void> _check() async {
    final db = AppScope.read(context).db;
    final until = int.tryParse(await db.getMeta(InstallBanner._metaKey) ?? '') ?? 0;
    if (mounted && DateTime.now().millisecondsSinceEpoch > until) setState(() => _show = true);
  }

  Future<void> _later() async {
    setState(() => _show = false);
    final until = DateTime.now().add(const Duration(days: 7)).millisecondsSinceEpoch;
    await AppScope.read(context).db.setMeta(InstallBanner._metaKey, '$until');
  }

  void _howTo() {
    final ios = isIosBrowser;
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(22, 0, 22, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr('হোম স্ক্রিনে যোগ করুন', 'Add to Home Screen'), style: Theme.of(ctx).textTheme.titleLarge),
            const SizedBox(height: 14),
            for (final (i, step)
                in (ios
                        ? [
                            tr('Safari-তে নিচের Share বোতাম (□↑) চাপুন।', 'In Safari, tap the Share button (□↑).'),
                            tr('নিচে নেমে "Add to Home Screen" চাপুন।', 'Scroll down and tap "Add to Home Screen".'),
                            tr(
                              'উপরে ডানে "Add" চাপুন। এখন থেকে হোম স্ক্রিনের আইকন থেকে খুলুন।',
                              'Tap "Add" at the top right. From now on, open Halal Hisab from that icon.',
                            ),
                          ]
                        : [
                            tr('ব্রাউজারের মেনু (⋮ বা …) খুলুন।', 'Open the browser menu (⋮ or …).'),
                            tr(
                              '"Install app" বা "Add to Home screen" চাপুন।',
                              'Choose "Install app" or "Add to Home screen".',
                            ),
                            tr('এখন থেকে সেই আইকন থেকে খুলুন।', 'From now on, open Halal Hisab from that icon.'),
                          ])
                    .indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    CircleAvatar(
                      radius: 13,
                      backgroundColor: AppColors.brandGreen.withValues(alpha: 0.12),
                      child: Text(
                        nd(i + 1),
                        style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.brandGreen),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: Text(step, style: const TextStyle(height: 1.4))),
                  ],
                ),
              ),
            const SizedBox(height: 4),
            Text(
              tr(
                'আর নিশ্চিন্ত থাকতে মেনু › ব্যাকআপ ও রিস্টোর থেকে Google Drive ব্যাকআপ চালু রাখুন।',
                'To be safe, also keep Google Drive backup on (menu › Backup & restore).',
              ),
              style: TextStyle(color: Theme.of(ctx).colorScheme.onSurfaceVariant, height: 1.4),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_show) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
      child: Glass(
        radius: 20,
        padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
        child: Row(
          children: [
            const Icon(Icons.add_to_home_screen_rounded, color: AppColors.brandGreen),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    tr('হোম স্ক্রিনে যোগ করুন', 'Add to your Home Screen'),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  Text(
                    tr(
                      'নইলে কয়েক সপ্তাহ না খুললে ব্রাউজার আপনার হিসাব মুছে দিতে পারে।',
                      'Otherwise the browser may clear your records after some weeks without a visit.',
                    ),
                    style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            TextButton(onPressed: _howTo, child: Text(tr('কীভাবে', 'How'))),
            IconButton(tooltip: tr('পরে', 'Later'), onPressed: _later, icon: const Icon(Icons.close_rounded)),
          ],
        ),
      ),
    );
  }
}

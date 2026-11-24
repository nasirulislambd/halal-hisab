import 'package:flutter/material.dart';

import '../l10n/lang.dart';
import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../widgets/glass.dart';

const appVersion = '0.2.0';

/// সেটিংস: ভাষা, সংখ্যা, থিম, আর গোপনীয়তার তথ্য।
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    return GlassPage(
      title: tr('সেটিংস', 'Settings'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
        children: [
          SectionLabel(tr('ভাষা', 'Language')),
          SoftCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                PillToggle<AppLanguage>(
                  values: AppLanguage.values,
                  selected: state.language,
                  label: (l) => l == AppLanguage.bn ? 'বাংলা' : 'English',
                  onChanged: state.setLanguage,
                ),
                AnimatedSize(
                  duration: const Duration(milliseconds: 220),
                  child: state.language == AppLanguage.bn
                      ? Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: SwitchListTile(
                            contentPadding: const EdgeInsets.only(left: 4),
                            title: const Text('সংখ্যা বাংলায় দেখান', style: TextStyle(fontWeight: FontWeight.w600)),
                            subtitle: Text(state.bnDigits ? 'যেমন: ৳ ১২,৫০০' : 'বন্ধ থাকলে: ৳ 12,500'),
                            value: state.bnDigits,
                            onChanged: state.setBnDigits,
                          ),
                        )
                      : const SizedBox(width: double.infinity),
                ),
              ],
            ),
          ),
          SectionLabel(tr('দেখতে কেমন হবে', 'Appearance')),
          SoftCard(
            padding: const EdgeInsets.all(16),
            child: PillToggle<ThemeMode>(
              values: const [ThemeMode.system, ThemeMode.light, ThemeMode.dark],
              selected: state.themeMode,
              label: (m) => switch (m) {
                ThemeMode.light => tr('হালকা', 'Light'),
                ThemeMode.dark => tr('গাঢ়', 'Dark'),
                _ => tr('ফোনের মতো', 'System'),
              },
              onChanged: state.setThemeMode,
            ),
          ),
          SectionLabel(tr('গোপনীয়তা ও নিরাপত্তা', 'Privacy & security')),
          SoftCard(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _point(
                  context,
                  Icons.wifi_off_rounded,
                  tr('অ্যাপটি ইন্টারনেট ব্যবহার করে না', 'The app does not use the internet'),
                  tr(
                    'ইন্টারনেটের অনুমতিই নেই, তাই কোনো তথ্য বাইরে যায় না।',
                    'It has no internet permission, so nothing leaves the phone.',
                  ),
                ),
                _point(
                  context,
                  Icons.phone_android_rounded,
                  tr('সব হিসাব শুধু এই ফোনে', 'All data stays on this phone'),
                  tr(
                    'কোনো অ্যাকাউন্ট বা সার্ভার নেই। Google-এর অটো-ব্যাকআপেও যায় না।',
                    'No account or server. Not included in Google auto-backup either.',
                  ),
                ),
                _point(
                  context,
                  Icons.lock_outline_rounded,
                  tr('ব্যাকআপ শুধু আপনি চাইলে', 'Backups only when you choose'),
                  tr(
                    'ব্যাকআপ বা PDF ফাইল শুধু আপনি নিজে শেয়ার/সেভ করলে ফোনের বাইরে যায়।',
                    'A backup or PDF leaves the phone only when you share or save it.',
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          Center(
            child: Column(
              children: [
                Text(tr('হালাল হিসাব', 'Halal Hisab'), style: text.titleMedium),
                const SizedBox(height: 2),
                Text(
                  '${tr('ভার্সন', 'Version')} ${nd(appVersion)}',
                  style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _point(BuildContext context, IconData icon, String title, String body) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: AppColors.brandGreen.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, size: 20, color: AppColors.credit(context)),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5)),
                const SizedBox(height: 2),
                Text(body, style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13, height: 1.4)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../l10n/lang.dart';
import '../platform/platform.dart';
import '../security/app_lock.dart';
import '../security/lock_settings.dart';
import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../widgets/glass.dart';
import 'trash_screen.dart';

/// Shown in Settings. test/app_version_test.dart fails when it differs from pubspec.yaml,
/// so it cannot be forgotten again.
const appVersion = '1.0.1';

/// Settings: language, digits, theme and privacy information.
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
                _ => isDesktop ? tr('কম্পিউটারের মতো', 'System') : tr('ফোনের মতো', 'System'),
              },
              onChanged: state.setThemeMode,
            ),
          ),
          SectionLabel(tr('অ্যাপ লক', 'App lock')),
          LockSettingsCard(lock: AppLock.of(state.db)),
          SectionLabel(tr('মোছা হিসাব', 'Deleted entries')),
          SoftCard(
            child: ListTile(
              contentPadding: const EdgeInsets.fromLTRB(16, 4, 12, 4),
              leading: const Icon(Icons.delete_outline_rounded, color: AppColors.brandGreen),
              title: Text(tr('ট্রাশ', 'Trash'), style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text(
                tr(
                  'মোছা লেনদেন ও ধার ৩০ দিন পর্যন্ত ফিরিয়ে আনুন',
                  'Restore deleted transactions and loans for 30 days',
                ),
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const TrashScreen())),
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
                  tr('ইন্টারনেট শুধু Google Drive-এ', 'Internet only for Google Drive'),
                  tr(
                    'Drive ব্যাকআপ বা সিঙ্ক চালু করলে তবেই অ্যাপ ইন্টারনেটে যায়, শুধু আপনার নিজের Drive-এ। বিজ্ঞাপন বা ট্র্যাকিং নেই।',
                    'The app goes online only when Drive backup or sync is on, and only to your own Drive. No ads or tracking.',
                  ),
                ),
                _point(
                  context,
                  isDesktop ? Icons.computer_rounded : Icons.phone_android_rounded,
                  isWeb
                      ? tr('সব হিসাব এই ডিভাইসের ব্রাউজারে', 'All data stays in this browser on this device')
                      : isDesktop
                      ? tr('সব হিসাব এই কম্পিউটারে', 'All data stays on this computer')
                      : tr('সব হিসাব শুধু এই ফোনে', 'All data stays on this phone'),
                  tr(
                    'আমাদের কোনো সার্ভার নেই। Drive-এর অনুমতি শুধু এই অ্যাপের বানানো ফাইলের জন্য।',
                    'There is no server of ours. Drive access covers only the files this app creates.',
                  ),
                ),
                _point(
                  context,
                  Icons.lock_outline_rounded,
                  tr('আপনি যা চান তাই', 'You stay in control'),
                  tr(
                    'Drive ব্যাকআপ ও সিঙ্ক যেকোনো সময় বন্ধ করা যায়। ফাইল বা PDF শুধু আপনি নিজে শেয়ার/সেভ করলে বাইরে যায়।',
                    'Drive backup and sync can be turned off any time. Files and PDFs leave the app only when you share or save them.',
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

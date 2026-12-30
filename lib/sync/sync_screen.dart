import 'package:flutter/material.dart';

import '../backup/desktop_auth_any.dart';
import '../backup/sign_in_wait.dart';
import '../backup/web_auth.dart';
import '../l10n/lang.dart';
import '../platform/platform.dart';
import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../widgets/glass.dart';
import 'drive_sync.dart';

/// "Sync phone & computer": one switch, the state, and "Sync now".
class SyncScreen extends StatefulWidget {
  const SyncScreen({super.key, this.resume});

  /// Web version, back from Google's sign-in page: "sync_on" or "sync_now" to carry on.
  final String? resume;

  @override
  State<SyncScreen> createState() => _SyncScreenState();
}

class _SyncScreenState extends State<SyncScreen> {
  bool working = false;

  DriveSync get sync => DriveSync.of(AppScope.read(context));

  @override
  void initState() {
    super.initState();
    final r = widget.resume;
    if (r == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final err = WebAuth.resumeError;
      WebAuth.resumeError = null;
      if (err != null) {
        // Google's page was closed, or the Drive box was not ticked.
        _setupHelp(notConfigured: false, detail: err == 'access_denied' || err == 'no_drive' ? null : err);
        return;
      }
      if (r == 'sync_on' && !sync.enabled) _toggle(true);
      if (r == 'sync_now') _syncNow();
    });
  }

  void _snack(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  String _text(SyncOutcome o, String? msg) => switch (o) {
    SyncOutcome.done => tr('সিঙ্ক হয়েছে', 'Synced'),
    SyncOutcome.unchanged => tr('সব একই আছে, নতুন কিছু নেই', 'Everything is up to date'),
    SyncOutcome.offline => tr('ইন্টারনেট নেই। পরে নিজে থেকেই সিঙ্ক হবে।', 'No internet. It will sync by itself later.'),
    SyncOutcome.needsSignIn => tr('Google অ্যাকাউন্ট বাছাই করা হয়নি', 'No Google account was chosen'),
    SyncOutcome.tooNew => msg ?? '',
    SyncOutcome.busy => tr('একটু পরে আবার চেষ্টা করুন', 'Please try again in a moment'),
    SyncOutcome.failed => '${tr('সিঙ্ক হয়নি', 'Sync failed')}${msg == null ? '' : ': $msg'}',
    _ => '',
  };

  Future<void> _run(Future<void> Function() job) async {
    setState(() => working = true);
    try {
      await job();
    } catch (e) {
      if (mounted) _snack('${tr('সমস্যা হয়েছে', 'Something went wrong')}: $e');
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Future<void> _toggle(bool on) => _run(() async {
    final s = sync;
    if (!on) {
      await s.disable();
      if (mounted) {
        _snack(
          tr(
            'সিঙ্ক বন্ধ। হিসাব এই ডিভাইসে আর Drive-এ যেমন ছিল তেমনই থাকবে।',
            'Sync is off. The data stays as it is on this device and in Drive.',
          ),
        );
      }
      return;
    }
    var (o, msg, counts) = await withGoogleSignIn(context, () => s.enable(), webResume: 'sync_on');
    if (!mounted) return;
    if (o == SyncOutcome.needsChoice && counts != null) {
      final choice = await _askFirstSync(counts);
      if (choice == null || !mounted) return;
      (o, msg, _) = await withGoogleSignIn(context, () => s.enable(choice: choice), webResume: 'sync_on');
      if (!mounted) return;
    }
    if (o == SyncOutcome.notConfigured || (o == SyncOutcome.needsSignIn && msg != null)) {
      await _setupHelp(notConfigured: o == SyncOutcome.notConfigured, detail: msg);
    } else {
      final t = _text(o, msg);
      if (t.isNotEmpty) _snack(t);
    }
  });

  Future<void> _syncNow() => _run(() async {
    final o = await withGoogleSignIn(context, () => sync.syncNow(interactive: true), webResume: 'sync_now');
    if (!mounted) return;
    if (o == SyncOutcome.notConfigured) {
      await _setupHelp(notConfigured: true, detail: sync.lastError);
    } else {
      final t = _text(o, sync.lastError);
      if (t.isNotEmpty) _snack(t);
    }
  });

  /// Both this device and Drive already have different entries.
  Future<FirstSyncChoice?> _askFirstSync(FirstSyncCounts n) {
    final where = isWeb
        ? tr('এখানে (ওয়েব ভার্সনে)', 'This web version')
        : isDesktop
        ? tr('এই কম্পিউটারে', 'This computer')
        : tr('এই ফোনে', 'This phone');
    final style = Theme.of(context).textTheme.bodyMedium?.copyWith(height: 1.45);
    return showDialog<FirstSyncChoice>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('দুই জায়গাতেই হিসাব আছে', 'Both have entries')),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                tr(
                  '$where ${nd(n.here)}টি, Drive-এ (অন্য ডিভাইস থেকে) ${nd(n.there)}টি।',
                  '$where has ${n.here} and Drive (from your other device) has ${n.there}.',
                ),
                style: style,
              ),
              if (n.same > 0) ...[
                const SizedBox(height: 8),
                Text(
                  tr(
                    'এর মধ্যে ${nd(n.same)}টি দুই জায়গাতেই হুবহু এক।',
                    '${n.same} of them ${n.same == 1 ? 'is' : 'are'} exactly the same on both.',
                  ),
                  style: style?.copyWith(fontWeight: FontWeight.w700),
                ),
              ],
              const SizedBox(height: 18),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, FirstSyncChoice.combine),
                child: Text(
                  n.same > 0
                      ? tr('মিলিয়ে নিন, একরকমগুলো একবার', 'Combine, same ones once')
                      : tr('দুটো মিলিয়ে নিন', 'Combine both'),
                ),
              ),
              const SizedBox(height: 8),
              if (n.same > 0) ...[
                OutlinedButton(
                  onPressed: () => Navigator.pop(ctx, FirstSyncChoice.keepAll),
                  child: Text(tr('মিলিয়ে নিন, সব রাখুন', 'Combine, keep every one')),
                ),
                const SizedBox(height: 8),
              ],
              OutlinedButton(
                onPressed: () => Navigator.pop(ctx, FirstSyncChoice.useDrive),
                child: Text(tr('শুধু Drive-এরটা রাখুন', 'Use only Drive\'s data')),
              ),
              const SizedBox(height: 10),
              Text(
                tr(
                  'শুধু Drive-এরটা রাখলে এখানকার হিসাব ৩০ দিন ট্রাশে থাকবে। অন্য ডিভাইসে কিছু মুছবে না।',
                  'With only Drive\'s data, the entries here stay in the Trash for 30 days. Nothing is deleted on your other device.',
                ),
                style: Theme.of(
                  ctx,
                ).textTheme.bodySmall?.copyWith(color: Theme.of(ctx).colorScheme.onSurfaceVariant, height: 1.4),
              ),
            ],
          ),
        ),
        scrollable: true,
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('বাতিল', 'Cancel')))],
      ),
    );
  }

  Future<void> _setupHelp({required bool notConfigured, String? detail}) {
    final text = isWeb
        ? (notConfigured
              ? tr(
                  'ওয়েব ভার্সনের জন্য Google সেটআপ এখনো শেষ হয়নি (Google Cloud-এ "Web application" OAuth client)। সেটআপ হলে পাতাটা আবার খুলুন।',
                  'Google setup for the web version is not finished yet (a "Web application" OAuth client in Google Cloud). Open the page again after the setup.',
                )
              : tr(
                  'Google অনুমতি দেয়নি। আবার চেষ্টা করুন এবং Google-এর পাতায় Drive-এর অনুমতির ঘরে টিক দিন।',
                  'Google did not give the permission. Try again and tick the Drive permission on Google\'s page.',
                ))
        : isDesktop
        ? (notConfigured
              ? tr(
                  'কম্পিউটারের অ্যাপের জন্য Google সেটআপ এখনো শেষ হয়নি (Google Cloud-এ "Desktop app" OAuth client)। সেটআপ হলে নতুন ভার্সন নামিয়ে নিন।',
                  'Google setup for the computer app is not finished yet (a "Desktop app" OAuth client in Google Cloud). Download the new version after the setup.',
                )
              : tr(
                  'Google অনুমতি দেয়নি। আবার চেষ্টা করুন এবং Google-এর পাতায় Drive-এর অনুমতির ঘরে টিক দিন।',
                  'Google did not give the permission. Try again and tick the Drive permission on Google\'s page.',
                ))
        : (notConfigured
              ? tr(
                  'Google এই অ্যাপটি চিনতে পারছে না। Backup & restore পাতায় Drive ব্যাকআপ চালু করে দেখুন কী সেটআপ বাকি।',
                  'Google does not recognise this app yet. Try turning on Drive backup on the Backup & restore page to see what setup is missing.',
                )
              : tr(
                  'Google অনুমতি দেয়নি। আবার চেষ্টা করে অ্যাকাউন্ট বেছে নিন।',
                  'Google did not give the permission. Try again and choose your account.',
                ));
    return showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          notConfigured ? tr('Google সেটআপ বাকি', 'Google setup needed') : tr('অনুমতি পাওয়া যায়নি', 'No permission'),
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(text, style: const TextStyle(height: 1.45)),
              if (detail != null && detail.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: SelectableText(
                    '${tr('বিস্তারিত', 'Details')}: $detail',
                    style: Theme.of(
                      ctx,
                    ).textTheme.bodySmall?.copyWith(color: Theme.of(ctx).colorScheme.onSurfaceVariant),
                  ),
                ),
            ],
          ),
        ),
        actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('ঠিক আছে', 'OK')))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final s = DriveSync.of(state);
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return GlassPage(
      title: tr('ফোন ও কম্পিউটারে সিঙ্ক', 'Sync phone & computer'),
      body: ListenableBuilder(
        listenable: s,
        builder: (context, _) => AbsorbPointer(
          absorbing: working,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
            children: [
              if (working) const LinearProgressIndicator(),
              Glass(
                radius: 24,
                padding: const EdgeInsets.all(18),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: AppColors.brandGreen.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Icon(Icons.devices_rounded, color: AppColors.brandGreen),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            tr('একই হিসাব ফোন আর কম্পিউটারে', 'The same data on phone and computer'),
                            style: text.titleMedium,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            tr(
                              'ফোন আর কম্পিউটার (আর চাইলে iPhone-এর ওয়েব ভার্সন), সবগুলোতে একই Google অ্যাকাউন্ট দিয়ে এটা চালু করুন। একটাতে যোগ, বদল বা মুছলে অন্যগুলোতেও হয়ে যাবে (ইন্টারনেট থাকলে এক মিনিটের মধ্যে)।',
                              'Turn this on in the app on your phone and on your computer (and in the web version on an iPhone, if you use it), with the same Google account. Whatever you add, change or delete on one appears on the others (within a minute when they are online).',
                            ),
                            style: const TextStyle(height: 1.45),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              SectionLabel(tr('Google Drive দিয়ে সিঙ্ক', 'Sync through Google Drive')),
              SoftCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SwitchListTile(
                      contentPadding: const EdgeInsets.fromLTRB(16, 4, 10, 0),
                      secondary: const Icon(Icons.sync_rounded, color: AppColors.brandGreen),
                      title: Text(tr('সিঙ্ক', 'Sync'), style: const TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: Text(
                        s.enabled && s.email != null
                            ? s.email!
                            : tr('শুধু আপনার নিজের Google Drive ব্যবহার হয়', 'Uses only your own Google Drive'),
                      ),
                      value: s.enabled,
                      onChanged: working || s.busy ? null : _toggle,
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
                      child: Text(s.statusLine(), style: TextStyle(height: 1.45, color: scheme.onSurfaceVariant)),
                    ),
                    if (s.enabled && s.lastError != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 2, 16, 4),
                        child: Text(
                          s.lastError!,
                          style: TextStyle(color: AppColors.negative(context), fontWeight: FontWeight.w600),
                        ),
                      ),
                    if (s.busy)
                      const Padding(padding: EdgeInsets.fromLTRB(16, 6, 16, 0), child: LinearProgressIndicator()),
                    if (s.enabled)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(8, 4, 8, 6),
                        child: TextButton.icon(
                          onPressed: s.busy || working ? null : _syncNow,
                          icon: const Icon(Icons.sync_rounded),
                          label: Text(tr('এখনই সিঙ্ক', 'Sync now')),
                        ),
                      )
                    else
                      const SizedBox(height: 10),
                  ],
                ),
              ),
              SectionLabel(tr('কীভাবে কাজ করে', 'How it works')),
              SoftCard(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
                child: Column(
                  children: [
                    _point(
                      context,
                      Icons.edit_note_rounded,
                      tr('একই লেনদেন দুই জায়গায় বদলালে', 'The same entry changed on both'),
                      tr(
                        'সিঙ্ক হওয়ার আগে একই লেনদেন ফোন আর কম্পিউটার দুটোতে বদলালে, যেটা পরে বদলানো হয়েছে সেটাই থাকবে। আলাদা আলাদা লেনদেন কখনো হারায় না।',
                        'If one entry is changed on both before they sync, the later change is kept. Different entries are never lost.',
                      ),
                    ),
                    _point(
                      context,
                      Icons.category_outlined,
                      tr('ক্যাটাগরি', 'Categories'),
                      tr(
                        'দুই জায়গায় একই নামের ক্যাটাগরি থাকলে একটা হয়ে যায়। একটাতে মুছে ফেলা ক্যাটাগরি অন্যটাতে ব্যবহার হলে সেটা ফিরে আসে।',
                        'Categories with the same name become one. A category deleted on one device comes back if the other still uses it.',
                      ),
                    ),
                    _point(
                      context,
                      Icons.wifi_off_rounded,
                      tr('ইন্টারনেট ছাড়া', 'Without internet'),
                      tr(
                        'ইন্টারনেট না থাকলেও সব কাজ করে। ইন্টারনেট এলে জমে থাকা পরিবর্তন নিজে থেকেই সিঙ্ক হয়।',
                        'Everything works offline. Waiting changes sync by themselves when the internet is back.',
                      ),
                    ),
                    _point(
                      context,
                      Icons.lock_outline_rounded,
                      tr('গোপনীয়তা', 'Privacy'),
                      tr(
                        'হিসাব থাকে আপনার নিজের Drive-এর "Halal Hisab Backup" ফোল্ডারে একটা ফাইলে। অ্যাপ শুধু নিজের বানানো ফাইল দেখতে পারে। অ্যাপ লক ও সেটিংস প্রতিটা ডিভাইসে আলাদা।',
                        'The data is kept in one file in the "Halal Hisab Backup" folder of your own Drive. The app can only see files it made itself. App lock and settings stay separate on each device.',
                      ),
                    ),
                  ],
                ),
              ),
              if ((isDesktop && !DesktopAuth.configured) || (isWeb && !WebAuth.configured))
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 14, 4, 0),
                  child: Text(
                    tr(
                      'এই বিল্ডে Google সেটআপ নেই, তাই Drive সিঙ্ক এখনো চালু করা যাবে না।',
                      'This build has no Google setup yet, so Drive sync cannot be turned on yet.',
                    ),
                    style: TextStyle(color: AppColors.negative(context), fontWeight: FontWeight.w600),
                  ),
                ),
            ],
          ),
        ),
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
          Icon(icon, size: 22, color: AppColors.credit(context)),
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

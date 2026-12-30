import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../import_export/backup_service.dart';
import '../import_export/import_flow.dart';
import '../l10n/lang.dart';
import '../platform/platform.dart';
import '../state/app_state.dart';
import '../sync/drive_sync.dart';
import '../sync/first_sync_dialog.dart';
import '../theme/app_colors.dart';
import '../utils/bn_date.dart';
import '../widgets/glass.dart';
import 'desktop_auth_any.dart';
import 'drive_backup.dart';
import 'drive_client.dart';
import 'google_help.dart';
import 'sign_in_wait.dart';
import 'web_auth.dart';

/// ⋯ > Google Drive: sync, automatic backup and restore on one page, with one sign-in.
class DriveScreen extends StatefulWidget {
  const DriveScreen({super.key, this.resume});

  /// What to start with: "drive_on" (turn on), "sync_on", "sync_now", "backup_on", "backup_now" or
  /// "drive_restore". The web version carries on with it after Google's sign-in page.
  final String? resume;

  @override
  State<DriveScreen> createState() => _DriveScreenState();
}

class _DriveScreenState extends State<DriveScreen> {
  bool working = false;

  AppState get state => AppScope.read(context);
  DriveSync get sync => DriveSync.of(state);
  DriveBackup get backup => DriveBackup.of(state);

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
        showGoogleHelp(context, notConfigured: false, detail: err == 'access_denied' || err == 'no_drive' ? null : err);
        return;
      }
      switch (r) {
        case 'drive_on':
          _turnOn();
        case 'sync_on' when !sync.enabled:
          _toggleSync(true);
        case 'sync_now':
          _syncNow();
        case 'backup_on' when !backup.settings.enabled:
          _toggleBackup(true);
        case 'backup_now':
          _backupNow();
        case 'drive_restore':
          _restore();
      }
    });
  }

  void _snack(String m) {
    if (mounted && m.isNotEmpty) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  String _syncText(SyncOutcome o, String? msg) => switch (o) {
    SyncOutcome.done => tr('সিঙ্ক হয়েছে', 'Synced'),
    SyncOutcome.unchanged => tr('সব একই আছে, নতুন কিছু নেই', 'Everything is up to date'),
    SyncOutcome.offline => tr('ইন্টারনেট নেই। পরে নিজে থেকেই সিঙ্ক হবে।', 'No internet. It will sync by itself later.'),
    SyncOutcome.needsSignIn => tr('Google অ্যাকাউন্ট বাছাই করা হয়নি', 'No Google account was chosen'),
    SyncOutcome.tooNew => msg ?? '',
    SyncOutcome.busy => tr('একটু পরে আবার চেষ্টা করুন', 'Please try again in a moment'),
    SyncOutcome.failed => '${tr('সিঙ্ক হয়নি', 'Sync failed')}${msg == null ? '' : ': $msg'}',
    _ => '',
  };

  String _backupText(BackupOutcome o, String? msg) => switch (o) {
    BackupOutcome.done => tr('Google Drive-এ ব্যাকআপ হয়েছে', 'Backed up to Google Drive'),
    BackupOutcome.unchanged => tr('নতুন কিছু নেই, আগের ব্যাকআপই ঠিক আছে', 'Nothing new since the last backup'),
    BackupOutcome.empty => tr(
      'এখানে এখনো কোনো হিসাব নেই, তাই ব্যাকআপ হয়নি। প্রথম হিসাব এলে নিজে থেকেই শুরু হবে।',
      'There is nothing here to back up yet. It starts by itself with the first entry.',
    ),
    BackupOutcome.notConfigured => tr(
      'Google সেটআপ এখনো শেষ হয়নি। সেটআপ শেষ হলে আবার চালু করুন।',
      'Google setup is not finished yet. Turn this on again after the setup.',
    ),
    BackupOutcome.needsSignIn => tr('Google অ্যাকাউন্ট বাছাই করা হয়নি', 'No Google account was chosen'),
    BackupOutcome.offline => tr('ইন্টারনেট নেই। পরে আবার চেষ্টা হবে।', 'No internet. It will try again later.'),
    BackupOutcome.failed => '${tr('ব্যাকআপ হয়নি', 'Backup failed')}${msg == null ? '' : ': $msg'}',
    _ => '',
  };

  Future<void> _run(Future<void> Function() job) async {
    setState(() => working = true);
    try {
      await job();
    } catch (e) {
      _snack('${tr('সমস্যা হয়েছে', 'Something went wrong')}: $e');
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  /// Sync on, with the question when both sides have entries. True when it is on afterwards.
  Future<bool> _enableSync(String resume) async {
    var (o, msg, counts) = await withGoogleSignIn(context, () => sync.enable(), webResume: resume);
    if (!mounted) return false;
    if (o == SyncOutcome.needsChoice && counts != null) {
      final choice = await askFirstSync(context, counts);
      if (choice == null || !mounted) return false;
      (o, msg, _) = await withGoogleSignIn(context, () => sync.enable(choice: choice), webResume: resume);
      if (!mounted) return false;
    }
    if (o == SyncOutcome.notConfigured || o == SyncOutcome.needsSignIn) {
      await showGoogleHelp(context, notConfigured: o == SyncOutcome.notConfigured, detail: msg);
    } else {
      _snack(_syncText(o, msg));
    }
    return mounted && sync.enabled;
  }

  /// "Turn on with Google": sync first (it brings what the other devices have), then the backup.
  Future<void> _turnOn() async {
    var fresh = false;
    await _run(() async {
      if (!sync.enabled && !await _enableSync('drive_on')) return;
      if (!mounted) return;
      if (!backup.settings.enabled) {
        final (o, msg) = await withGoogleSignIn(context, backup.enable, webResume: 'backup_on');
        if (o == BackupOutcome.failed) _snack(_backupText(o, msg));
      }
      fresh = mounted && state.allTransactions.isEmpty && state.loans.isEmpty;
    });
    // A new phone, and no synced data in Drive: the old backups are what is wanted.
    if (fresh && mounted) await _restore(quiet: true);
  }

  Future<void> _toggleSync(bool on) => _run(() async {
    if (on) {
      await _enableSync('sync_on');
      return;
    }
    await sync.disable();
    _snack(
      tr(
        'সিঙ্ক বন্ধ। হিসাব এই ডিভাইসে আর Drive-এ যেমন ছিল তেমনই থাকবে।',
        'Sync is off. The data stays as it is on this device and in Drive.',
      ),
    );
  });

  Future<void> _syncNow() => _run(() async {
    final o = await withGoogleSignIn(context, () => sync.syncNow(interactive: true), webResume: 'sync_now');
    if (!mounted) return;
    if (o == SyncOutcome.notConfigured) {
      await showGoogleHelp(context, notConfigured: true, detail: sync.lastError);
    } else {
      _snack(_syncText(o, sync.lastError));
    }
  });

  Future<void> _backupResult(BackupOutcome o, String? msg) async {
    if (!mounted) return;
    if (o == BackupOutcome.notConfigured || o == BackupOutcome.needsSignIn) {
      await showGoogleHelp(context, notConfigured: o == BackupOutcome.notConfigured, detail: msg);
    } else {
      _snack(_backupText(o, msg));
    }
  }

  Future<void> _toggleBackup(bool on) => _run(() async {
    if (on) {
      final (o, msg) = await withGoogleSignIn(context, backup.enable, webResume: 'backup_on');
      await _backupResult(o, msg);
      return;
    }
    await backup.disable();
    _snack(
      tr(
        'অটো ব্যাকআপ বন্ধ। Drive-এর পুরোনো ব্যাকআপগুলো থেকে যাবে।',
        'Automatic backup is off. The backups already in Drive stay there.',
      ),
    );
  });

  Future<void> _backupNow() => _run(() async {
    final o = await withGoogleSignIn(
      context,
      () => backup.runIfDue(force: true, interactive: true),
      webResume: 'backup_now',
    );
    await _backupResult(o, backup.settings.lastError);
  });

  /// [quiet]: right after turning on, so say nothing when there is nothing.
  Future<void> _restore({bool quiet = false}) async {
    (List<DriveFile>, DriveClient)? found;
    await _run(() async => found = await withGoogleSignIn(context, backup.listBackups, webResume: 'drive_restore'));
    if (!mounted) return;
    if (found == null) {
      if (!quiet) _snack(tr('Google Drive-এ ঢোকা যায়নি', 'Could not open Google Drive'));
      return;
    }
    final (files, client) = found!;
    if (files.isEmpty) {
      client.close();
      if (!quiet) _snack(tr('Drive-এ এখনো কোনো ব্যাকআপ নেই', 'No backups in Drive yet'));
      return;
    }
    final pick = await showModalBottomSheet<DriveFile>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                quiet
                    ? tr(
                        'Drive-এ পুরোনো ব্যাকআপ আছে। কোনটা আনবেন?',
                        'There are backups in Drive. Which one do you want?',
                      )
                    : tr('কোন ব্যাকআপ ফেরত আনবেন?', 'Which backup to restore?'),
                style: Theme.of(ctx).textTheme.titleMedium,
              ),
            ),
            for (final f in files)
              ListTile(
                leading: const Icon(Icons.cloud_done_outlined, color: AppColors.brandGreen),
                title: Text(f.created == null ? f.name : '${fmtDateLong(f.created!)}, ${fmtTime(f.created!)}'),
                subtitle: Text('${nd((f.size / 1024).toStringAsFixed(0))} KB'),
                onTap: () => Navigator.pop(ctx, f),
              ),
          ],
        ),
      ),
    );
    if (pick == null || !mounted) {
      client.close();
      return;
    }
    Uint8List? bytes;
    await _run(() async => bytes = await client.download(pick.id));
    client.close();
    if (bytes == null || !mounted) return;
    final ImportBundle bundle;
    try {
      bundle = BackupService(AppScope.read(context)).parse(pick.name, utf8.decode(bytes!, allowMalformed: true));
    } catch (e) {
      _snack(e is FormatException ? e.message : tr('ফাইলটা চেনা যায়নি', 'Unrecognised file'));
      return;
    }
    await confirmAndImport(context, pick.name, bundle);
  }

  static String _when(DateTime? d) => d == null ? tr('এখনো হয়নি', 'not yet') : '${fmtDateLong(d)}, ${fmtTime(d)}';

  /// The top card once something is on: how it stands.
  (IconData, String, String) _state(DriveSync sync, DriveBackup backup) {
    final email = (sync.enabled ? sync.email : null) ?? backup.settings.email;
    final lines = [
      if (sync.enabled) '${tr('শেষ সিঙ্ক', 'Last sync')}: ${_when(sync.last)}',
      if (sync.enabled && sync.lastError != null) sync.lastError!,
      ?email,
    ];
    final (icon, title) = !sync.enabled
        ? (Icons.shield_outlined, tr('অটো ব্যাকআপ চালু', 'Automatic backup is on'))
        : sync.busy
        ? (Icons.cloud_sync_outlined, tr('সিঙ্ক হচ্ছে…', 'Syncing…'))
        : sync.lastError != null
        ? (Icons.cloud_off_outlined, tr('সিঙ্ক হয়নি', 'Not synced'))
        : sync.dirty
        ? (Icons.cloud_upload_outlined, tr('পরিবর্তন পাঠানো বাকি', 'Changes are waiting to be sent'))
        : (Icons.cloud_done_outlined, tr('সব সিঙ্ক হয়ে আছে', 'Everything is synced'));
    return (icon, title, lines.join('\n'));
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final sync = DriveSync.of(state), backup = DriveBackup.of(state);
    final noSetup = (isDesktop && !DesktopAuth.configured) || (isWeb && !WebAuth.configured);
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return GlassPage(
      title: 'Google Drive',
      body: ListenableBuilder(
        listenable: Listenable.merge([sync, backup]),
        builder: (context, _) {
          final b = backup.settings;
          final on = sync.enabled || b.enabled;
          final idle = !working && !sync.busy && !backup.busy;
          Widget tile(IconData icon, String title, String? sub, VoidCallback onTap) => ListTile(
            contentPadding: const EdgeInsets.fromLTRB(16, 4, 12, 4),
            leading: Icon(icon, color: AppColors.brandGreen),
            title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: sub == null ? null : Text(sub),
            trailing: const Icon(Icons.chevron_right_rounded),
            enabled: idle,
            onTap: onTap,
          );
          Widget head(IconData icon, String title, String sub) => Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: AppColors.brandGreen.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(icon, color: AppColors.brandGreen),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: text.titleMedium),
                    const SizedBox(height: 4),
                    Text(sub, style: const TextStyle(height: 1.45)),
                  ],
                ),
              ),
            ],
          );
          final (icon, title, sub) = _state(sync, backup);
          return AbsorbPointer(
            absorbing: working,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
              children: [
                if (!idle) const LinearProgressIndicator(),
                Glass(
                  radius: 24,
                  padding: const EdgeInsets.all(18),
                  child: on
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            head(icon, title, sub),
                            if (sync.enabled) ...[
                              const SizedBox(height: 12),
                              OutlinedButton.icon(
                                onPressed: idle ? _syncNow : null,
                                icon: const Icon(Icons.sync_rounded),
                                label: Text(tr('এখনই সিঙ্ক', 'Sync now')),
                              ),
                            ],
                          ],
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            head(
                              Icons.devices_rounded,
                              tr('সব ডিভাইসে একই হিসাব', 'The same data on every device'),
                              tr(
                                'একবার Google-এ সাইন ইন করলে সিঙ্ক আর অটো ব্যাকআপ দুটোই চালু হবে। পরে আলাদা করে বন্ধ করা যায়।',
                                'Sign in to Google once: sync and automatic backup both turn on. You can turn either off later.',
                              ),
                            ),
                            const SizedBox(height: 16),
                            BigButton(
                              label: tr('Google দিয়ে চালু করুন', 'Turn on with Google'),
                              icon: Icons.cloud_outlined,
                              onTap: idle ? _turnOn : null,
                            ),
                          ],
                        ),
                ),
                const SizedBox(height: 14),
                if (on) ...[
                  SoftCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SwitchListTile(
                          contentPadding: const EdgeInsets.fromLTRB(16, 4, 10, 4),
                          secondary: const Icon(Icons.sync_rounded, color: AppColors.brandGreen),
                          title: Text(tr('সিঙ্ক', 'Sync'), style: const TextStyle(fontWeight: FontWeight.w600)),
                          subtitle: Text(tr('সব ডিভাইসে একই হিসাব', 'The same data on every device')),
                          value: sync.enabled,
                          onChanged: idle ? _toggleSync : null,
                        ),
                        const Divider(indent: 60, endIndent: 16),
                        SwitchListTile(
                          contentPadding: const EdgeInsets.fromLTRB(16, 4, 10, 4),
                          secondary: const Icon(Icons.shield_outlined, color: AppColors.brandGreen),
                          title: Text(
                            tr('অটো ব্যাকআপ', 'Automatic backup'),
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(
                            b.enabled
                                ? '${tr('শেষ ব্যাকআপ', 'Last backup')}: ${_when(b.last)}'
                                : tr(
                                    'Drive-এ আলাদা কপি জমা থাকে, পুরোনো দিনে ফেরার জন্য',
                                    'Separate copies in Drive, to go back to an earlier day',
                                  ),
                          ),
                          value: b.enabled,
                          onChanged: idle ? _toggleBackup : null,
                        ),
                        if (b.enabled && b.lastError != null)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                            child: Text(
                              b.lastError!,
                              style: TextStyle(color: AppColors.negative(context), fontWeight: FontWeight.w600),
                            ),
                          ),
                        if (!b.enabled)
                          const SizedBox(height: 6)
                        else
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
                            child: PillToggle<BackupFrequency>(
                              dense: true,
                              values: BackupFrequency.values,
                              selected: b.frequency,
                              label: (f) => f.label,
                              onChanged: backup.setFrequency,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                ],
                SoftCard(
                  child: Column(
                    children: [
                      if (b.enabled) ...[
                        tile(Icons.cloud_upload_outlined, tr('এখনই ব্যাকআপ', 'Back up now'), null, _backupNow),
                        const Divider(indent: 60, endIndent: 16),
                      ],
                      tile(
                        Icons.restore_rounded,
                        tr('পুরোনো ব্যাকআপ ফেরত আনুন', 'Restore an old backup'),
                        tr('Drive-এ রাখা যেকোনো দিনের হিসাব', 'The data of any day kept in Drive'),
                        _restore,
                      ),
                    ],
                  ),
                ),
                if (noSetup)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(6, 14, 6, 0),
                    child: Text(
                      tr(
                        'এই বিল্ডে Google সেটআপ নেই, তাই এটা এখনো চালু করা যাবে না।',
                        'This build has no Google setup, so this cannot be turned on yet.',
                      ),
                      style: TextStyle(color: AppColors.negative(context), fontWeight: FontWeight.w600),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(6, 14, 6, 0),
                  child: Text(
                    tr(
                      'হিসাব থাকে শুধু আপনার নিজের Drive-এ, "Halal Hisab Backup" ফোল্ডারে।',
                      'The data stays only in your own Drive, in the "Halal Hisab Backup" folder.',
                    ),
                    style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13, height: 1.4),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

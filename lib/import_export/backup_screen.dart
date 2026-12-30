import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../backup/drive_backup.dart';
import '../backup/drive_client.dart';
import '../backup/sign_in_wait.dart';
import '../backup/web_auth.dart';
import '../l10n/lang.dart';
import '../platform/files.dart';
import '../platform/platform.dart';
import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../utils/bn_date.dart';
import '../widgets/glass.dart';
import 'ai_prompt.dart';
import 'backup_service.dart';
import 'import_flow.dart';
import 'import_screen.dart';
import 'table_import.dart';

/// Google Drive auto backup, saving/sharing backup files, and restore / bulk import.
class BackupScreen extends StatefulWidget {
  const BackupScreen({super.key, this.resume});

  /// Web version, back from Google's sign-in page: "backup_on", "backup_now" or
  /// "backup_restore" to carry on.
  final String? resume;

  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  DateTime? last;
  bool busy = false;

  BackupService get svc => BackupService(AppScope.read(context));

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final r = widget.resume;
      if (r != null) {
        final err = WebAuth.resumeError;
        WebAuth.resumeError = null;
        if (err != null) {
          // Google's page was closed, or the Drive box was not ticked.
          _googleSetupHelp(notConfigured: false, detail: err == 'access_denied' || err == 'no_drive' ? null : err);
        } else if (r == 'backup_on' && !drive.settings.enabled) {
          _toggleDrive(true);
        } else if (r == 'backup_now') {
          _backupNow();
        } else if (r == 'backup_restore') {
          _restoreFromDrive();
        }
      }
      final l = await svc.lastExport();
      if (mounted) setState(() => last = l);
    });
  }

  void _snack(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _run(Future<void> Function() job) async {
    setState(() => busy = true);
    try {
      await job();
    } catch (e) {
      if (mounted) _snack('${tr('সমস্যা হয়েছে', 'Something went wrong')}: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _saveFile({required bool csv}) => _run(() async {
    final s = svc;
    final content = csv ? s.exportCsv() : s.exportJson();
    final name = csv ? s.csvFileName() : s.jsonFileName();
    // A BOM at the start makes Excel show Bangla text correctly
    final bytes = Uint8List.fromList(utf8.encode(csv ? '﻿$content' : content));
    final saved = await saveFile(
      name,
      bytes,
      csv ? 'text/csv' : 'application/json',
      dialogTitle: tr('কোথায় সেভ করবেন?', 'Where to save?'),
    );
    if (saved == null) return;
    if (!csv) await s.markExported();
    final l = await s.lastExport();
    if (!mounted) return;
    setState(() => last = l);
    _snack('${tr('সেভ হয়েছে', 'Saved')}: $name');
  });

  Future<void> _share({required bool csv}) => _run(() async {
    final s = svc;
    final content = csv ? '﻿${s.exportCsv()}' : s.exportJson();
    // Web version: the browser allows sharing only straight after the tap, so nothing
    // is awaited before this.
    await shareFile(
      csv ? s.csvFileName() : s.jsonFileName(),
      Uint8List.fromList(utf8.encode(content)),
      csv ? 'text/csv' : 'application/json',
      subject: tr('হালাল হিসাব ব্যাকআপ', 'Halal Hisab backup'),
    );
    if (!csv) await s.markExported();
    final l = await s.lastExport();
    if (mounted) setState(() => last = l);
  });

  Future<void> _import() async {
    final f = await FilePicker.pickFile(type: FileType.any);
    if (f == null || !mounted) return;
    Uint8List bytes;
    try {
      bytes = await f.readAsBytes();
    } catch (e) {
      _snack('${tr('ফাইল পড়া যায়নি', 'Could not read the file')}: $e');
      return;
    }
    await _importBytes(f.name, bytes);
  }

  /// CSV text copied from an AI chat (see [showAiPromptSheet]).
  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (!mounted) return;
    if (text.isEmpty) {
      _snack(tr('ক্লিপবোর্ডে কোনো লেখা নেই। আগে CSV লেখাটা কপি করুন।', 'Nothing copied yet. Copy the CSV text first.'));
      return;
    }
    // AI chats often wrap the CSV in ``` code fences
    final clean = text.split(RegExp(r'\r?\n')).where((l) => !l.trimLeft().startsWith('```')).join('\n');
    await _importBytes('pasted.csv', Uint8List.fromList(utf8.encode(clean)));
  }

  /// A Halal Hisab JSON backup goes straight to the summary; any other file
  /// (CSV, Excel, PDF…) opens the column matching screen.
  Future<void> _importBytes(String name, Uint8List bytes) async {
    final s = svc;
    final head = utf8.decode(bytes.length > 64 ? bytes.sublist(0, 64) : bytes, allowMalformed: true).trimLeft();
    if (name.toLowerCase().endsWith('.json') || head.startsWith('{') || head.startsWith('\uFEFF{')) {
      ImportBundle bundle;
      try {
        bundle = s.parse(name, utf8.decode(bytes, allowMalformed: true));
      } catch (e) {
        _snack(e is FormatException ? e.message : tr('ফাইলটা চেনা যায়নি', 'Unrecognised file'));
        return;
      }
      if (!mounted) return;
      await confirmAndImport(context, name, bundle);
      return;
    }
    RawTable table;
    setState(() => busy = true);
    try {
      // let the progress bar show before a big PDF is read
      await Future<void>.delayed(const Duration(milliseconds: 50));
      table = readTable(name, bytes);
    } on TableReadException catch (e) {
      _snack(e.message);
      return;
    } catch (e) {
      _snack('${tr('ফাইলটা পড়া যায়নি', 'Could not read the file')}: $e');
      return;
    } finally {
      if (mounted) setState(() => busy = false);
    }
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute<bool>(
        builder: (_) => ImportMappingScreen(fileName: name, table: table),
      ),
    );
  }

  // ------------------------------------------------------------ Google Drive
  DriveBackup get drive => DriveBackup.of(AppScope.read(context));

  String _outcomeText(BackupOutcome o, String? msg) => switch (o) {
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

  Future<void> _toggleDrive(bool on) => _run(() async {
    final d = drive;
    if (on) {
      final (o, msg) = await withGoogleSignIn(context, d.enable, webResume: 'backup_on');
      if (!mounted) return;
      if (o == BackupOutcome.notConfigured || o == BackupOutcome.needsSignIn) {
        await _googleSetupHelp(notConfigured: o == BackupOutcome.notConfigured, detail: msg);
      } else {
        final t = _outcomeText(o, msg);
        if (t.isNotEmpty) _snack(t);
      }
    } else {
      await d.disable();
      if (mounted)
        _snack(
          tr(
            'Drive ব্যাকআপ বন্ধ। Drive-এর পুরনো ফাইল থেকে যাবে।',
            'Drive backup is off. Files already in Drive stay there.',
          ),
        );
    }
  });

  static const _package = 'com.nasirulislam.halal_hisab';
  static const _sha1 = '5B:43:57:EF:43:A8:B5:5C:0D:3F:19:C4:E4:41:88:2D:E8:41:AC:72';

  /// Shown when Google did not give the Drive permission. Most often the one-time
  /// Google Cloud setup (README) is missing or does not match this app.
  Future<void> _googleSetupHelp({required bool notConfigured, String? detail}) {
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
              _snack(tr('কপি হয়েছে', 'Copied'));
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

  Future<void> _backupNow() => _run(() async {
    final o = await withGoogleSignIn(
      context,
      () => drive.runIfDue(force: true, interactive: true),
      webResume: 'backup_now',
    );
    if (!mounted) return;
    if (o == BackupOutcome.notConfigured || o == BackupOutcome.needsSignIn) {
      await _googleSetupHelp(notConfigured: o == BackupOutcome.notConfigured, detail: drive.settings.lastError);
    } else {
      _snack(_outcomeText(o, drive.settings.lastError));
    }
  });

  Future<void> _restoreFromDrive() async {
    (List<DriveFile>, DriveClient)? found;
    await _run(() async => found = await withGoogleSignIn(context, drive.listBackups, webResume: 'backup_restore'));
    if (!mounted) return;
    if (found == null) {
      _snack(tr('Google Drive-এ ঢোকা যায়নি', 'Could not open Google Drive'));
      return;
    }
    final (files, client) = found!;
    if (files.isEmpty) {
      client.close();
      _snack(tr('Drive-এ এখনো কোনো ব্যাকআপ নেই', 'No backups in Drive yet'));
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
                tr('কোন ব্যাকআপ ফেরত আনবেন?', 'Which backup to restore?'),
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
    await _importBytes(pick.name, bytes!);
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final text = Theme.of(context).textTheme;
    final lastText = last == null ? tr('এখনো নেওয়া হয়নি', 'never') : '${fmtDateLong(last!)}, ${fmtTime(last!)}';

    Widget group(List<Widget> tiles) => SoftCard(
      child: Column(
        children: [
          for (var i = 0; i < tiles.length; i++) ...[if (i > 0) const Divider(indent: 60, endIndent: 16), tiles[i]],
        ],
      ),
    );
    Widget tile(IconData icon, String title, String? sub, VoidCallback onTap) => ListTile(
      contentPadding: const EdgeInsets.fromLTRB(16, 4, 12, 4),
      leading: Icon(icon, color: AppColors.brandGreen),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: sub == null ? null : Text(sub),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: onTap,
    );

    final d = DriveBackup.of(state);
    final csvNote = state.loans.isEmpty
        ? null
        : tr(
            'শুধু লেনদেন। ধারের হিসাব আছে JSON ব্যাকআপ আর রিপোর্টে।',
            'Transactions only. Loans are in the JSON backup and the report.',
          );

    return GlassPage(
      title: tr('ব্যাকআপ ও রিস্টোর', 'Backup & restore'),
      body: AbsorbPointer(
        absorbing: busy,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
          children: [
            if (busy) const LinearProgressIndicator(),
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
                    child: const Icon(Icons.shield_outlined, color: AppColors.brandGreen),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isWeb
                              ? tr('আপনার ডাটা এই ব্রাউজারে আছে', 'Your data stays in this browser')
                              : isDesktop
                              ? tr('আপনার ডাটা এই কম্পিউটারে আছে', 'Your data stays on this computer')
                              : tr('আপনার ডাটা শুধু এই ফোনে আছে', 'Your data stays on this phone'),
                          style: text.titleMedium,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          tr(
                            'মোট ${nd(state.allTransactions.length)}টি লেনদেন, ${nd(state.categories.length)}টি ক্যাটাগরি'
                                '${state.loans.isEmpty ? '' : ', ${nd(state.loans.length)}টি ধার'}।\n'
                                'শেষ ফাইল ব্যাকআপ: $lastText\n'
                                '${isWeb
                                    ? 'ফোন হারালে বা ব্রাউজারের ডাটা মুছে গেলে'
                                    : isDesktop
                                    ? 'কম্পিউটার হারালে বা বদলালে'
                                    : 'ফোন হারালে বা বদলালে'} যেন ডাটা না হারায়, নিচে Google Drive অটো ব্যাকআপ চালু রাখুন।',
                            '${state.allTransactions.length} transactions, ${state.categories.length} categories'
                                '${state.loans.isEmpty ? '' : ', ${loanCount(state.loans.length)}'}.\n'
                                'Last file backup: $lastText\n'
                                'So nothing is lost if the ${isWeb
                                    ? 'phone is lost or the browser data is cleared'
                                    : isDesktop
                                    ? 'computer is lost or replaced'
                                    : 'phone is lost or replaced'}, keep Google Drive backup on.',
                          ),
                          style: const TextStyle(height: 1.45),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            SectionLabel(tr('Google Drive-এ অটো ব্যাকআপ', 'Automatic Google Drive backup')),
            ListenableBuilder(listenable: d, builder: (context, _) => _driveCard(context, d)),
            SectionLabel(tr('ফাইল হিসেবে ব্যাকআপ (JSON)', 'Backup as a file (JSON)')),
            group([
              // The Windows app saves files; sharing is for the phone.
              if (!isDesktop)
                tile(
                  Icons.share_outlined,
                  tr('ব্যাকআপ শেয়ার করুন', 'Share backup'),
                  tr('Drive, Telegram, Email ইত্যাদিতে পাঠান', 'Send to Drive, Telegram, email…'),
                  () => _share(csv: false),
                ),
              tile(
                Icons.save_alt_rounded,
                isDesktop
                    ? tr('ফাইল হিসেবে সেভ করুন', 'Save as a file')
                    : tr('ফোনে ফাইল হিসেবে সেভ করুন', 'Save as a file on the phone'),
                tr('Downloads বা যেকোনো ফোল্ডারে', 'Downloads or any folder'),
                () => _saveFile(csv: false),
              ),
            ]),
            SectionLabel(tr('Excel / Sheets-এর জন্য (CSV)', 'For Excel / Sheets (CSV)')),
            group([
              if (!isDesktop)
                tile(Icons.table_view_outlined, tr('CSV শেয়ার করুন', 'Share CSV'), csvNote, () => _share(csv: true)),
              tile(Icons.save_alt_rounded, tr('CSV সেভ করুন', 'Save CSV'), csvNote, () => _saveFile(csv: true)),
            ]),
            SectionLabel(tr('রিস্টোর / একসাথে অনেক হিসাব ইমপোর্ট', 'Restore / bulk import')),
            group([
              tile(
                Icons.file_open_outlined,
                tr('ফাইল থেকে ইমপোর্ট', 'Import from a file'),
                tr(
                  'হালাল হিসাবের ব্যাকআপ, CSV, Excel (.xlsx) বা PDF। অন্য অ্যাপ বা ব্যাংকের ফাইলও চলে।',
                  'Halal Hisab backup, CSV, Excel (.xlsx) or PDF. Files from other apps and banks work too.',
                ),
                _import,
              ),
              tile(
                Icons.content_paste_rounded,
                tr('CSV লেখা পেস্ট করুন', 'Paste CSV text'),
                tr('AI চ্যাট থেকে কপি করা CSV লেখা', 'CSV text copied from an AI chat'),
                _paste,
              ),
            ]),
            SectionLabel(
              tr('আগে ফাইলটা হালাল হিসাবের ফরম্যাটে বানিয়ে নিন', 'First make your file in Halal Hisab format'),
            ),
            const AiPromptCard(),
          ],
        ),
      ),
    );
  }

  Widget _driveCard(BuildContext context, DriveBackup d) {
    final st = d.settings;
    final scheme = Theme.of(context).colorScheme;
    return SoftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SwitchListTile(
            contentPadding: const EdgeInsets.fromLTRB(16, 4, 10, 0),
            secondary: const Icon(Icons.cloud_sync_outlined, color: AppColors.brandGreen),
            title: Text(tr('Drive-এ ব্যাকআপ', 'Back up to Drive'), style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text(
              st.enabled && st.email != null
                  ? st.email!
                  : tr('শুধু আপনার নিজের Google Drive ব্যবহার হয়', 'Uses only your own Google Drive'),
            ),
            value: st.enabled,
            onChanged: busy || d.busy ? null : _toggleDrive,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
            child: Opacity(
              opacity: st.enabled ? 1 : 0.5,
              child: PillToggle<BackupFrequency>(
                dense: true,
                values: BackupFrequency.values,
                selected: st.frequency,
                label: (f) => f.label,
                onChanged: (f) => d.setFrequency(f),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Text(d.statusLine(), style: TextStyle(height: 1.45, color: scheme.onSurfaceVariant)),
          ),
          if (st.enabled && st.lastError != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 2, 16, 4),
              child: Text(
                st.lastError!,
                style: TextStyle(color: AppColors.negative(context), fontWeight: FontWeight.w600),
              ),
            ),
          if (d.busy) const Padding(padding: EdgeInsets.fromLTRB(16, 6, 16, 0), child: LinearProgressIndicator()),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 6),
            child: Row(
              children: [
                if (st.enabled)
                  TextButton.icon(
                    onPressed: d.busy ? null : _backupNow,
                    icon: const Icon(Icons.cloud_upload_outlined),
                    label: Text(tr('এখনই ব্যাকআপ', 'Back up now')),
                  ),
                const Spacer(),
                // Also while backup is off: a new phone needs the old data before anything else.
                TextButton.icon(
                  onPressed: d.busy ? null : _restoreFromDrive,
                  icon: const Icon(Icons.restore_rounded),
                  label: Text(tr('Drive থেকে ফেরত', 'Restore')),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

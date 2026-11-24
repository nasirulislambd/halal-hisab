import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../l10n/lang.dart';
import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../utils/bn_date.dart';
import '../utils/money.dart';
import '../widgets/glass.dart';
import 'backup_service.dart';

/// ব্যাকআপ ফাইল সেভ/শেয়ার, আর ফাইল থেকে রিস্টোর/ইম্পোর্ট।
class BackupScreen extends StatefulWidget {
  const BackupScreen({super.key});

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
    // CSV-এর শুরুতে BOM দিলে Excel বাংলা ঠিকমতো দেখায়
    final bytes = Uint8List.fromList(utf8.encode(csv ? '﻿$content' : content));
    final saved = await FilePicker.saveFile(
      dialogTitle: tr('কোথায় সেভ করবেন?', 'Where to save?'),
      fileName: name,
      bytes: bytes,
      mimeType: csv ? 'text/csv' : 'application/json',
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
    final file = await s.writeTemp(csv ? s.csvFileName() : s.jsonFileName(), content);
    await SharePlus.instance.share(
      ShareParams(files: [XFile(file.path)], subject: tr('হালাল হিসাব ব্যাকআপ', 'Halal Hisab backup')),
    );
    if (!csv) await s.markExported();
    final l = await s.lastExport();
    if (mounted) setState(() => last = l);
  });

  Future<void> _import() async {
    final f = await FilePicker.pickFile(type: FileType.any);
    if (f == null || !mounted) return;
    String content;
    try {
      final bytes = await f.readAsBytes();
      content = utf8.decode(bytes, allowMalformed: true);
    } catch (e) {
      _snack('${tr('ফাইল পড়া যায়নি', 'Could not read the file')}: $e');
      return;
    }
    final s = svc;
    ImportBundle bundle;
    try {
      bundle = s.parse(f.name, content);
    } catch (e) {
      _snack(e is FormatException ? e.message : tr('ফাইলটা চেনা যায়নি', 'Unrecognised file'));
      return;
    }
    if (bundle.rows.isEmpty) {
      _snack(tr('ফাইলে কোনো লেনদেন পাওয়া যায়নি', 'No transactions found in the file'));
      return;
    }
    if (!mounted) return;
    final mode = await _preview(f.name, bundle, s.countDuplicates(bundle), s.countNewCategories(bundle));
    if (mode == null || !mounted) return;

    ImportResult? result;
    await _run(() async => result = await s.apply(bundle, mode));
    if (result == null || !mounted) return;
    final r = result!;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.check_circle_rounded, color: AppColors.brandGreen, size: 44),
        title: Text(tr('ইম্পোর্ট শেষ', 'Import finished')),
        content: Text(
          tr('${nd(r.added)}টি লেনদেন যোগ হয়েছে।', '${r.added} transactions added.') +
              (r.skipped > 0
                  ? tr(
                      '\n${nd(r.skipped)}টি আগে থেকেই ছিল, বাদ দেওয়া হয়েছে।',
                      '\n${r.skipped} already existed and were skipped.',
                    )
                  : '') +
              (r.newCategories > 0
                  ? tr(
                      '\n${nd(r.newCategories)}টি নতুন ক্যাটাগরি তৈরি হয়েছে।',
                      '\n${r.newCategories} new categories created.',
                    )
                  : ''),
        ),
        actions: [
          if (r.added > 0)
            TextButton(
              onPressed: () async {
                Navigator.pop(ctx);
                final n = await s.undoImport(r.source);
                if (mounted) _snack(tr('${nd(n)}টি লেনদেন ফেরত নেওয়া হয়েছে', '$n transactions removed'));
              },
              child: Text(tr('এই ইম্পোর্ট ফেরত নিন', 'Undo this import')),
            ),
          FilledButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('ঠিক আছে', 'OK'))),
        ],
      ),
    );
  }

  Future<ImportMode?> _preview(String name, ImportBundle b, int dups, int newCats) {
    final range = b.firstDate == null ? '' : '${fmtDate(b.firstDate!)} – ${fmtDate(b.lastDate!)}';
    return showDialog<ImportMode>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('ইম্পোর্টের আগে দেখে নিন', 'Check before importing')),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(name, style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 10),
              _kv(tr('লেনদেন', 'Transactions'), nd(b.rows.length)),
              _kv(tr('তারিখ', 'Dates'), range),
              _kv(tr('মোট আয়', 'Total income'), formatMoney(b.totalCredit, withSymbol: true)),
              _kv(tr('মোট খরচ', 'Total expense'), formatMoney(b.totalDebit, withSymbol: true)),
              _kv(
                tr('ব্যালেন্স', 'Balance'),
                formatMoney(b.totalCredit - b.totalDebit, withSymbol: true, showPlus: true),
              ),
              _kv(tr('নতুন ক্যাটাগরি', 'New categories'), nd(newCats)),
              if (dups > 0)
                _kv(
                  tr('আগে থেকেই আছে', 'Already present'),
                  tr('${nd(dups)}টি (মেশালে বাদ যাবে)', '$dups (skipped when merging)'),
                ),
              if (b.errors.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  tr('${nd(b.errors.length)}টি লাইন পড়া যায়নি:', '${b.errors.length} lines could not be read:'),
                  style: TextStyle(color: AppColors.negative(context), fontWeight: FontWeight.w700),
                ),
                for (final e in b.errors.take(5)) Text(e, style: const TextStyle(fontSize: 12)),
              ],
              const SizedBox(height: 12),
              Text(
                tr(
                  '"মিশিয়ে নিন" = এখনকার ডাটা থাকবে, নতুনগুলো যোগ হবে।\n'
                      '"সব বদলে দিন" = এখনকার সব মুছে শুধু ফাইলের ডাটা থাকবে (ফোন বদলের পর রিস্টোরের জন্য)।',
                  '"Merge" = keep current data and add the new rows.\n'
                      '"Replace all" = delete current data and keep only the file (for restoring on a new phone).',
                ),
                style: const TextStyle(fontSize: 13),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('বাতিল', 'Cancel'))),
          TextButton(
            onPressed: () async {
              final sure = await showDialog<bool>(
                context: ctx,
                builder: (c2) => AlertDialog(
                  title: Text(tr('সব বদলে দেবেন?', 'Replace everything?')),
                  content: Text(
                    tr(
                      'ফোনের এখনকার সব লেনদেন ও ক্যাটাগরি মুছে যাবে। (নিরাপত্তার জন্য অ্যাপের ভেতরে একটা কপি রাখা হবে।)',
                      'All current transactions and categories on this phone will be deleted. (A safety copy is kept inside the app.)',
                    ),
                  ),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(c2, false), child: Text(tr('না', 'No'))),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.ink,
                        foregroundColor: Colors.white,
                        minimumSize: const Size(96, 44),
                      ),
                      onPressed: () => Navigator.pop(c2, true),
                      child: Text(tr('হ্যাঁ, বদলে দিন', 'Yes, replace')),
                    ),
                  ],
                ),
              );
              if (sure == true && ctx.mounted) Navigator.pop(ctx, ImportMode.replace);
            },
            child: Text(tr('সব বদলে দিন', 'Replace all')),
          ),
          FilledButton(onPressed: () => Navigator.pop(ctx, ImportMode.merge), child: Text(tr('মিশিয়ে নিন', 'Merge'))),
        ],
      ),
    );
  }

  Widget _kv(String k, String v) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      children: [
        SizedBox(width: 120, child: Text(k)),
        Expanded(
          child: Text(v, style: const TextStyle(fontWeight: FontWeight.w600)),
        ),
      ],
    ),
  );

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
                          tr('আপনার ডাটা শুধু এই ফোনে আছে', 'Your data stays on this phone'),
                          style: text.titleMedium,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          tr(
                            'মোট ${nd(state.allTransactions.length)}টি লেনদেন, ${nd(state.categories.length)}টি ক্যাটাগরি।\n'
                                'শেষ ব্যাকআপ: $lastText\n'
                                'ফোন হারালে বা বদলালে যেন ডাটা না হারায়, মাঝে মাঝে ব্যাকআপ ফাইল Google Drive/Telegram-এ পাঠিয়ে রাখুন।',
                            '${state.allTransactions.length} transactions, ${state.categories.length} categories.\n'
                                'Last backup: $lastText\n'
                                'So nothing is lost if the phone is lost or replaced, send a backup file to Google Drive/Telegram now and then.',
                          ),
                          style: const TextStyle(height: 1.45),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            SectionLabel(tr('সম্পূর্ণ ব্যাকআপ (JSON)', 'Full backup (JSON)')),
            group([
              tile(
                Icons.share_outlined,
                tr('ব্যাকআপ শেয়ার করুন', 'Share backup'),
                tr('Drive, Telegram, Email ইত্যাদিতে পাঠান', 'Send to Drive, Telegram, email…'),
                () => _share(csv: false),
              ),
              tile(
                Icons.save_alt_rounded,
                tr('ফোনে ফাইল হিসেবে সেভ করুন', 'Save as a file on the phone'),
                tr('Downloads বা যেকোনো ফোল্ডারে', 'Downloads or any folder'),
                () => _saveFile(csv: false),
              ),
            ]),
            SectionLabel(tr('Excel / Sheets-এর জন্য (CSV)', 'For Excel / Sheets (CSV)')),
            group([
              tile(Icons.table_view_outlined, tr('CSV শেয়ার করুন', 'Share CSV'), null, () => _share(csv: true)),
              tile(Icons.save_alt_rounded, tr('CSV সেভ করুন', 'Save CSV'), null, () => _saveFile(csv: true)),
            ]),
            SectionLabel(tr('রিস্টোর / ইম্পোর্ট', 'Restore / import')),
            group([
              tile(
                Icons.file_open_outlined,
                tr('ফাইল থেকে ইম্পোর্ট', 'Import from file'),
                tr(
                  'হালাল হিসাবের JSON ব্যাকআপ, বা CSV (date, type/category, note, amount)',
                  'Halal Hisab JSON backup, or CSV (date, type/category, note, amount)',
                ),
                _import,
              ),
            ]),
          ],
        ),
      ),
    );
  }
}

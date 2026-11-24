import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../utils/bn_date.dart';
import '../utils/money.dart';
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
      if (mounted) _snack('সমস্যা হয়েছে: $e');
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
        final path = await FilePicker.platform.saveFile(
          dialogTitle: 'কোথায় সেভ করবেন?',
          fileName: name,
          bytes: bytes,
        );
        if (path == null) return;
        if (!csv) await s.markExported();
        final l = await s.lastExport();
        if (!mounted) return;
        setState(() => last = l);
        _snack('সেভ হয়েছে: $name');
      });

  Future<void> _share({required bool csv}) => _run(() async {
        final s = svc;
        final content = csv ? '﻿${s.exportCsv()}' : s.exportJson();
        final file = await s.writeTemp(csv ? s.csvFileName() : s.jsonFileName(), content);
        await SharePlus.instance.share(ShareParams(
          files: [XFile(file.path)],
          subject: 'হালাল হিসাব ব্যাকআপ',
        ));
        if (!csv) await s.markExported();
        final l = await s.lastExport();
        if (mounted) setState(() => last = l);
      });

  Future<void> _import() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.any,
      withData: true,
    );
    if (picked == null || picked.files.isEmpty || !mounted) return;
    final f = picked.files.first;
    String content;
    try {
      final bytes = f.bytes ?? await File(f.path!).readAsBytes();
      content = utf8.decode(bytes, allowMalformed: true);
    } catch (e) {
      _snack('ফাইল পড়া যায়নি: $e');
      return;
    }
    final s = svc;
    ImportBundle bundle;
    try {
      bundle = s.parse(f.name, content);
    } catch (e) {
      _snack(e is FormatException ? e.message : 'ফাইলটা চেনা যায়নি');
      return;
    }
    if (bundle.rows.isEmpty) {
      _snack('ফাইলে কোনো লেনদেন পাওয়া যায়নি');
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
        icon: const Icon(Icons.check_circle, color: AppColors.brandGreen, size: 40),
        title: const Text('ইম্পোর্ট শেষ'),
        content: Text(
          '${r.added}টি লেনদেন যোগ হয়েছে।'
          '${r.skipped > 0 ? '\n${r.skipped}টি আগে থেকেই ছিল, বাদ দেওয়া হয়েছে।' : ''}'
          '${r.newCategories > 0 ? '\n${r.newCategories}টি নতুন ক্যাটাগরি তৈরি হয়েছে।' : ''}',
        ),
        actions: [
          if (r.added > 0)
            TextButton(
              onPressed: () async {
                Navigator.pop(ctx);
                final n = await s.undoImport(r.source);
                if (mounted) _snack('$nটি লেনদেন ফেরত নেওয়া হয়েছে');
              },
              child: const Text('এই ইম্পোর্ট ফেরত নিন'),
            ),
          FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('ঠিক আছে')),
        ],
      ),
    );
  }

  Future<ImportMode?> _preview(String name, ImportBundle b, int dups, int newCats) {
    final range = b.firstDate == null ? '' : '${fmtDate(b.firstDate!)} – ${fmtDate(b.lastDate!)}';
    return showDialog<ImportMode>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ইম্পোর্টের আগে দেখে নিন'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(name, style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 10),
              _kv('লেনদেন', '${b.rows.length}টি'),
              _kv('তারিখ', range),
              _kv('মোট আয়', formatMoney(b.totalCredit, withSymbol: true)),
              _kv('মোট খরচ', formatMoney(b.totalDebit, withSymbol: true)),
              _kv('ব্যালেন্স', formatMoney(b.totalCredit - b.totalDebit, withSymbol: true, showPlus: true)),
              _kv('নতুন ক্যাটাগরি', '$newCatsটি'),
              if (dups > 0) _kv('আগে থেকেই আছে', '$dupsটি (মেশালে বাদ যাবে)'),
              if (b.errors.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text('${b.errors.length}টি লাইন পড়া যায়নি:',
                    style: const TextStyle(color: AppColors.negative, fontWeight: FontWeight.w600)),
                for (final e in b.errors.take(5)) Text(e, style: const TextStyle(fontSize: 12)),
              ],
              const SizedBox(height: 12),
              const Text(
                '"মিশিয়ে নিন" = এখনকার ডাটা থাকবে, নতুনগুলো যোগ হবে।\n'
                '"সব বদলে দিন" = এখনকার সব মুছে শুধু ফাইলের ডাটা থাকবে (ফোন বদলের পর রিস্টোরের জন্য)।',
                style: TextStyle(fontSize: 13),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('বাতিল')),
          TextButton(
            onPressed: () async {
              final sure = await showDialog<bool>(
                context: ctx,
                builder: (c2) => AlertDialog(
                  title: const Text('সব বদলে দেবেন?'),
                  content: const Text('ফোনের এখনকার সব লেনদেন ও ক্যাটাগরি মুছে যাবে। (নিরাপত্তার জন্য অ্যাপের ভেতরে একটা কপি রাখা হবে।)'),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(c2, false), child: const Text('না')),
                    FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: AppColors.negative),
                      onPressed: () => Navigator.pop(c2, true),
                      child: const Text('হ্যাঁ, বদলে দিন'),
                    ),
                  ],
                ),
              );
              if (sure == true && ctx.mounted) Navigator.pop(ctx, ImportMode.replace);
            },
            child: const Text('সব বদলে দিন'),
          ),
          FilledButton(onPressed: () => Navigator.pop(ctx, ImportMode.merge), child: const Text('মিশিয়ে নিন')),
        ],
      ),
    );
  }

  Widget _kv(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            SizedBox(width: 120, child: Text(k)),
            Expanded(child: Text(v, style: const TextStyle(fontWeight: FontWeight.w600))),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('ব্যাকআপ ও রিস্টোর')),
      body: AbsorbPointer(
        absorbing: busy,
        child: ListView(
          padding: const EdgeInsets.all(14),
          children: [
            if (busy) const LinearProgressIndicator(),
            Card(
              color: Theme.of(context).brightness == Brightness.light ? AppColors.mintTint : null,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('আপনার ডাটা শুধু এই ফোনে আছে', style: text.titleMedium),
                    const SizedBox(height: 6),
                    Text(
                      'মোট ${state.allTransactions.length}টি লেনদেন, ${state.categories.length}টি ক্যাটাগরি।\n'
                      'শেষ ব্যাকআপ: ${last == null ? 'এখনো নেওয়া হয়নি' : '${fmtDateLong(last!)}, ${fmtTime(last!)}'}\n'
                      'ফোন হারালে বা বদলালে যেন ডাটা না হারায়, মাঝে মাঝে ব্যাকআপ ফাইল Google Drive/Telegram-এ পাঠিয়ে রাখুন।',
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text('  সম্পূর্ণ ব্যাকআপ (JSON)', style: text.titleSmall),
            ListTile(
              leading: const Icon(Icons.share_outlined),
              title: const Text('ব্যাকআপ শেয়ার করুন'),
              subtitle: const Text('Drive, Telegram, Email ইত্যাদিতে পাঠান'),
              onTap: () => _share(csv: false),
            ),
            ListTile(
              leading: const Icon(Icons.save_alt),
              title: const Text('ফোনে ফাইল হিসেবে সেভ করুন'),
              subtitle: const Text('Downloads বা যেকোনো ফোল্ডারে'),
              onTap: () => _saveFile(csv: false),
            ),
            const Divider(),
            Text('  Excel / Sheets-এর জন্য (CSV)', style: text.titleSmall),
            ListTile(
              leading: const Icon(Icons.table_view_outlined),
              title: const Text('CSV শেয়ার করুন'),
              onTap: () => _share(csv: true),
            ),
            ListTile(
              leading: const Icon(Icons.save_alt),
              title: const Text('CSV সেভ করুন'),
              onTap: () => _saveFile(csv: true),
            ),
            const Divider(),
            Text('  রিস্টোর / ইম্পোর্ট', style: text.titleSmall),
            ListTile(
              leading: const Icon(Icons.file_open_outlined, color: AppColors.brandGreen),
              title: const Text('ফাইল থেকে ইম্পোর্ট'),
              subtitle: const Text('হালাল হিসাবের JSON ব্যাকআপ, বা CSV (date, type/category, note, amount)'),
              onTap: _import,
            ),
          ],
        ),
      ),
    );
  }
}

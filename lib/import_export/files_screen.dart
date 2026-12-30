import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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

/// ⋯ > Files & import: saving / sharing the data as a file, and importing files.
class FilesScreen extends StatefulWidget {
  const FilesScreen({super.key});

  @override
  State<FilesScreen> createState() => _FilesScreenState();
}

class _FilesScreenState extends State<FilesScreen> {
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

    final csvNote = state.loans.isEmpty
        ? null
        : tr(
            'শুধু লেনদেন। ধারের হিসাব আছে JSON ব্যাকআপ আর রিপোর্টে।',
            'Transactions only. Loans are in the JSON backup and the report.',
          );

    return GlassPage(
      title: tr('ফাইল ও ইমপোর্ট', 'Files & import'),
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
                                    : 'ফোন হারালে বা বদলালে'} যেন ডাটা না হারায়, মেনুর Google Drive পাতা থেকে অটো ব্যাকআপ চালু রাখুন।',
                            '${state.allTransactions.length} transactions, ${state.categories.length} categories'
                                '${state.loans.isEmpty ? '' : ', ${loanCount(state.loans.length)}'}.\n'
                                'Last file backup: $lastText\n'
                                'So nothing is lost if the ${isWeb
                                    ? 'phone is lost or the browser data is cleared'
                                    : isDesktop
                                    ? 'computer is lost or replaced'
                                    : 'phone is lost or replaced'}, keep automatic backup on (menu › Google Drive).',
                          ),
                          style: const TextStyle(height: 1.45),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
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
}

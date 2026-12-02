import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../data/models.dart';
import '../filters/filter_criteria.dart';
import '../filters/period.dart';
import '../l10n/lang.dart';
import '../platform/open_file.dart';
import '../platform/platform.dart';
import '../state/app_state.dart';
import '../theme/app_colors.dart';
import '../utils/bn_date.dart';
import '../utils/money.dart';
import '../widgets/glass.dart';
import 'report_renderer.dart';
import 'report_xlsx.dart';

enum _Range { current, all, custom }

enum _Format { pdf, excel }

/// PDF or Excel report: period (current view / all / chosen dates), income/expense, categories,
/// arranged by date or by category.
class ReportScreen extends StatefulWidget {
  const ReportScreen({super.key});

  @override
  State<ReportScreen> createState() => _ReportScreenState();
}

class _ReportScreenState extends State<ReportScreen> {
  _Range range = _Range.current;
  DateTime? from;
  DateTime? to;
  TypeFilter type = TypeFilter.both;
  Set<int> cats = {}; // empty = all
  bool byCategory = false;
  _Format format = _Format.pdf;

  bool busy = false;
  String? progress;
  Uint8List? pdf;
  int pages = 0;
  String fileName = '';

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    from = DateTime(now.year, now.month, 1);
    to = now;
  }

  void _changed(VoidCallback f) => setState(() {
    f();
    pdf = null;
  });

  List<Txn> _selected(AppState s) {
    if (range == _Range.current) return s.visible;
    final w = range == _Range.all
        ? const DateWindow(null, null)
        : PeriodSelection(PeriodKind.custom, customFrom: from, customTo: to).window();
    final picked = s.withSubs(cats);
    return s.allTransactions.where((t) {
      if (!w.contains(t.dateTime)) return false;
      if (type == TypeFilter.credit && t.type != TxType.credit) return false;
      if (type == TypeFilter.debit && t.type != TxType.debit) return false;
      if (picked.isNotEmpty && !picked.contains(t.categoryId)) return false;
      return true;
    }).toList();
  }

  String _rangeText(AppState s) => switch (range) {
    _Range.current => s.window.describe(),
    _Range.all => tr('সব সময়', 'All time'),
    _Range.custom => PeriodSelection(PeriodKind.custom, customFrom: from, customTo: to).window().describe(),
  };

  String _filterText(AppState s) {
    if (range == _Range.current) {
      return s.filterActive ? '${tr('ফিল্টার', 'Filter')}: ${s.filter.describe(s.categoryLabels)}' : '';
    }
    final parts = <String>[];
    if (type != TypeFilter.both) parts.add(type.label);
    if (cats.isNotEmpty) {
      final names = cats.map((id) => s.categoryLabels[id]).whereType<String>().toList();
      parts.add('${tr('ক্যাটাগরি', 'Categories')}: ${names.join(', ')}');
    }
    return parts.join(' · ');
  }

  Future<void> _generate() async {
    final s = AppScope.read(context);
    setState(() {
      busy = true;
      pdf = null;
      progress = tr('সাজানো হচ্ছে…', 'Preparing…');
    });
    try {
      final data = ReportData(
        txns: _selected(s),
        categories: s.categoryById,
        labels: s.categoryLabels,
        rangeText: _rangeText(s),
        filterText: _filterText(s),
        groupByCategory: byCategory,
      );
      final now = DateTime.now();
      final stamp = '${now.year}${two(now.month)}${two(now.day)}-${two(now.hour)}${two(now.minute)}';
      if (format == _Format.excel) {
        await Future<void>.delayed(const Duration(milliseconds: 30));
        final bytes = buildReportXlsx(data);
        if (!mounted) return;
        setState(() {
          pdf = bytes;
          pages = 0;
          fileName = 'halal-hisab-report-$stamp.xlsx';
        });
        return;
      }
      final r = ReportRenderer(data);
      final bytes = await r.build(
        onProgress: (d, t) {
          if (mounted) {
            setState(() => progress = tr('পৃষ্ঠা ${nd(d)} / ${nd(t)} তৈরি হচ্ছে…', 'Page $d of $t…'));
          }
        },
      );
      if (!mounted) return;
      setState(() {
        pdf = Uint8List.fromList(bytes);
        pages = r.pageCount;
        fileName = 'halal-hisab-report-$stamp.pdf';
      });
    } catch (e) {
      if (mounted) _snack('${tr('সমস্যা হয়েছে', 'Something went wrong')}: $e');
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          progress = null;
        });
      }
    }
  }

  static const _xlsxMime = 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
  String get _mime => fileName.endsWith('.xlsx') ? _xlsxMime : 'application/pdf';

  Future<void> _share() async {
    final dir = await getTemporaryDirectory();
    final f = File(p.join(dir.path, fileName));
    await f.writeAsBytes(pdf!, flush: true);
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(f.path, mimeType: _mime)],
        subject: tr('হালাল হিসাব রিপোর্ট', 'Halal Hisab report'),
      ),
    );
  }

  Future<void> _save() async {
    final saved = await FilePicker.saveFile(
      dialogTitle: tr('কোথায় সেভ করবেন?', 'Where to save?'),
      fileName: fileName,
      bytes: pdf!,
      mimeType: _mime,
    );
    if (saved == null || !mounted) return;
    if (isDesktop) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${tr('সেভ হয়েছে', 'Saved')}: $fileName'),
          action: SnackBarAction(label: tr('খুলুন', 'Open'), onPressed: () => openWithDefaultApp(saved.toFilePath())),
        ),
      );
    } else {
      _snack('${tr('সেভ হয়েছে', 'Saved')}: $fileName');
    }
  }

  void _snack(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _pickRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year + 5),
      initialDateRange: DateTimeRange(start: from ?? now, end: to ?? now),
      helpText: tr('তারিখ বাছাই করুন', 'Choose dates'),
    );
    if (picked != null) {
      _changed(() {
        from = picked.start;
        to = picked.end;
      });
    }
  }

  Future<void> _pickCategories() async {
    final s = AppScope.read(context);
    final result = await showModalBottomSheet<Set<int>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _CategoryMultiPicker(all: s.categoriesByUsage(), initial: cats, usage: s.usage),
    );
    if (result != null) _changed(() => cats = result);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final list = _selected(s);
    final credit = list.where((t) => t.type == TxType.credit).fold(0, (a, t) => a + t.amount);
    final debit = list.where((t) => t.type == TxType.debit).fold(0, (a, t) => a + t.amount);
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    return GlassPage(
      title: tr('রিপোর্ট', 'Report'),
      body: AbsorbPointer(
        absorbing: busy,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
          children: [
            SectionLabel(tr('ফাইলের ধরন', 'File type')),
            SoftCard(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  PillToggle<_Format>(
                    values: _Format.values,
                    selected: format,
                    label: (f) => f == _Format.pdf ? 'PDF' : 'Excel (.xlsx)',
                    onChanged: (f) => _changed(() => format = f),
                    dense: true,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    format == _Format.pdf
                        ? tr('পড়া, প্রিন্ট বা কাউকে পাঠানোর জন্য।', 'To read, print or send to someone.')
                        : tr(
                            'Excel / Google Sheets-এ খোলা যায়, আর এই ফাইল আবার হালাল হিসাবে ইমপোর্টও করা যায়।',
                            'Opens in Excel / Google Sheets, and can be imported back into Halal Hisab.',
                          ),
                    style: TextStyle(color: scheme.onSurfaceVariant, height: 1.4),
                  ),
                ],
              ),
            ),
            SectionLabel(tr('কোন সময়ের হিসাব', 'Which period')),
            SoftCard(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  PillToggle<_Range>(
                    values: _Range.values,
                    selected: range,
                    label: (r) => switch (r) {
                      _Range.current => tr('এখন যা দেখছেন', 'Current view'),
                      _Range.all => tr('সব সময়', 'All time'),
                      _Range.custom => tr('তারিখ বাছুন', 'Pick dates'),
                    },
                    onChanged: (r) => _changed(() => range = r),
                    dense: true,
                  ),
                  const SizedBox(height: 12),
                  if (range == _Range.current)
                    Text(
                      [_rangeText(s), if (_filterText(s).isNotEmpty) _filterText(s)].join('\n'),
                      style: TextStyle(color: scheme.onSurfaceVariant, height: 1.4),
                    )
                  else if (range == _Range.custom)
                    OutlinedButton.icon(
                      onPressed: _pickRange,
                      icon: const Icon(Icons.date_range_rounded, size: 18),
                      label: Text('${fmtDate(from!)}  –  ${fmtDate(to!)}'),
                    )
                  else
                    Text(
                      tr('শুরু থেকে আজ পর্যন্ত সব লেনদেন', 'Every transaction from the start until today'),
                      style: TextStyle(color: scheme.onSurfaceVariant),
                    ),
                ],
              ),
            ),
            if (range != _Range.current) ...[
              SectionLabel(tr('আয় / খরচ', 'Income / expense')),
              SoftCard(
                padding: const EdgeInsets.all(14),
                child: PillToggle<TypeFilter>(
                  values: TypeFilter.values,
                  selected: type,
                  label: (t) => t.label,
                  onChanged: (t) => _changed(() => type = t),
                  dense: true,
                ),
              ),
              SectionLabel(tr('ক্যাটাগরি', 'Categories')),
              SoftCard(
                child: ListTile(
                  contentPadding: const EdgeInsets.fromLTRB(16, 4, 12, 4),
                  leading: const Icon(Icons.category_outlined, color: AppColors.brandGreen),
                  title: Text(
                    cats.isEmpty
                        ? tr('সব ক্যাটাগরি', 'All categories')
                        : tr('${nd(cats.length)}টি ক্যাটাগরি', '${cats.length} categories'),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: cats.isEmpty
                      ? null
                      : Text(
                          cats.map((id) => s.categoryLabels[id]).whereType<String>().join(', '),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: _pickCategories,
                ),
              ),
            ],
            SectionLabel(tr('কীভাবে সাজাবে', 'Arrange by')),
            SoftCard(
              padding: const EdgeInsets.all(14),
              child: PillToggle<bool>(
                values: const [false, true],
                selected: byCategory,
                label: (v) => v ? tr('ক্যাটাগরি অনুযায়ী', 'Category') : tr('তারিখ অনুযায়ী', 'Date'),
                onChanged: (v) => _changed(() => byCategory = v),
                dense: true,
              ),
            ),
            const SizedBox(height: 16),
            Glass(
              radius: 24,
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Expanded(child: _mini(context, tr('লেনদেন', 'Transactions'), nd(list.length), scheme.onSurface)),
                  Expanded(child: _mini(context, tr('আয়', 'Income'), formatMoney(credit), AppColors.credit(context))),
                  Expanded(child: _mini(context, tr('খরচ', 'Expense'), formatMoney(debit), AppColors.debit(context))),
                ],
              ),
            ),
            const SizedBox(height: 16),
            if (pdf == null)
              BigButton(
                label: busy
                    ? (progress ?? '')
                    : (format == _Format.pdf
                          ? tr('PDF তৈরি করুন', 'Create PDF')
                          : tr('Excel তৈরি করুন', 'Create Excel')),
                icon: busy ? null : (format == _Format.pdf ? Icons.picture_as_pdf_rounded : Icons.grid_on_rounded),
                onTap: busy ? null : _generate,
              )
            else
              SoftCard(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.check_circle_rounded, color: AppColors.brandGreen, size: 28),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            format == _Format.pdf
                                ? tr('PDF তৈরি হয়েছে', 'PDF is ready')
                                : tr('Excel ফাইল তৈরি হয়েছে', 'Excel file is ready'),
                            style: text.titleMedium,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      pages > 0
                          ? '$fileName\n${tr('${nd(pages)} পৃষ্ঠা', '$pages pages')} · ${nd((pdf!.length / 1024 / 1024).toStringAsFixed(1))} MB'
                          : '$fileName\n${nd((pdf!.length / 1024).toStringAsFixed(0))} KB',
                      style: TextStyle(color: scheme.onSurfaceVariant, height: 1.4),
                    ),
                    const SizedBox(height: 14),
                    // The Windows app only saves (then offers to open the file).
                    if (isDesktop)
                      BigButton(label: tr('সেভ', 'Save'), icon: Icons.save_alt_rounded, height: 50, onTap: _save)
                    else
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _save,
                              icon: const Icon(Icons.save_alt_rounded),
                              label: Text(tr('সেভ', 'Save')),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: BigButton(
                              label: tr('শেয়ার', 'Share'),
                              icon: Icons.share_rounded,
                              height: 50,
                              onTap: _share,
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            const SizedBox(height: 12),
            Text(
              tr(
                isDesktop
                    ? 'ফাইল শুধু এই কম্পিউটারেই তৈরি হয়। সেভ না করলে কোথাও যায় না।'
                    : 'ফাইল শুধু আপনার ফোনেই তৈরি হয়। শেয়ার বা সেভ না করলে কোথাও যায় না।',
                isDesktop
                    ? 'The file is made on this computer and goes nowhere unless you save it.'
                    : 'The file is made on your phone and goes nowhere unless you share or save it.',
              ),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }

  Widget _mini(BuildContext context, String label, String value, Color color) => Column(
    children: [
      Text(label, style: TextStyle(fontSize: 12.5, color: Theme.of(context).colorScheme.onSurfaceVariant)),
      const SizedBox(height: 2),
      FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          value,
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: color),
        ),
      ),
    ],
  );
}

class _CategoryMultiPicker extends StatefulWidget {
  const _CategoryMultiPicker({required this.all, required this.initial, required this.usage});
  final List<TxCategory> all;
  final Set<int> initial;
  final Map<int, int> usage;

  @override
  State<_CategoryMultiPicker> createState() => _CategoryMultiPickerState();
}

class _CategoryMultiPickerState extends State<_CategoryMultiPicker> {
  late Set<int> sel = {...widget.initial};
  final search = TextEditingController();

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = search.text.trim().toLowerCase();
    final state = AppScope.of(context);
    final list = widget.all.where((c) => q.isEmpty || state.categoryLabel(c).toLowerCase().contains(q)).toList();
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.8,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    tr('ক্যাটাগরি বাছুন', 'Choose categories'),
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                TextButton(onPressed: () => setState(() => sel = {}), child: Text(tr('সব', 'All'))),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: TextField(
              controller: search,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: tr('খুঁজুন', 'Search'),
                prefixIcon: const Icon(Icons.search_rounded),
              ),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              children: [
                for (final c in list)
                  CheckboxListTile(
                    title: Text(state.categoryLabel(c), style: const TextStyle(fontWeight: FontWeight.w600)),
                    secondary: Text(nd(widget.usage[c.id] ?? 0)),
                    controlAffinity: ListTileControlAffinity.leading,
                    value: sel.contains(c.id),
                    onChanged: (v) => setState(() => v == true ? sel.add(c.id!) : sel.remove(c.id)),
                  ),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: SizedBox(
                width: double.infinity,
                child: BigButton(
                  label: sel.isEmpty
                      ? tr('সব ক্যাটাগরি', 'All categories')
                      : tr('${nd(sel.length)}টি বাছাই করুন', 'Use ${sel.length}'),
                  onTap: () => Navigator.pop(context, sel),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

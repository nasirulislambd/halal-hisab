import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../data/models.dart';
import '../filters/period.dart';
import '../l10n/lang.dart';
import '../theme/app_colors.dart';
import '../utils/bn_date.dart';
import '../utils/money.dart';
import 'pdf_writer.dart';

/// What goes into the report.
class ReportData {
  ReportData({
    required this.txns,
    required this.categories,
    required this.rangeText,
    required this.filterText,
    required this.groupByCategory,
    this.labels = const {},
    List<Loan> loans = const [],
    this.window = const DateWindow(null, null),
    this.opening,
  }) : loans =
           loans
               .where(
                 (l) =>
                     (window.end == null || l.date.isBefore(window.end!)) &&
                     (l.paidAt == null || window.start == null || !l.paidAt!.isBefore(window.start!)),
               )
               .toList()
             ..sort((a, b) => a.date.compareTo(b.date));

  /// Transactions for the report (any order)
  final List<Txn> txns;
  final Map<int, TxCategory> categories;
  final String rangeText;
  final String filterText;
  final bool groupByCategory;

  /// Full names ("Transport › Rickshaw"); falls back to [categories].
  final Map<int, String> labels;

  /// The loans that matter in this period, oldest first: taken or given before its end, and
  /// not paid back before its start. Empty when the report shows only some transactions.
  final List<Loan> loans;
  final DateWindow window;

  /// The loans' part of the balance (see [Loan.balanceIn])
  int get loanBalance => loans.fold(0, (s, l) => s + l.balanceIn(window.contains));

  /// Income − expense (and loans) in this period
  int get balance => credit - debit + loanBalance;

  /// All the money there was before the period. null = the report is about all time, or shows only
  /// some of the transactions, so there is no balance of a day to tell.
  final int? opening;

  /// All the money at the end of the period
  int get closing => (opening ?? 0) + balance;

  String get openingLabel =>
      tr('শুরুতে ছিল (${fmtDateLong(window.start!)})', 'At the start (${fmtDateLong(window.start!)})');
  String get closingLabel => balanceLabel(window);

  /// "Balance on 30 June 2026" for a period that is over, otherwise "Balance".
  static String balanceLabel(DateWindow w) {
    if (w.end == null || w.end!.isAfter(DateTime.now())) return tr('ব্যালেন্স', 'Balance');
    final day = fmtDateLong(DateTime(w.end!.year, w.end!.month, w.end!.day - 1));
    return tr('$day-এ ব্যালেন্স', 'Balance on $day');
  }

  /// The day [l] was paid back, as things stood at the end of the period (null = still unpaid then).
  DateTime? paidBy(Loan l) =>
      l.paidAt == null || (window.end != null && !l.paidAt!.isBefore(window.end!)) ? null : l.paidAt;
  int unpaidAtEnd(LoanSide side) =>
      loans.where((l) => l.side == side && paidBy(l) == null).fold(0, (s, l) => s + l.amount);

  int get credit => txns.where((t) => t.type == TxType.credit).fold(0, (s, t) => s + t.amount);
  int get debit => txns.where((t) => t.type == TxType.debit).fold(0, (s, t) => s + t.amount);
  String catName(int id) => labels[id] ?? categories[id]?.name ?? tr('অজানা', 'Unknown');
}

typedef _Draw = void Function(Canvas c, double y);

class _Item {
  _Item(this.height, this.draw);
  final double height;
  final _Draw draw;
}

/// Lays the report out on A4 pages, draws them, then builds the PDF.
class ReportRenderer {
  ReportRenderer(this.data);
  final ReportData data;

  static const double scale = 2; // ~144 DPI, sharp enough for printing
  static const double margin = 34;
  static const double contentW = a4Width - margin * 2;
  static const double bottomLimit = a4Height - 44;

  static const _green = AppColors.brandGreen;
  static const _deep = AppColors.deepGreen;
  static const _ink = AppColors.ink;
  static const _muted = Color(0xFF5B6662);
  static const _line = Color(0xFFDCE3DE);
  static const _zebra = Color(0xFFF4F8F5);
  static const _amber = AppColors.amberDark;

  // Table columns (x, width)
  static const _cDate = (0.0, 62.0);
  static const _cTime = (62.0, 58.0);
  static const _cCat = (120.0, 104.0);
  static const _cNote = (224.0, 155.0);
  static const _cIn = (379.0, 72.0);
  static const _cOut = (451.0, 76.0);

  final _pages = <List<(_Item, double)>>[];
  double _y = 0;
  _Item? _repeatHeader;

  String get generatedText => '${tr('তৈরি', 'Generated')}: ${fmtDateLong(DateTime.now())}, ${fmtTime(DateTime.now())}';

  /// Builds all pages and returns the PDF bytes. [onProgress] = (done, total)
  Future<List<int>> build({void Function(int done, int total)? onProgress}) async {
    _compose();
    final images = <PdfPageImage>[];
    for (var i = 0; i < _pages.length; i++) {
      images.add(await _renderPage(i));
      onProgress?.call(i + 1, _pages.length);
      await Future<void>.delayed(Duration.zero);
    }
    return buildPdf(images, title: 'Halal Hisab report');
  }

  int get pageCount => _pages.length;

  // ---------------- layout ----------------
  void _newPage({bool first = false}) {
    _pages.add([]);
    _y = first ? margin : margin + 26; // later pages have a small title at the top
    if (!first && _repeatHeader != null) _put(_repeatHeader!, allowBreak: false);
  }

  void _put(_Item item, {bool allowBreak = true}) {
    if (allowBreak && _y + item.height > bottomLimit) _newPage();
    _pages.last.add((item, _y));
    _y += item.height;
  }

  void _gap(double h) => _y += h;

  void _compose() {
    _pages.clear();
    _newPage(first: true);
    final d = data;
    final sorted = [...d.txns];
    if (d.groupByCategory) {
      sorted.sort((a, b) {
        final c = d.catName(a.categoryId).toLowerCase().compareTo(d.catName(b.categoryId).toLowerCase());
        return c != 0 ? c : a.dateTime.compareTo(b.dateTime);
      });
    } else {
      sorted.sort((a, b) => a.dateTime.compareTo(b.dateTime));
    }

    // 1. Title
    _put(
      _Item(92, (c, y) {
        final r = RRect.fromLTRBR(margin, y, a4Width - margin, y + 80, const Radius.circular(14));
        c.drawRRect(
          r,
          Paint()..shader = ui.Gradient.linear(Offset(margin, y), Offset(a4Width - margin, y + 80), [_green, _deep]),
        );
        _text(c, tr('হালাল হিসাব', 'Halal Hisab'), margin + 18, y + 14, 300, 20, Colors.white, w: FontWeight.w800);
        _text(
          c,
          tr('আয়-ব্যয়ের রিপোর্ট', 'Income & expense report'),
          margin + 18,
          y + 44,
          300,
          12,
          const Color(0xFFDDF5B8),
          w: FontWeight.w600,
        );
        _text(
          c,
          d.rangeText,
          a4Width - margin - 218,
          y + 18,
          200,
          11,
          Colors.white,
          w: FontWeight.w700,
          align: TextAlign.right,
        );
        _text(
          c,
          generatedText,
          a4Width - margin - 218,
          y + 44,
          200,
          8.5,
          const Color(0xFFCFE9DC),
          align: TextAlign.right,
        );
      }),
    );
    if (d.filterText.isNotEmpty) {
      _put(
        _Item(20, (c, y) {
          _text(c, d.filterText, margin + 2, y, contentW, 9, _muted, maxLines: 2);
        }),
      );
    }

    // 2. Totals
    _put(
      _Item(70, (c, y) {
        final items = [
          (tr('মোট আয়', 'Total income'), formatMoney(d.credit, withSymbol: true), _green),
          (tr('মোট খরচ', 'Total expense'), formatMoney(d.debit, withSymbol: true), _ink),
          if (d.loans.isNotEmpty)
            (tr('দেনা-পাওনা', 'Loans'), formatMoney(d.loanBalance, withSymbol: true, showPlus: true), _ink),
          (
            d.opening == null ? tr('ব্যালেন্স', 'Balance') : tr('এই সময়ে', 'In this period'),
            formatMoney(d.balance, withSymbol: true, showPlus: true),
            d.balance < 0 ? _amber : _deep,
          ),
        ];
        final w = (contentW - 8 * (items.length - 1)) / items.length;
        for (var i = 0; i < items.length; i++) {
          final x = margin + i * (w + 8);
          c.drawRRect(RRect.fromLTRBR(x, y + 4, x + w, y + 60, const Radius.circular(10)), Paint()..color = _zebra);
          c.drawRRect(
            RRect.fromLTRBR(x, y + 4, x + w, y + 60, const Radius.circular(10)),
            Paint()
              ..color = _line
              ..style = PaintingStyle.stroke
              ..strokeWidth = 0.8,
          );
          _text(c, items[i].$1, x + 12, y + 13, w - 24, 9, _muted, w: FontWeight.w600);
          _text(c, items[i].$2, x + 12, y + 29, w - 24, items.length > 3 ? 13 : 15, items[i].$3, w: FontWeight.w800);
        }
      }),
    );
    // The same lines as on the Overview's card: what there was, and what there is at the end.
    if (d.opening != null) {
      _put(
        _Item(62, (c, y) {
          c.drawRRect(
            RRect.fromLTRBR(margin, y, a4Width - margin, y + 54, const Radius.circular(10)),
            Paint()..color = const Color(0xFFE3F1E9),
          );
          void half(String label, int amount, double x, double w, double size, TextAlign align) {
            _text(c, label, x, y + 10, w, 9, _muted, w: FontWeight.w600, align: align);
            _text(
              c,
              formatMoney(amount, withSymbol: true),
              x,
              y + 25,
              w,
              size,
              amount < 0 ? _amber : _deep,
              w: FontWeight.w800,
              align: align,
            );
          }

          final w = contentW / 2 - 16;
          if (d.window.start != null) half(d.openingLabel, d.opening!, margin + 12, w, 14, TextAlign.left);
          half(d.closingLabel, d.closing, margin + contentW / 2 + 4, w, 18, TextAlign.right);
        }),
      );
    }
    _gap(6);

    // 3. Summary by category
    final byCat = <String, (int id, TxType type, int count, int sum)>{};
    for (final t in d.txns) {
      final k = '${t.categoryId}_${t.type.index}';
      final o = byCat[k];
      byCat[k] = (t.categoryId, t.type, (o?.$3 ?? 0) + 1, (o?.$4 ?? 0) + t.amount);
    }
    final catRows = byCat.values.toList()..sort((a, b) => b.$4.compareTo(a.$4));
    final grand = d.credit + d.debit;
    if (catRows.isNotEmpty) {
      _put(_sectionTitle(tr('ক্যাটাগরি অনুযায়ী', 'By category')));
      final head = _Item(20, (c, y) {
        _headBg(c, y);
        _text(c, tr('ক্যাটাগরি', 'Category'), margin + 8, y + 5, 200, 8.5, Colors.white, w: FontWeight.w700);
        _text(c, tr('ধরন', 'Type'), margin + 250, y + 5, 60, 8.5, Colors.white, w: FontWeight.w700);
        _text(
          c,
          tr('লেনদেন', 'Count'),
          margin + 310,
          y + 5,
          60,
          8.5,
          Colors.white,
          w: FontWeight.w700,
          align: TextAlign.right,
        );
        _text(
          c,
          tr('টাকা', 'Amount'),
          margin + 380,
          y + 5,
          90,
          8.5,
          Colors.white,
          w: FontWeight.w700,
          align: TextAlign.right,
        );
        _text(c, '%', margin + 475, y + 5, 40, 8.5, Colors.white, w: FontWeight.w700, align: TextAlign.right);
      });
      _repeatHeader = head;
      _put(head);
      for (var i = 0; i < catRows.length; i++) {
        final r = catRows[i];
        final zebra = i.isOdd;
        _put(
          _Item(17, (c, y) {
            if (zebra) c.drawRect(Rect.fromLTWH(margin, y, contentW, 17), Paint()..color = _zebra);
            final credit = r.$2 == TxType.credit;
            _text(c, d.catName(r.$1), margin + 8, y + 4, 236, 8.5, _ink, w: FontWeight.w600);
            _text(c, r.$2.label, margin + 250, y + 4, 60, 8.5, credit ? _green : _muted);
            _text(c, nd(r.$3), margin + 310, y + 4, 60, 8.5, _ink, align: TextAlign.right);
            _text(
              c,
              '${credit ? '+' : '−'}${formatMoney(r.$4)}',
              margin + 380,
              y + 4,
              90,
              8.5,
              credit ? _green : _ink,
              w: FontWeight.w700,
              align: TextAlign.right,
            );
            _text(
              c,
              nd((grand == 0 ? 0 : r.$4 * 100 / grand).toStringAsFixed(1)),
              margin + 475,
              y + 4,
              40,
              8.5,
              _muted,
              align: TextAlign.right,
            );
          }),
        );
      }
      _repeatHeader = null;
      _gap(14);
    }

    // 4. All transactions
    _put(
      _sectionTitle(
        d.groupByCategory
            ? tr('লেনদেন (ক্যাটাগরি অনুযায়ী সাজানো)', 'Transactions (grouped by category)')
            : tr('লেনদেন (তারিখ অনুযায়ী)', 'Transactions (by date)'),
      ),
    );
    final head = _Item(20, (c, y) {
      _headBg(c, y);
      void h(String s, (double, double) col, {TextAlign a = TextAlign.left}) =>
          _text(c, s, margin + col.$1 + 6, y + 5, col.$2 - 12, 8.5, Colors.white, w: FontWeight.w700, align: a);
      h(tr('তারিখ', 'Date'), _cDate);
      h(tr('সময়', 'Time'), _cTime);
      h(tr('ক্যাটাগরি', 'Category'), _cCat);
      h(tr('নোট', 'Note'), _cNote);
      h(tr('আয়', 'Income'), _cIn, a: TextAlign.right);
      h(tr('খরচ', 'Expense'), _cOut, a: TextAlign.right);
    });
    _repeatHeader = head;
    _put(head);

    var zebraIdx = 0;
    int? curCat;
    var subIn = 0, subOut = 0;
    void subtotal() {
      if (curCat == null) return;
      final si = subIn, so = subOut;
      _put(
        _Item(19, (c, y) {
          c.drawLine(Offset(margin, y + 1), Offset(a4Width - margin, y + 1), Paint()..color = _line);
          _text(
            c,
            tr('মোট', 'Subtotal'),
            margin + _cNote.$1 + 6,
            y + 5,
            _cNote.$2 - 12,
            8.5,
            _muted,
            w: FontWeight.w700,
            align: TextAlign.right,
          );
          if (si > 0) _cell(c, '+${formatMoney(si)}', _cIn, y + 1, _green, bold: true, right: true);
          if (so > 0) _cell(c, '−${formatMoney(so)}', _cOut, y + 1, _ink, bold: true, right: true);
        }),
      );
      _gap(6);
    }

    for (final t in sorted) {
      if (d.groupByCategory && t.categoryId != curCat) {
        subtotal();
        curCat = t.categoryId;
        subIn = 0;
        subOut = 0;
        zebraIdx = 0;
        final name = d.catName(t.categoryId);
        final n = sorted.where((x) => x.categoryId == t.categoryId).length;
        if (_y + 20 + 17 * 2 > bottomLimit) _newPage(); // never leave a group title alone at the bottom of a page
        _put(
          _Item(20, (c, y) {
            c.drawRRect(
              RRect.fromLTRBR(margin, y + 2, a4Width - margin, y + 19, const Radius.circular(5)),
              Paint()..color = const Color(0xFFE3F1E9),
            );
            _text(c, name, margin + 8, y + 6, 300, 9, _deep, w: FontWeight.w800);
            _text(c, txnCount(n), a4Width - margin - 208, y + 6, 200, 8.5, _muted, align: TextAlign.right);
          }),
        );
      }
      if (t.type == TxType.credit) {
        subIn += t.amount;
      } else {
        subOut += t.amount;
      }
      final zebra = (zebraIdx++).isOdd;
      _put(
        _Item(17, (c, y) {
          if (zebra) c.drawRect(Rect.fromLTWH(margin, y, contentW, 17), Paint()..color = _zebra);
          final credit = t.type == TxType.credit;
          _cell(c, fmtDate(t.dateTime), _cDate, y, _ink);
          _cell(c, fmtTime(t.dateTime), _cTime, y, _muted);
          _cell(c, d.catName(t.categoryId), _cCat, y, _ink, bold: true);
          _cell(c, t.note, _cNote, y, _muted);
          if (credit) _cell(c, '+${formatMoney(t.amount)}', _cIn, y, _green, bold: true, right: true);
          if (!credit) _cell(c, '−${formatMoney(t.amount)}', _cOut, y, _ink, bold: true, right: true);
        }),
      );
    }
    if (d.groupByCategory) subtotal();
    _repeatHeader = null;

    // 5. Grand total at the end
    _gap(4);
    _put(
      _Item(24, (c, y) {
        c.drawRect(Rect.fromLTWH(margin, y, contentW, 22), Paint()..color = const Color(0xFFE3F1E9));
        _text(
          c,
          tr('সর্বমোট', 'Grand total'),
          margin + _cNote.$1 + 6,
          y + 6,
          _cNote.$2 - 12,
          9,
          _deep,
          w: FontWeight.w800,
          align: TextAlign.right,
        );
        _cell(c, '+${formatMoney(d.credit)}', _cIn, y + 2.5, _green, bold: true, right: true);
        _cell(c, '−${formatMoney(d.debit)}', _cOut, y + 2.5, _ink, bold: true, right: true);
      }),
    );
    if (d.txns.isEmpty) {
      _put(
        _Item(40, (c, y) {
          _text(
            c,
            tr('এই শর্তে কোনো লেনদেন নেই', 'No transactions match these options'),
            margin,
            y + 14,
            contentW,
            11,
            _muted,
            align: TextAlign.center,
          );
        }),
      );
    }
    if (d.loans.isNotEmpty) _composeLoans();
  }

  // Loan table columns (x, width)
  static const _lDate = (0.0, 62.0);
  static const _lSide = (62.0, 58.0);
  static const _lName = (120.0, 116.0);
  static const _lNote = (236.0, 143.0);
  static const _lPaid = (379.0, 72.0);
  static const _lAmount = (451.0, 76.0);

  /// 6. The loans, and what was still unpaid at the end of the period
  void _composeLoans() {
    final d = data;
    _gap(12);
    if (_y + 26 + 20 + 17 * 2 > bottomLimit) _newPage();
    _put(_sectionTitle(tr('দেনা-পাওনা', 'Loans')));
    final head = _Item(20, (c, y) {
      _headBg(c, y);
      void h(String s, (double, double) col, {TextAlign a = TextAlign.left}) =>
          _text(c, s, margin + col.$1 + 6, y + 5, col.$2 - 12, 8.5, Colors.white, w: FontWeight.w700, align: a);
      h(tr('তারিখ', 'Date'), _lDate);
      h(tr('ধরন', 'Type'), _lSide);
      h(tr('নাম', 'Name'), _lName);
      h(tr('নোট', 'Note'), _lNote);
      h(tr('শোধ', 'Paid on'), _lPaid);
      h(tr('টাকা', 'Amount'), _lAmount, a: TextAlign.right);
    });
    _repeatHeader = head;
    _put(head);
    for (var i = 0; i < d.loans.length; i++) {
      final l = d.loans[i];
      final paid = d.paidBy(l);
      _put(
        _Item(17, (c, y) {
          if (i.isOdd) c.drawRect(Rect.fromLTWH(margin, y, contentW, 17), Paint()..color = _zebra);
          _cell(c, fmtDate(l.date), _lDate, y, _ink);
          _cell(c, l.side.label, _lSide, y, _muted);
          _cell(c, l.name, _lName, y, _ink, bold: true);
          _cell(c, l.note, _lNote, y, _muted);
          _cell(c, paid == null ? tr('বাকি', 'Unpaid') : fmtDate(paid), _lPaid, y, paid == null ? _amber : _green);
          _cell(c, formatMoney(l.amount), _lAmount, y, _ink, bold: true, right: true);
        }),
      );
    }
    _repeatHeader = null;
    _gap(4);
    final when = d.window.end == null ? '' : ' (${fmtDate(d.window.end!.subtract(const Duration(hours: 12)))})';
    _put(
      _Item(24, (c, y) {
        c.drawRect(Rect.fromLTWH(margin, y, contentW, 22), Paint()..color = const Color(0xFFE3F1E9));
        _text(
          c,
          '${tr('দেওয়া বাকি', 'Still to pay')}$when: ${formatMoney(d.unpaidAtEnd(LoanSide.taken), withSymbol: true)}'
          '     ${tr('পাওয়া বাকি', 'Still to receive')}$when: ${formatMoney(d.unpaidAtEnd(LoanSide.given), withSymbol: true)}',
          margin + 8,
          y + 6,
          contentW - 16,
          9,
          _deep,
          w: FontWeight.w800,
        );
      }),
    );
  }

  _Item _sectionTitle(String s) => _Item(26, (c, y) {
    c.drawRRect(
      RRect.fromLTRBR(margin, y + 6, margin + 4, y + 20, const Radius.circular(2)),
      Paint()..color = AppColors.limeGreen,
    );
    _text(c, s, margin + 12, y + 5, contentW - 12, 12, _ink, w: FontWeight.w800);
  });

  void _headBg(Canvas c, double y) => c.drawRRect(
    RRect.fromLTRBR(margin, y, a4Width - margin, y + 19, const Radius.circular(5)),
    Paint()..color = _deep,
  );

  void _cell(Canvas c, String s, (double, double) col, double y, Color color, {bool bold = false, bool right = false}) {
    _text(
      c,
      s,
      margin + col.$1 + 6,
      y + 4,
      col.$2 - 12,
      8.5,
      color,
      w: bold ? FontWeight.w700 : FontWeight.w400,
      align: right ? TextAlign.right : TextAlign.left,
    );
  }

  // ---------------- drawing ----------------
  Future<PdfPageImage> _renderPage(int index) async {
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    final wPx = (a4Width * scale).round();
    final hPx = (a4Height * scale).round();
    c.drawRect(Rect.fromLTWH(0, 0, wPx.toDouble(), hPx.toDouble()), Paint()..color = Colors.white);
    c.scale(scale);

    if (index > 0) {
      _text(
        c,
        '${tr('হালাল হিসাব', 'Halal Hisab')} · ${data.rangeText}',
        margin,
        margin - 4,
        contentW,
        9,
        _muted,
        w: FontWeight.w600,
      );
      c.drawLine(Offset(margin, margin + 14), Offset(a4Width - margin, margin + 14), Paint()..color = _line);
    }
    for (final (item, y) in _pages[index]) {
      item.draw(c, y);
    }
    // Footer
    c.drawLine(Offset(margin, a4Height - 32), Offset(a4Width - margin, a4Height - 32), Paint()..color = _line);
    _text(c, generatedText, margin, a4Height - 26, 300, 8, _muted);
    _text(
      c,
      tr('পৃষ্ঠা ${nd(index + 1)} / ${nd(_pages.length)}', 'Page ${index + 1} of ${_pages.length}'),
      a4Width - margin - 160,
      a4Height - 26,
      160,
      8,
      _muted,
      align: TextAlign.right,
    );

    final pic = rec.endRecording();
    final img = await pic.toImage(wPx, hPx);
    final bytes = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
    img.dispose();
    pic.dispose();
    return PdfPageImage.fromRgba(bytes!.buffer.asUint8List(), wPx, hPx);
  }

  static void _text(
    Canvas c,
    String s,
    double x,
    double y,
    double width,
    double size,
    Color color, {
    FontWeight w = FontWeight.w400,
    TextAlign align = TextAlign.left,
    int maxLines = 1,
  }) {
    if (size <= 0 || s.isEmpty) return;
    final tp = TextPainter(
      text: TextSpan(
        text: s.replaceAll('\n', ' '),
        style: TextStyle(
          fontFamily: 'Inter',
          fontFamilyFallback: const ['HindSiliguri'],
          fontSize: size,
          fontWeight: w,
          color: color,
          height: 1.15,
        ),
      ),
      textDirection: TextDirection.ltr,
      textAlign: align,
      maxLines: maxLines,
      ellipsis: '…',
    )..layout(minWidth: width, maxWidth: width);
    tp.paint(c, Offset(x, y));
  }
}

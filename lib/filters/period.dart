import '../l10n/lang.dart';
import '../utils/bn_date.dart';

/// উপরের পিরিয়ড চিপ: এই সপ্তাহ, এই মাস, গত মাস, এই বছর, সব, কাস্টম।
enum PeriodKind {
  thisWeek('এই সপ্তাহ', 'This week'),
  thisMonth('এই মাস', 'This month'),
  lastMonth('গত মাস', 'Last month'),
  thisYear('এই বছর', 'This year'),
  all('সব সময়', 'All time'),
  custom('কাস্টম', 'Custom');

  const PeriodKind(this._bn, this._en);
  final String _bn;
  final String _en;
  String get label => tr(_bn, _en);
}

/// বাংলাদেশে সপ্তাহ শনিবার থেকে শুরু। বদলাতে চাইলে এখানে DateTime.sunday/monday দিন।
const int weekStartsOn = DateTime.saturday;

/// [start] থেকে [end] পর্যন্ত (end বাদ, অর্থাৎ end-এর আগের মুহূর্ত পর্যন্ত)।
/// null মানে কোনো সীমা নেই।
class DateWindow {
  const DateWindow(this.start, this.end);
  final DateTime? start;
  final DateTime? end;

  bool contains(DateTime d) => (start == null || !d.isBefore(start!)) && (end == null || d.isBefore(end!));

  /// "01/11/2026 – 30/11/2026"
  String describe() {
    if (start == null && end == null) return tr('সব তারিখ', 'All dates');
    final s = start == null ? tr('শুরু', 'Start') : fmtDate(start!);
    final e = end == null ? tr('আজ', 'Today') : fmtDate(end!.subtract(const Duration(days: 1)));
    return '$s – $e';
  }
}

class PeriodSelection {
  const PeriodSelection(this.kind, {this.customFrom, this.customTo});
  final PeriodKind kind;

  /// কাস্টম হলে: শুরুর দিন ও শেষের দিন (দুটোই অন্তর্ভুক্ত)
  final DateTime? customFrom;
  final DateTime? customTo;

  DateWindow window([DateTime? nowArg]) {
    final now = nowArg ?? DateTime.now();
    final today = dayStart(now);
    switch (kind) {
      case PeriodKind.thisWeek:
        final back = (now.weekday - weekStartsOn) % 7;
        final s = today.subtract(Duration(days: back));
        return DateWindow(s, DateTime(s.year, s.month, s.day + 7));
      case PeriodKind.thisMonth:
        return DateWindow(DateTime(now.year, now.month, 1), DateTime(now.year, now.month + 1, 1));
      case PeriodKind.lastMonth:
        return DateWindow(DateTime(now.year, now.month - 1, 1), DateTime(now.year, now.month, 1));
      case PeriodKind.thisYear:
        return DateWindow(DateTime(now.year, 1, 1), DateTime(now.year + 1, 1, 1));
      case PeriodKind.all:
        return const DateWindow(null, null);
      case PeriodKind.custom:
        final f = customFrom ?? today;
        final t = customTo ?? today;
        return DateWindow(dayStart(f), DateTime(t.year, t.month, t.day + 1));
    }
  }
}

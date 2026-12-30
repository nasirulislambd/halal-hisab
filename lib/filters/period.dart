import '../l10n/lang.dart';
import '../utils/bn_date.dart';

/// The period chips at the top: all time (the default), this week, this month, last month,
/// the tax year (July to June), this year, last year, custom.
enum PeriodKind {
  all('সব সময়', 'All time'),
  thisWeek('এই সপ্তাহ', 'This week'),
  thisMonth('এই মাস', 'This month'),
  lastMonth('গত মাস', 'Last month'),
  taxYear('আয়কর বছর', 'Tax year'),
  thisYear('এই বছর', 'This year'),
  lastYear('গত বছর', 'Last year'),
  custom('কাস্টম', 'Custom');

  const PeriodKind(this._bn, this._en);
  final String _bn;
  final String _en;
  String get label => tr(_bn, _en);
}

/// In Bangladesh the week starts on Saturday. Change it here to DateTime.sunday/monday if needed.
const int weekStartsOn = DateTime.saturday;

/// From [start] up to [end] (end excluded, i.e. up to the moment before end).
/// null means no limit.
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
  const PeriodSelection(this.kind, {this.customFrom, this.customTo, this.taxYear});
  final PeriodKind kind;

  /// For the tax year: the year it starts in (2025 = 1 July 2025 to 30 June 2026).
  /// null = the last one that is over, which is the one a return is filed for.
  final int? taxYear;

  /// The last tax year that is over on [now].
  static int lastTaxYear(DateTime now) => now.month >= 7 ? now.year - 1 : now.year - 2;

  /// For custom: first day and last day (both included). No first day = from the beginning.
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
      case PeriodKind.taxYear:
        final y = taxYear ?? lastTaxYear(now);
        return DateWindow(DateTime(y, 7, 1), DateTime(y + 1, 7, 1));
      case PeriodKind.thisYear:
        return DateWindow(DateTime(now.year, 1, 1), DateTime(now.year + 1, 1, 1));
      case PeriodKind.lastYear:
        return DateWindow(DateTime(now.year - 1, 1, 1), DateTime(now.year, 1, 1));
      case PeriodKind.all:
        return const DateWindow(null, null);
      case PeriodKind.custom:
        final t = customTo ?? today;
        return DateWindow(customFrom == null ? null : dayStart(customFrom!), DateTime(t.year, t.month, t.day + 1));
    }
  }
}

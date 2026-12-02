import '../l10n/lang.dart';
import '../utils/bn_date.dart';

/// The period chips at the top: all time (the default), this week, this month, last month,
/// this year, last year, custom.
enum PeriodKind {
  all('সব সময়', 'All time'),
  thisWeek('এই সপ্তাহ', 'This week'),
  thisMonth('এই মাস', 'This month'),
  lastMonth('গত মাস', 'Last month'),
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
  const PeriodSelection(this.kind, {this.customFrom, this.customTo});
  final PeriodKind kind;

  /// For custom: first day and last day (both included)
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
      case PeriodKind.lastYear:
        return DateWindow(DateTime(now.year - 1, 1, 1), DateTime(now.year, 1, 1));
      case PeriodKind.all:
        return const DateWindow(null, null);
      case PeriodKind.custom:
        final f = customFrom ?? today;
        final t = customTo ?? today;
        return DateWindow(dayStart(f), DateTime(t.year, t.month, t.day + 1));
    }
  }
}

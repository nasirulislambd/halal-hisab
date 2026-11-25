/// Functions to show dates and times, in Bangla and English.
/// With Bangla digits on, the numbers are Bangla too.
library;

import '../l10n/lang.dart';

const bnMonths = [
  'জানুয়ারি',
  'ফেব্রুয়ারি',
  'মার্চ',
  'এপ্রিল',
  'মে',
  'জুন',
  'জুলাই',
  'আগস্ট',
  'সেপ্টেম্বর',
  'অক্টোবর',
  'নভেম্বর',
  'ডিসেম্বর',
];
const enMonths = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

/// DateTime.weekday: 1 = Monday ... 7 = Sunday
const bnWeekdays = ['সোমবার', 'মঙ্গলবার', 'বুধবার', 'বৃহস্পতিবার', 'শুক্রবার', 'শনিবার', 'রবিবার'];
const enWeekdays = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

String two(int n) => n.toString().padLeft(2, '0');

String monthName(int m) => Lang.isBn ? bnMonths[m - 1] : enMonths[m - 1];
String weekdayName(int w) => Lang.isBn ? bnWeekdays[w - 1] : enWeekdays[w - 1];

/// 24/11/2026
String fmtDate(DateTime d) => nd('${two(d.day)}/${two(d.month)}/${d.year}');

/// 24 নভেম্বর 2026 / 24 November 2026
String fmtDateLong(DateTime d) => nd('${d.day} ${monthName(d.month)} ${d.year}');

/// 24 নভে. (short)
String fmtDateShort(DateTime d) {
  final m = monthName(d.month);
  final short = Lang.isBn ? m : m.substring(0, 3);
  return nd('${d.day} $short');
}

/// Today · 24 November, Tuesday (year left out for this year)
String fmtDayHeader(DateTime d, {DateTime? now}) {
  final n = now ?? DateTime.now();
  final today = DateTime(n.year, n.month, n.day);
  final day = DateTime(d.year, d.month, d.day);
  final diff = today.difference(day).inDays;
  final prefix = diff == 0
      ? tr('আজ · ', 'Today · ')
      : diff == 1
      ? tr('গতকাল · ', 'Yesterday · ')
      : '';
  final year = d.year == n.year ? '' : ' ${d.year}';
  return nd('$prefix${d.day} ${monthName(d.month)}$year, ${weekdayName(d.weekday)}');
}

/// Bangla: "বিকাল ৩:৪৫", English: "3:45 PM"
String fmtTime(DateTime d) {
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  if (!Lang.isBn) {
    return '$h:${two(d.minute)} ${d.hour < 12 ? 'AM' : 'PM'}';
  }
  final part = d.hour < 4
      ? 'রাত'
      : d.hour < 12
      ? 'সকাল'
      : d.hour < 15
      ? 'দুপুর'
      : d.hour < 18
      ? 'বিকাল'
      : d.hour < 20
      ? 'সন্ধ্যা'
      : 'রাত';
  return nd('$part $h:${two(d.minute)}');
}

DateTime dayStart(DateTime d) => DateTime(d.year, d.month, d.day);

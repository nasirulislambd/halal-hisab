/// তারিখ দেখানোর ফাংশন। মাস ও বারের নাম বাংলায়, সংখ্যা ইংরেজিতে
/// (টাকার অঙ্কের সাথে মিল রেখে)।
library;

const bnMonths = [
  'জানুয়ারি', 'ফেব্রুয়ারি', 'মার্চ', 'এপ্রিল', 'মে', 'জুন',
  'জুলাই', 'আগস্ট', 'সেপ্টেম্বর', 'অক্টোবর', 'নভেম্বর', 'ডিসেম্বর',
];

/// DateTime.weekday: 1 = সোমবার ... 7 = রবিবার
const bnWeekdays = [
  'সোমবার', 'মঙ্গলবার', 'বুধবার', 'বৃহস্পতিবার', 'শুক্রবার', 'শনিবার', 'রবিবার',
];

String two(int n) => n.toString().padLeft(2, '0');

/// 24/11/2026
String fmtDate(DateTime d) => '${two(d.day)}/${two(d.month)}/${d.year}';

/// 24 নভেম্বর 2026
String fmtDateLong(DateTime d) => '${d.day} ${bnMonths[d.month - 1]} ${d.year}';

/// 24 নভেম্বর, মঙ্গলবার (এ বছরের হলে বছর বাদ)
String fmtDayHeader(DateTime d, {DateTime? now}) {
  final n = now ?? DateTime.now();
  final today = DateTime(n.year, n.month, n.day);
  final day = DateTime(d.year, d.month, d.day);
  final diff = today.difference(day).inDays;
  final prefix = diff == 0
      ? 'আজ · '
      : diff == 1
          ? 'গতকাল · '
          : '';
  final year = d.year == n.year ? '' : ' ${d.year}';
  return '$prefix${d.day} ${bnMonths[d.month - 1]}$year, ${bnWeekdays[d.weekday - 1]}';
}

/// 3:45 PM
String fmtTime(DateTime d) {
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  final ampm = d.hour < 12 ? 'AM' : 'PM';
  return '$h:${two(d.minute)} $ampm';
}

DateTime dayStart(DateTime d) => DateTime(d.year, d.month, d.day);

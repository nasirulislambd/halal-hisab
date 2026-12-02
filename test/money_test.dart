import 'package:flutter_test/flutter_test.dart';
import 'package:halal_hisab/filters/period.dart';
import 'package:halal_hisab/l10n/lang.dart';
import 'package:halal_hisab/utils/bn_date.dart';
import 'package:halal_hisab/utils/money.dart';

void main() {
  setUp(() {
    Lang.language = AppLanguage.bn;
    Lang.bnDigits = false;
  });

  test('বাংলাদেশি ফরম্যাট', () {
    expect(formatMoney(286078500), '28,60,785');
    expect(formatMoney(305000), '3,050');
    expect(formatMoney(-1081000), '−10,810');
    expect(formatMoney(123450), '1,234.50');
    expect(formatMoney(99), '0.99');
  });

  test('ক্যালকুলেটর', () {
    expect(evaluateAmount('95+50'), 14500);
    expect(evaluateAmount('100−20×2'), 6000);
    expect(evaluateAmount('১৫০'), 15000);
    expect(evaluateAmount('10/4'), 250);
    expect(evaluateAmount('abc'), null);
    expect(hasOperator('95+50'), true);
    expect(hasOperator('150'), false);
  });

  test('এই সপ্তাহ শনিবার থেকে', () {
    // 25 Nov 2026 is a Wednesday -> the week starts on Saturday 21 Nov
    final w = const PeriodSelection(PeriodKind.thisWeek).window(DateTime(2026, 11, 25, 10));
    expect(w.start, DateTime(2026, 11, 21));
    expect(w.end, DateTime(2026, 11, 28));
    final lm = const PeriodSelection(PeriodKind.lastMonth).window(DateTime(2026, 1, 15));
    expect(lm.start, DateTime(2025, 12, 1));
    expect(lm.end, DateTime(2026, 1, 1));
    final ly = const PeriodSelection(PeriodKind.lastYear).window(DateTime(2026, 12, 1));
    expect(ly.start, DateTime(2025, 1, 1));
    expect(ly.end, DateTime(2026, 1, 1));
  });

  test('বাংলা সংখ্যা ও ইংরেজি ভাষা', () {
    Lang.bnDigits = true;
    expect(formatMoney(286078500, withSymbol: true), '২৮,৬০,৭৮৫ ৳');
    expect(fmtDate(DateTime(2026, 11, 24)), '২৪/১১/২০২৬');
    expect(fmtTime(DateTime(2026, 11, 24, 15, 5)), 'বিকাল ৩:০৫');
    expect(evaluateAmount('১৫০+৫০'), 20000);
    Lang.language = AppLanguage.en;
    expect(formatMoney(305000), '3,050');
    expect(fmtDateLong(DateTime(2026, 11, 24)), '24 November 2026');
    expect(fmtTime(DateTime(2026, 11, 24, 15, 5)), '3:05 PM');
    expect(tr('আয়', 'Income'), 'Income');
  });
}

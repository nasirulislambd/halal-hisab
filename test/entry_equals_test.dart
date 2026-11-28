import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halal_hisab/app.dart';
import 'package:halal_hisab/data/database.dart';
import 'package:halal_hisab/data/models.dart';
import 'package:halal_hisab/entry/entry_sheet.dart';
import 'package:halal_hisab/l10n/lang.dart';
import 'package:halal_hisab/state/app_state.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  testWidgets('"=" puts the result of the sum in the amount box', (tester) async {
    Lang.language = AppLanguage.en;
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    late AppState state;
    await tester.runAsync(() async {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      final dir = await Directory.systemTemp.createTemp('hh_eq');
      await databaseFactory.setDatabasesPath(dir.path);
      state = AppState(await AppDatabase.open());
      await state.load();
    });
    await tester.pumpWidget(HalalHisabApp(state: state, intro: false));
    await tester.pumpAndSettle();
    showEntrySheet(tester.element(find.byType(TabBarView)), type: TxType.debit);
    await tester.pumpAndSettle();
    final amount = find.byType(TextField).first;
    await tester.enterText(amount, '450+50×2');
    await tester.pump();
    await tester.tap(find.text('='));
    await tester.pump();
    expect(tester.widget<TextField>(amount).controller!.text, '550');
  });
}

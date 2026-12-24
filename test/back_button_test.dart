import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halal_hisab/data/database.dart';
import 'package:halal_hisab/screens/home_screen.dart';
import 'package:halal_hisab/state/app_state.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Android Back: on Transactions it goes to Overview; only on Overview does it close the app.
void main() {
  testWidgets('Back on Transactions goes to Overview, Back on Overview may close the app', (tester) async {
    late AppState state;
    late Directory dir;
    await tester.runAsync(() async {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      dir = await Directory.systemTemp.createTemp('hh_back');
      await databaseFactory.setDatabasesPath(dir.path);
      state = AppState(await AppDatabase.open());
      await state.load();
    });
    // A phone screen (the wide window layout has no tabs).
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: const MaterialApp(home: HomeScreen()),
      ),
    );
    await tester.pumpAndSettle();

    TabController tabs() => DefaultTabController.of(tester.element(find.byType(TabBarView)));
    bool canClose() => tester.widget<PopScope<Object?>>(find.byWidgetPredicate((w) => w is PopScope).first).canPop;

    expect(tabs().index, 0);
    expect(canClose(), isTrue);

    await tester.tap(find.text('Transactions'));
    await tester.pumpAndSettle();
    expect(tabs().index, 1);
    expect(canClose(), isFalse);

    // Android Back
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(tabs().index, 0);
    expect(canClose(), isTrue);

    await tester.runAsync(() async {
      await state.db.db.close();
      await dir.delete(recursive: true);
    });
  });
}

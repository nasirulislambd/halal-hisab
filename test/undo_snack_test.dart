import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halal_hisab/widgets/undo_snack.dart';

void main() {
  Widget app() => MaterialApp(
    scaffoldMessengerKey: appMessengerKey,
    navigatorObservers: [SnackBarCloser()],
    home: const Scaffold(body: SizedBox()),
  );

  testWidgets('a snack bar with a button and no persist:false stays (the old bug)', (tester) async {
    await tester.pumpWidget(app());
    appMessengerKey.currentState!.showSnackBar(
      SnackBar(
        content: const Text('Deleted'),
        duration: const Duration(seconds: 5),
        action: SnackBarAction(label: 'Undo', onPressed: () {}),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    expect(find.text('Undo'), findsOneWidget);
  });

  testWidgets('the Undo bar closes by itself', (tester) async {
    await tester.pumpWidget(app());
    showUndoSnack(appMessengerKey.currentState!, 'Deleted', () {});
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Undo'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('Undo'), findsNothing);
  });

  testWidgets('the Undo bar closes when another page opens', (tester) async {
    await tester.pumpWidget(app());
    showUndoSnack(appMessengerKey.currentState!, 'Deleted', () {}, seconds: 30);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Undo'), findsOneWidget);
    final nav = tester.state<NavigatorState>(find.byType(Navigator));
    nav.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('Other page'))));
    await tester.pumpAndSettle();
    expect(find.text('Undo'), findsNothing);
  });
}

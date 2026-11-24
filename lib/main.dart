import 'package:flutter/material.dart';

import 'app.dart';
import 'data/database.dart';
import 'state/app_state.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final db = await AppDatabase.open();
  final state = AppState(db);
  await state.loadSettings();
  await state.load();
  runApp(HalalHisabApp(state: state));
}

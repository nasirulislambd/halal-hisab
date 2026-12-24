import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:halal_hisab/settings/settings_screen.dart';

void main() {
  test('Settings shows the same version as pubspec.yaml', () {
    final line = File('pubspec.yaml').readAsLinesSync().firstWhere((l) => l.startsWith('version:'));
    final version = line.split(':')[1].trim().split('+').first;
    expect(appVersion, version);
  });
}

import 'package:flutter/material.dart';

import '../data/models.dart';
import '../filters/filter_criteria.dart';
import '../filters/period.dart';
import '../l10n/lang.dart';
import '../state/app_state.dart';
import '../utils/money.dart';
import 'undo_snack.dart';

/// After saving an entry: says that it is saved, and with Undo when it is new. When the period or
/// the filter on screen hides it, says so and offers to show it.
void showSavedSnack({
  required ScaffoldMessengerState messenger,
  required AppState state,
  required Txn txn,
  required bool isNew,
  required VoidCallback openList,
}) {
  final what = '${state.categoryName(txn.categoryId)} ${formatMoney(txn.amount, withSymbol: true)}';
  final saved = '${tr('সেভ হয়েছে', 'Saved')}: $what';
  if (state.visible.any((t) => t.id == txn.id)) {
    if (isNew) {
      showUndoSnack(messenger, saved, () => state.deleteTxn(txn.id!));
    } else {
      showInfoSnack(messenger, saved);
    }
    return;
  }
  final inPeriod = state.window.contains(txn.dateTime);
  showInfoSnack(
    messenger,
    '$saved\n${inPeriod ? tr('ফিল্টার চালু থাকায় এখন দেখা যাচ্ছে না', 'The filter hides it now') : tr('এখন যে সময় বাছা আছে, এটা তার বাইরে', 'It is outside the period you are viewing')}',
    seconds: 7,
    action: SnackBarAction(
      label: tr('দেখুন', 'Show'),
      onPressed: () {
        if (state.filterActive) state.setFilter(FilterCriteria.empty);
        if (!state.window.contains(txn.dateTime)) state.setPeriod(const PeriodSelection(PeriodKind.all));
        openList();
      },
    ),
  );
}

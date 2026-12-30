import 'package:flutter/material.dart';

import '../l10n/lang.dart';
import '../theme/app_colors.dart';

/// Opens a form as a sheet that slides up from the bottom. [child] must hold a [SheetGuard].
///
/// Flutter's own drag-to-close throws the sheet away without asking anyone, so it is off and
/// [SheetGuard] draws the handle and does the dragging.
Future<T?> showGuardedSheet<T>(BuildContext context, {required Widget child}) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  enableDrag: false,
  showDragHandle: false,
  builder: (_) => child,
);

/// Around a form with typed text: closing it (a tap outside, Back, dragging it down) asks first
/// when [dirty] says something would be lost. Saving closes it with Navigator.pop, unasked.
class SheetGuard extends StatefulWidget {
  const SheetGuard({super.key, required this.dirty, required this.child, this.editing = false});
  final bool Function() dirty;

  /// Changes to something saved, not a new entry
  final bool editing;
  final Widget child;

  static final _open = <_SheetGuardState>{};

  /// A form with unsaved text is open (the web version then must not leave the page).
  static bool get anyDirty => _open.any((g) => g.widget.dirty());

  @override
  State<SheetGuard> createState() => _SheetGuardState();
}

class _SheetGuardState extends State<SheetGuard> {
  bool _asking = false;

  @override
  void initState() {
    super.initState();
    SheetGuard._open.add(this);
  }

  @override
  void dispose() {
    SheetGuard._open.remove(this);
    super.dispose();
  }

  Future<void> _close() async {
    if (_asking) return;
    final nav = Navigator.of(context);
    if (widget.dirty()) {
      _asking = true;
      final drop = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(
            widget.editing
                ? tr('বদলগুলো ফেলে দেবেন?', 'Discard the changes?')
                : tr('লেখাটা ফেলে দেবেন?', 'Discard this entry?'),
          ),
          content: Text(tr('এটা এখনো সেভ হয়নি।', 'It is not saved yet.'), textAlign: TextAlign.center),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('ফেলে দিন', 'Discard'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('লিখতে থাকি', 'Keep editing'))),
          ],
        ),
      );
      _asking = false;
      if (drop != true) return;
    }
    if (mounted) nav.pop();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            button: true,
            label: tr('বন্ধ', 'Close'),
            onTap: _close,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onVerticalDragEnd: (d) {
                if ((d.primaryVelocity ?? 0) > 100) _close();
              },
              child: SizedBox(
                height: 44,
                child: Center(
                  child: Container(
                    width: 32,
                    height: 4,
                    decoration: BoxDecoration(color: scheme.outline, borderRadius: BorderRadius.circular(2)),
                  ),
                ),
              ),
            ),
          ),
          Flexible(child: widget.child),
        ],
      ),
    );
  }
}

/// For the "Delete" kind of button in a dialog.
ButtonStyle get strongDialogButton => FilledButton.styleFrom(
  backgroundColor: AppColors.ink,
  foregroundColor: Colors.white,
  minimumSize: const Size(96, 44),
);

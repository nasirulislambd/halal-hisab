import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../categories/categories_screen.dart';
import '../data/models.dart';
import '../entry/entry_sheet.dart';
import '../filters/filter_banner.dart';
import '../filters/filter_sheet.dart';
import '../filters/period_bar.dart';
import '../backup/web_auth.dart';
import '../import_export/backup_screen.dart';
import '../l10n/lang.dart';
import '../loans/loan_sheet.dart';
import '../loans/loans_screen.dart';
import '../platform/platform.dart';
import '../report/report_screen.dart';
import '../settings/settings_screen.dart';
import '../state/app_state.dart';
import '../sync/drive_sync.dart';
import '../sync/sync_screen.dart';
import '../sync/sync_strip.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../utils/bn_date.dart';
import '../utils/money.dart';
import '../widgets/glass.dart';
import '../widgets/install_banner.dart';
import '../widgets/undo_snack.dart';
import 'overview_screen.dart';
import 'transactions_screen.dart';

/// Main screen: logo, name, filter and menu at the top, then the period; three tabs in the middle (swipe
/// left/right to switch); a floating glass dock at the bottom (switch tabs, add a transaction or a loan).
///
/// On a wide window (the Windows app, a tablet) Overview stands beside Transactions or Loans
/// (a switch above that column) instead, without the dock (the Overview card has the add buttons).
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  /// The tabs, in order.
  static const overviewTab = 0, transactionsTab = 1, loansTab = 2;

  /// From this width on, Overview is shown beside the other two.
  static const wideFrom = 760.0;

  /// Below [wideFrom] the phone layout keeps this width at most (a half-screen window, a tablet),
  /// in the middle, instead of stretching cards and the dock across the window.
  static const narrowMaxWidth = 600.0;

  /// The side-by-side layout keeps this width at most.
  static const wideMaxWidth = 1600.0;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final wide = MediaQuery.sizeOf(context).width >= wideFrom;
    return DefaultTabController(
      length: 3,
      child: _SelectionAndTabs(
        state: state,
        child: _Shortcuts(
          child: GlassBackground(
            child: Scaffold(
              backgroundColor: Colors.transparent,
              extendBody: true,
              body: SafeArea(
                bottom: false,
                // A very large window (a big monitor) keeps the two columns together in the middle.
                child: _MaxWidth(
                  enabled: true,
                  maxWidth: wide ? HomeScreen.wideMaxWidth : HomeScreen.narrowMaxWidth,
                  child: Column(
                    children: [
                      const _Header(),
                      const SyncStrip(),
                      if (!state.loaded) const LinearProgressIndicator(),
                      // The Loans tab has its own All / Unpaid / Paid instead of the period.
                      // (Side by side, the period still belongs to the Overview next to it.)
                      wide ? const _PeriodAndFilter() : const _AwayFromLoans(upwards: true, child: _PeriodAndFilter()),
                      const InstallBanner(),
                      Expanded(
                        child: wide
                            ? LayoutBuilder(
                                // The list keeps a readable width (amount near the name); a very
                                // wide window gives the extra room to the Overview instead.
                                builder: (context, c) => Row(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: c.maxWidth * 6 / 11 > 760
                                      ? const [
                                          Expanded(child: OverviewScreen()),
                                          SizedBox(width: 760, child: _SideColumn()),
                                        ]
                                      : const [
                                          Expanded(flex: 5, child: OverviewScreen()),
                                          Expanded(flex: 6, child: _SideColumn()),
                                        ],
                                ),
                              )
                            // With a mouse the tabs can be dragged too, like swiping on the phone.
                            : ScrollConfiguration(
                                behavior: ScrollConfiguration.of(context).copyWith(
                                  dragDevices: {
                                    PointerDeviceKind.touch,
                                    PointerDeviceKind.mouse,
                                    PointerDeviceKind.trackpad,
                                    PointerDeviceKind.stylus,
                                  },
                                ),
                                child: const TabBarView(
                                  children: [OverviewScreen(), TransactionsScreen(), LoansScreen()],
                                ),
                              ),
                      ),
                    ],
                  ),
                ),
              ),
              bottomNavigationBar: ValueListenableBuilder<Set<int>>(
                valueListenable: state.selection,
                builder: (context, sel, _) => AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  child: _MaxWidth(
                    enabled: !wide,
                    child: sel.isNotEmpty
                        ? _SelectionDock(selected: sel)
                        // The wide layout has the Overview's own Add expense / Add income buttons.
                        : wide
                        ? const SizedBox.shrink()
                        : const _Dock(),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PeriodAndFilter extends StatelessWidget {
  const _PeriodAndFilter();

  @override
  Widget build(BuildContext context) => const Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [PeriodBar(), FilterBanner()],
  );
}

/// Folds [child] away while the phone layout moves to the Loans tab (it follows the finger).
class _AwayFromLoans extends StatelessWidget {
  const _AwayFromLoans({required this.child, this.upwards = false});
  final Widget child;

  /// Folds up (a row of the page) instead of sideways (a button in the header).
  final bool upwards;

  @override
  Widget build(BuildContext context) {
    final tabs = DefaultTabController.of(context).animation!;
    return AnimatedBuilder(
      animation: tabs,
      child: child,
      builder: (context, child) {
        final shown = (HomeScreen.loansTab - tabs.value).clamp(0.0, 1.0);
        if (shown == 0) return const SizedBox.shrink();
        return ClipRect(
          child: Align(
            alignment: Alignment.bottomCenter,
            heightFactor: upwards ? shown : 1,
            widthFactor: upwards ? null : shown,
            child: Opacity(opacity: shown, child: child),
          ),
        );
      },
    );
  }
}

/// The right column of the side-by-side layout: Transactions or Loans.
class _SideColumn extends StatelessWidget {
  const _SideColumn();

  @override
  Widget build(BuildContext context) {
    final tabs = DefaultTabController.of(context);
    return ListenableBuilder(
      listenable: tabs,
      builder: (context, _) {
        final loans = tabs.index == HomeScreen.loansTab;
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: PillToggle<bool>(
                values: const [false, true],
                selected: loans,
                label: (l) => l ? tr('দেনা-পাওনা', 'Loans') : tr('লেনদেন', 'Transactions'),
                onChanged: (l) => tabs.animateTo(l ? HomeScreen.loansTab : HomeScreen.transactionsTab),
              ),
            ),
            Expanded(
              child: IndexedStack(
                index: loans ? 1 : 0,
                sizing: StackFit.expand,
                children: const [TransactionsScreen(), LoansScreen(addButton: true)],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Keyboard shortcuts (mostly for the Windows app): Ctrl+E new expense, Ctrl+I new income,
/// Ctrl+F filter, Esc ends selecting.
class _Shortcuts extends StatelessWidget {
  const _Shortcuts({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    bool onTop() => ModalRoute.of(context)?.isCurrent ?? true;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyE, control: true): () {
          if (onTop()) showEntrySheet(context, type: TxType.debit);
        },
        const SingleActivator(LogicalKeyboardKey.keyI, control: true): () {
          if (onTop()) showEntrySheet(context, type: TxType.credit);
        },
        const SingleActivator(LogicalKeyboardKey.keyF, control: true): () {
          if (onTop()) showFilterSheet(context);
        },
        const SingleActivator(LogicalKeyboardKey.escape): () {
          final state = AppScope.read(context);
          state.selection.value.isEmpty ? state.closeSearch() : state.clearSelection();
        },
      },
      child: Focus(autofocus: true, child: child),
    );
  }
}

/// Switching tabs closes the Undo bar and ends selecting.
/// Back: first ends selecting, then closes the search, then goes from Transactions or Loans to
/// Overview (which shows again what it showed before a category was opened from it); only on
/// Overview does Back close the app.
class _SelectionAndTabs extends StatefulWidget {
  const _SelectionAndTabs({required this.state, required this.child});
  final AppState state;
  final Widget child;

  @override
  State<_SelectionAndTabs> createState() => _SelectionAndTabsState();
}

class _SelectionAndTabsState extends State<_SelectionAndTabs> {
  TabController? _tabs;

  @override
  void initState() {
    super.initState();
    // Web version, just back from Google's sign-in page: open the page that asked for it,
    // which carries on (turning sync on, a backup…).
    if (isWeb) WidgetsBinding.instance.addPostFrameCallback((_) => _openResumed());
  }

  void _openResumed() {
    final r = WebAuth.resume.value;
    WebAuth.resume.value = null;
    if (r == null || !mounted) return;
    final Widget? page = r.startsWith('sync_')
        ? SyncScreen(resume: r)
        : r.startsWith('backup_')
        ? BackupScreen(resume: r)
        : null;
    if (page != null) Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final t = DefaultTabController.of(context);
    if (t != _tabs) {
      _tabs?.removeListener(_onTab);
      _tabs = t..addListener(_onTab);
    }
  }

  @override
  void dispose() {
    _tabs?.removeListener(_onTab);
    super.dispose();
  }

  int _index = 0;

  void _onTab() {
    if (_tabs!.indexIsChanging) return;
    appMessengerKey.currentState?.hideCurrentSnackBar();
    if (_tabs!.index != HomeScreen.transactionsTab) {
      widget.state.clearSelection();
      widget.state.closeSearch();
    }
    if (_tabs!.index == HomeScreen.overviewTab) widget.state.endFocus();
    if (_tabs!.index != _index) setState(() => _index = _tabs!.index);
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    return ListenableBuilder(
      listenable: Listenable.merge([state.selection, state.searching]),
      builder: (context, child) => PopScope(
        canPop: state.selection.value.isEmpty && !state.searching.value && _index == 0,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          if (state.selection.value.isNotEmpty) {
            state.clearSelection();
          } else if (state.searching.value) {
            state.closeSearch();
          } else {
            _tabs?.animateTo(0);
          }
        },
        child: child!,
      ),
      child: widget.child,
    );
  }
}

/// Takes the dock's place while transactions are selected.
class _SelectionDock extends StatelessWidget {
  const _SelectionDock({required this.selected});
  final Set<int> selected;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;
    final count = selected.length;
    final sum = state.allTransactions.where((t) => selected.contains(t.id)).fold(0, (s, t) => s + t.signedAmount);
    // A narrow phone or large letters: no room for the word on the button.
    final tight = MediaQuery.sizeOf(context).width / MediaQuery.textScalerOf(context).scale(1) < 330;
    Widget action(IconData icon, String label, VoidCallback onTap, {bool strong = false}) => Padding(
      padding: const EdgeInsets.only(left: 4),
      child: strong && !tight
          ? FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: dark ? AppColors.limeGreen : AppColors.deepGreen,
                foregroundColor: dark ? AppColors.ink : Colors.white,
                minimumSize: const Size(0, 44),
                padding: const EdgeInsets.symmetric(horizontal: 14),
              ),
              onPressed: onTap,
              icon: Icon(icon, size: 19),
              label: Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
            )
          : strong
          ? IconButton.filled(tooltip: label, onPressed: onTap, icon: Icon(icon))
          : IconButton(tooltip: label, onPressed: onTap, icon: Icon(icon)),
    );
    return SafeArea(
      key: const ValueKey('selection-dock'),
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(30),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: dark ? 0.35 : 0.07),
                blurRadius: 20,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Glass(
            radius: 30,
            opacity: dark ? 0.16 : 0.92,
            padding: const EdgeInsets.fromLTRB(4, 5, 6, 5),
            child: SizedBox(
              height: 50,
              child: Row(
                children: [
                  IconButton(
                    tooltip: tr('বাতিল', 'Cancel'),
                    onPressed: state.clearSelection,
                    icon: const Icon(Icons.close_rounded),
                  ),
                  Expanded(
                    // Two lines in a bar of fixed height: with a large phone font they shrink to fit.
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            formatMoney(sum, withSymbol: true, showPlus: true),
                            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5, color: scheme.onSurface),
                          ),
                          Text(
                            tr('${nd(count)}টি বাছাই', '$count selected'),
                            style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                  ),
                  action(Icons.select_all_rounded, tr('সব বাছুন', 'Select all'), state.selectAllVisible),
                  action(Icons.delete_outline_rounded, tr('মুছুন', 'Delete'), () => deleteSelectedTxns(context)),
                  action(
                    Icons.drive_file_move_outline,
                    tr('সরান', 'Move'),
                    () => moveSelectedTxns(context),
                    strong: true,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header();

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final wide = MediaQuery.sizeOf(context).width >= HomeScreen.wideFrom;
    final filterButton = Padding(
      padding: const EdgeInsets.only(right: 10),
      child: GlassIconButton(
        icon: Icons.filter_alt_outlined,
        tooltip: usesMouse ? tr('ফিল্টার (Ctrl+F)', 'Filter (Ctrl+F)') : tr('ফিল্টার', 'Filter'),
        badge: state.filterActive,
        onTap: () => showFilterSheet(context),
      ),
    );
    if (wide) return _bar(context, state, wide, filterButton);
    return ValueListenableBuilder(
      valueListenable: state.searching,
      builder: (context, searching, _) => searching ? const _SearchBar() : _bar(context, state, wide, filterButton),
    );
  }

  Widget _bar(BuildContext context, AppState state, bool wide, Widget filterButton) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 10, 14, 4),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(11),
            child: Image.asset('assets/brand/logo.png', width: 38, height: 38, filterQuality: FilterQuality.medium),
          ),
          const SizedBox(width: 11),
          Expanded(
            // On a small phone the name gets a little smaller instead of being cut off.
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                tr('হালাল হিসাব', 'Halal Hisab'),
                maxLines: 1,
                style: TextStyle(
                  fontFamily: AppTheme.brandFont,
                  fontFamilyFallback: AppTheme.fontFallback,
                  fontSize: 23,
                  height: 1.2,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.2,
                  color: scheme.onSurface,
                ),
              ),
            ),
          ),
          // A phone has room for three buttons: there the menu shows the sync state, and a strip
          // under the header tells when sync has stopped.
          if (wide) ...const [_HeaderSearch(), _SyncBadge()] else
            _AwayFromLoans(
              child: Padding(
                padding: const EdgeInsets.only(right: 10),
                child: GlassIconButton(
                  icon: Icons.search_rounded,
                  tooltip: tr('খুঁজুন', 'Search'),
                  onTap: () {
                    state.searching.value = true;
                    DefaultTabController.of(context).animateTo(HomeScreen.transactionsTab);
                  },
                ),
              ),
            ),
          // Not on the Loans tab, where the transaction filter changes nothing.
          if (wide) filterButton else _AwayFromLoans(child: filterButton),
          Builder(
            builder: (btnContext) => GlassIconButton(
              icon: Icons.more_horiz_rounded,
              tooltip: tr('আরও', 'More'),
              onTap: () => _openMenu(btnContext),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openMenu(BuildContext btnContext) async {
    final box = btnContext.findRenderObject() as RenderBox;
    final overlay = Overlay.of(btnContext).context.findRenderObject() as RenderBox;
    final pos = RelativeRect.fromRect(
      Rect.fromPoints(
        box.localToGlobal(Offset(0, box.size.height + 6), ancestor: overlay),
        box.localToGlobal(box.size.bottomRight(Offset.zero), ancestor: overlay),
      ),
      Offset.zero & overlay.size,
    );
    PopupMenuItem<String> item(String v, IconData icon, String text) => PopupMenuItem(
      value: v,
      child: Row(
        children: [
          Icon(icon, size: 22),
          const SizedBox(width: 14),
          Flexible(
            child: Text(text, style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
    final v = await showMenu<String>(
      context: btnContext,
      position: pos,
      items: [
        item('cat', Icons.category_outlined, tr('ক্যাটাগরি', 'Categories')),
        item('pdf', Icons.picture_as_pdf_outlined, tr('রিপোর্ট (PDF / Excel)', 'Report (PDF / Excel)')),
        item('sync', Icons.sync_rounded, tr('ফোন ও কম্পিউটারে সিঙ্ক', 'Sync phone & computer')),
        item('backup', Icons.cloud_upload_outlined, tr('ব্যাকআপ ও রিস্টোর', 'Backup & restore')),
        item('settings', Icons.settings_outlined, tr('সেটিংস', 'Settings')),
        const PopupMenuDivider(),
        const PopupMenuItem(value: 'sync', child: _SyncState()),
      ],
    );
    if (v == null || !btnContext.mounted) return;
    final Widget page = switch (v) {
      'cat' => const CategoriesScreen(),
      'pdf' => const ReportScreen(),
      'backup' => const BackupScreen(),
      'sync' => const SyncScreen(),
      _ => const SettingsScreen(),
    };
    Navigator.of(btnContext).push(MaterialPageRoute(builder: (_) => page));
  }
}

/// The search text of the filter, in a text box: it follows the filter when that changes elsewhere
/// ("Clear", ×).
mixin _SearchText<T extends StatefulWidget> on State<T> {
  final ctrl = TextEditingController();
  final focus = FocusNode();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final shown = AppScope.of(context).filter.search;
    if (ctrl.text != shown) ctrl.text = shown;
  }

  @override
  void dispose() {
    ctrl.dispose();
    focus.dispose();
    super.dispose();
  }

  void search(String q) => AppScope.read(context).setSearch(q);
}

/// Wide windows (the Windows app): a search box in the header, like desktop apps.
class _HeaderSearch extends StatefulWidget {
  const _HeaderSearch();

  @override
  State<_HeaderSearch> createState() => _HeaderSearchState();
}

class _HeaderSearchState extends State<_HeaderSearch> with _SearchText {
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 10),
      child: SizedBox(
        width: 260,
        height: 44,
        child: TextField(
          controller: ctrl,
          focusNode: focus,
          onChanged: search,
          textAlignVertical: TextAlignVertical.center,
          decoration: InputDecoration(
            hintText: _searchHint,
            prefixIcon: const Icon(Icons.search_rounded, size: 20),
            suffixIcon: ctrl.text.isEmpty
                ? null
                : IconButton(
                    tooltip: tr('মুছুন', 'Clear'),
                    icon: const Icon(Icons.close_rounded, size: 18),
                    onPressed: () => search(''),
                  ),
            isDense: true,
            contentPadding: EdgeInsets.zero,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(22)),
          ),
        ),
      ),
    );
  }
}

String get _searchHint => tr('নোট, ক্যাটাগরি বা টাকা', 'Note, category or amount');

/// The phone layout: takes the header's place while searching. Back or the arrow closes it.
class _SearchBar extends StatefulWidget {
  const _SearchBar();

  @override
  State<_SearchBar> createState() => _SearchBarState();
}

class _SearchBarState extends State<_SearchBar> with _SearchText {
  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
      child: Glass(
        radius: 23,
        opacity: dark ? 0.12 : 0.85,
        child: SizedBox(
          height: 46,
          child: TextField(
            controller: ctrl,
            focusNode: focus,
            autofocus: true,
            textInputAction: TextInputAction.search,
            onChanged: search,
            textAlignVertical: TextAlignVertical.center,
            decoration: InputDecoration(
              hintText: _searchHint,
              filled: false,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              isDense: true,
              contentPadding: EdgeInsets.zero,
              prefixIcon: IconButton(
                tooltip: tr('খোঁজা বন্ধ', 'Close search'),
                onPressed: AppScope.read(context).closeSearch,
                icon: const Icon(Icons.arrow_back_rounded),
              ),
              suffixIcon: ctrl.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: tr('মুছুন', 'Clear'),
                      icon: const Icon(Icons.close_rounded, size: 20),
                      onPressed: () {
                        search('');
                        focus.requestFocus();
                      },
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// At the bottom of the menu: when the data was last the same on every device.
class _SyncState extends StatelessWidget {
  const _SyncState();

  @override
  Widget build(BuildContext context) {
    final sync = DriveSync.of(AppScope.of(context));
    final scheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: sync,
      builder: (context, _) {
        final (icon, title) = !sync.enabled
            ? (Icons.cloud_off_outlined, tr('সিঙ্ক বন্ধ', 'Sync is off'))
            : sync.busy
            ? (Icons.cloud_sync_outlined, tr('সিঙ্ক হচ্ছে…', 'Syncing…'))
            : sync.lastError != null
            ? (Icons.cloud_off_outlined, tr('সিঙ্ক হয়নি, শেষ সিঙ্ক', 'Not synced now, last sync'))
            : sync.dirty
            ? (Icons.cloud_upload_outlined, tr('পাঠানো বাকি, শেষ সিঙ্ক', 'Waiting to send, last sync'))
            : (Icons.cloud_done_outlined, tr('শেষ সিঙ্ক', 'Last sync'));
        final color = sync.lastError != null ? AppColors.negative(context) : scheme.onSurfaceVariant;
        return Row(
          children: [
            Icon(icon, size: 20, color: color),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: TextStyle(fontSize: 12.5, color: color)),
                  if (sync.enabled)
                    Text(
                      sync.last == null
                          ? tr('এখনো হয়নি', 'Not yet')
                          : '${fmtDateLong(sync.last!)}, ${fmtTime(sync.last!)}',
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Shown in the header while sync is on: the state at a glance; a tap opens the sync page.
class _SyncBadge extends StatelessWidget {
  const _SyncBadge();

  @override
  Widget build(BuildContext context) {
    final sync = DriveSync.of(AppScope.of(context));
    return ListenableBuilder(
      listenable: sync,
      builder: (context, _) {
        if (!sync.enabled) return const SizedBox.shrink();
        final (icon, tip) = sync.busy
            ? (Icons.cloud_sync_outlined, tr('সিঙ্ক হচ্ছে…', 'Syncing…'))
            : sync.lastError != null
            ? (Icons.cloud_off_outlined, sync.lastError!)
            : sync.dirty
            ? (Icons.cloud_upload_outlined, tr('পরিবর্তন পাঠানো বাকি', 'Changes waiting to be sent'))
            : (Icons.cloud_done_outlined, tr('সিঙ্ক হয়েছে', 'Synced'));
        return Padding(
          padding: const EdgeInsets.only(right: 10),
          child: GlassIconButton(
            icon: icon,
            tooltip: tip,
            badge: sync.lastError != null,
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SyncScreen())),
          ),
        );
      },
    );
  }
}

/// The floating dock at the bottom: switch between the three tabs, and the + button.
class _Dock extends StatelessWidget {
  const _Dock();

  @override
  Widget build(BuildContext context) {
    final ctrl = DefaultTabController.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;
    final items = [
      (Icons.donut_large_rounded, tr('সারসংক্ষেপ', 'Overview')),
      (Icons.receipt_long_rounded, tr('লেনদেন', 'Transactions')),
      (Icons.swap_horiz_rounded, tr('দেনা-পাওনা', 'Loans')),
    ];
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
        child: Row(
          children: [
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(30),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: dark ? 0.35 : 0.07),
                      blurRadius: 20,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Glass(
                  radius: 30,
                  opacity: dark ? 0.16 : 0.86,
                  padding: const EdgeInsets.all(5),
                  child: AnimatedBuilder(
                    animation: ctrl.animation!,
                    builder: (context, _) {
                      final pos = ctrl.animation!.value; // 0..2
                      return SizedBox(
                        height: 50,
                        child: LayoutBuilder(
                          builder: (context, c) {
                            final w = c.maxWidth / items.length;
                            return Stack(
                              children: [
                                Positioned(
                                  left: w * pos,
                                  top: 0,
                                  bottom: 0,
                                  width: w,
                                  child: Container(
                                    decoration: BoxDecoration(
                                      color: dark ? AppColors.limeGreen : AppColors.deepGreen,
                                      borderRadius: BorderRadius.circular(25),
                                    ),
                                  ),
                                ),
                                Row(
                                  children: [
                                    for (var i = 0; i < items.length; i++)
                                      Expanded(
                                        child: _DockTab(
                                          icon: items[i].$1,
                                          label: items[i].$2,
                                          selected: (pos - i).abs() < 0.5,
                                          onTap: () => ctrl.animateTo(i),
                                          selectedColor: dark ? AppColors.ink : Colors.white,
                                          color: scheme.onSurfaceVariant,
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            );
                          },
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            // + opens a new expense straight away (the most common entry); the sheet's own
            // Expense / Income switch is right at its top. On the Loans tab it opens a new loan.
            ListenableBuilder(
              listenable: ctrl,
              builder: (context, _) => ctrl.index == HomeScreen.loansTab
                  ? _AddButton(
                      tooltip: tr('নতুন ধার', 'New loan'),
                      onTap: () => showLoanSheet(context, side: AppScope.read(context).loanSide.value),
                    )
                  : _AddButton(
                      tooltip: tr('নতুন লেনদেন', 'New transaction'),
                      onTap: () => showEntrySheet(context, type: TxType.debit),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DockTab extends StatelessWidget {
  const _DockTab({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    required this.selectedColor,
    required this.color,
  });
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Color selectedColor;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final c = selected ? selectedColor : color;
    final bigText = MediaQuery.textScalerOf(context).scale(10) > 12;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: SizedBox.expand(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  // With a large phone font the icon steps aside, so the word fits.
                  if (!bigText) ...[Icon(icon, size: 21, color: c), const SizedBox(height: 2)],
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        label,
                        maxLines: 1,
                        style: TextStyle(
                          color: c,
                          fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                          fontSize: bigText ? 14 : 11.5,
                          height: 1.25,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AddButton extends StatelessWidget {
  const _AddButton({required this.tooltip, required this.onTap});
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Container(
        width: 60,
        height: 60,
        decoration: BoxDecoration(
          // Brand green, so the white + is easy to see (lime under white was too faint).
          gradient: AppColors.greenGradient,
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(color: AppColors.brandGreen.withValues(alpha: 0.3), blurRadius: 16, offset: const Offset(0, 4)),
          ],
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: const Icon(Icons.add_rounded, color: Colors.white, size: 32),
          ),
        ),
      ),
    );
  }
}

/// After +: expense or income?
void chooseEntryType(BuildContext context) {
  showModalBottomSheet(
    context: context,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 14),
              child: Text(
                tr('কী যোগ করবেন?', 'What would you like to add?'),
                style: Theme.of(ctx).textTheme.titleLarge,
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: _BigChoice(
                    label: tr('খরচ', 'Expense'),
                    icon: Icons.north_east_rounded,
                    color: AppColors.expenseAccent,
                    textColor: AppColors.onExpenseAccent,
                    onTap: () {
                      Navigator.pop(ctx);
                      showEntrySheet(context, type: TxType.debit);
                    },
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _BigChoice(
                    label: tr('আয়', 'Income'),
                    icon: Icons.south_west_rounded,
                    gradient: AppColors.greenGradient,
                    textColor: Colors.white,
                    onTap: () {
                      Navigator.pop(ctx);
                      showEntrySheet(context, type: TxType.credit);
                    },
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

class _BigChoice extends StatelessWidget {
  const _BigChoice({
    required this.label,
    required this.icon,
    required this.textColor,
    required this.onTap,
    this.color,
    this.gradient,
  });
  final String label;
  final IconData icon;
  final Color? color;
  final Gradient? gradient;
  final Color textColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(color: color, gradient: gradient, borderRadius: BorderRadius.circular(24)),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 26),
            child: Column(
              children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(color: textColor.withValues(alpha: 0.14), shape: BoxShape.circle),
                  child: Icon(icon, color: textColor, size: 28),
                ),
                const SizedBox(height: 10),
                Text(
                  label,
                  style: TextStyle(color: textColor, fontSize: 18, fontWeight: FontWeight.w800),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Keeps the phone layout at a readable width in the middle of a wider window.
class _MaxWidth extends StatelessWidget {
  const _MaxWidth({required this.enabled, required this.child, this.maxWidth = HomeScreen.narrowMaxWidth});
  final bool enabled;
  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    if (!enabled) return child;
    return Align(
      alignment: Alignment.topCenter,
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: child,
      ),
    );
  }
}

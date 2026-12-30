/// Keeps the phone app and the Windows app on the same data through Google Drive.
///
/// Both apps, signed in to the same Google account, share one file in the user's Drive
/// ("Halal Hisab Backup/halal_hisab_sync.json"). A sync:
/// 1. reads that file (if anything changed since last time),
/// 2. combines it with this device's data, record by record (see [SyncSnapshot.merge]),
/// 3. saves the result on this device and, if it differs, writes it back to Drive.
///
/// It runs a few seconds after every change, when the app opens or comes back to the
/// front, and every minute while the app is on screen (a quick "did the file change?"
/// check). Nothing goes online while sync is off.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../backup/drive_client.dart';
import '../backup/web_auth.dart';
import '../l10n/lang.dart';
import '../platform/platform.dart';
import '../state/app_state.dart';
import '../utils/bn_date.dart';
import '../utils/fnv.dart';
import 'sync_data.dart';

enum SyncOutcome { done, unchanged, off, needsSignIn, notConfigured, offline, failed, tooNew, needsChoice, busy }

/// When sync is turned on and both this device and Drive already have (different) data.
enum FirstSyncChoice { combine, useDrive }

class DriveSync extends ChangeNotifier {
  DriveSync._(this.state);
  final AppState state;

  static final _instances = Expando<DriveSync>();

  /// One instance per app state.
  static DriveSync of(AppState state) => _instances[state] ??= DriveSync._(state);

  /// Only for tests: another way to reach "Drive".
  @visibleForTesting
  static Future<DriveAuthResult> Function({required bool interactive})? authOverride;
  @visibleForTesting
  static DriveClient Function(String token)? clientOverride;

  /// Off in tests: no timers (sync runs only when the test calls it).
  @visibleForTesting
  static bool timers = true;

  static const _kOn = 'sync_on',
      _kEmail = 'sync_email',
      _kFile = 'sync_file',
      _kVersion = 'sync_version',
      _kHash = 'sync_hash',
      _kLast = 'sync_last',
      _kError = 'sync_error',
      _kDirty = 'sync_dirty';

  bool enabled = false;
  String? email;
  String? fileId;
  String? remoteVersion;
  String? lastHash;
  DateTime? last;
  String? lastError;
  bool dirty = false;

  bool busy = false;
  bool _loaded = false;
  Timer? _debounce;
  Timer? _poll;
  bool _visible = true;

  /// How long after a change the sync starts (more changes in that time wait together).
  static const changeDelay = Duration(seconds: 4);

  /// How often the app looks for changes from the other device while on screen.
  static const pollEvery = Duration(seconds: 60);

  Future<void> load() async {
    final db = state.db;
    enabled = await db.getMeta(_kOn) == '1';
    email = _nz(await db.getMeta(_kEmail));
    fileId = _nz(await db.getMeta(_kFile));
    remoteVersion = _nz(await db.getMeta(_kVersion));
    lastHash = _nz(await db.getMeta(_kHash));
    last = DateTime.tryParse(await db.getMeta(_kLast) ?? '');
    lastError = _nz(await db.getMeta(_kError));
    dirty = await db.getMeta(_kDirty) == '1';
    _loaded = true;
    db.onLocalChange = _onLocalChange;
    _schedulePoll();
    notifyListeners();
  }

  static String? _nz(String? s) => (s == null || s.isEmpty) ? null : s;

  Future<void> _save() async {
    final db = state.db;
    await db.setMeta(_kOn, enabled ? '1' : '0');
    await db.setMeta(_kEmail, email ?? '');
    await db.setMeta(_kFile, fileId ?? '');
    await db.setMeta(_kVersion, remoteVersion ?? '');
    await db.setMeta(_kHash, lastHash ?? '');
    await db.setMeta(_kLast, last?.toIso8601String() ?? '');
    await db.setMeta(_kError, lastError ?? '');
    await db.setMeta(_kDirty, dirty ? '1' : '0');
    notifyListeners();
  }

  // ------------------------------------------------------------ when to sync

  void _onLocalChange() {
    if (!enabled) return;
    if (!dirty) {
      dirty = true;
      state.db.setMeta(_kDirty, '1');
      notifyListeners();
    }
    _debounce?.cancel();
    if (timers) _debounce = Timer(changeDelay, () => syncNow());
  }

  void _schedulePoll() {
    _poll?.cancel();
    if (!enabled || !_visible || !timers) return;
    _poll = Timer.periodic(pollEvery, (_) => check());
  }

  /// The app came to the front.
  void appShown() {
    _visible = true;
    _schedulePoll();
    check();
  }

  /// The app went to the background: send what is waiting, then stop looking.
  void appHidden() {
    _visible = false;
    _poll?.cancel();
    if (dirty) syncNow();
  }

  /// Before the Windows app closes: send what is waiting (at most a few seconds).
  Future<void> flush() async {
    _debounce?.cancel();
    if (!enabled || !dirty) return;
    await syncNow().timeout(const Duration(seconds: 8), onTimeout: () => SyncOutcome.offline);
  }

  /// Quick check: syncs only if something changed here or in Drive.
  Future<SyncOutcome> check() async {
    if (!_loaded) await load();
    if (!enabled) return SyncOutcome.off;
    if (busy) return SyncOutcome.busy;
    if (dirty || fileId == null) return syncNow();
    final auth = await _auth(false);
    if (auth.token == null) return syncNow(); // records the sign-in problem
    final client = _client(auth.token!);
    try {
      final v = await client.version(fileId!);
      if (v != null && v == remoteVersion) return SyncOutcome.unchanged;
    } on DriveException {
      // a full sync shows the problem
    } finally {
      client.close();
    }
    return syncNow();
  }

  // ------------------------------------------------------------ turning on / off

  /// Turns sync on (asks Google for permission if needed) and syncs straight away.
  /// If this device and Drive both have different data, returns needsChoice with the
  /// counts, and the screen asks the user; then call again with [choice].
  Future<(SyncOutcome, String?, (int, int)?)> enable({FirstSyncChoice? choice}) async {
    final auth = await _auth(true);
    if (auth.status != DriveAuthStatus.ok || auth.token == null) {
      return (_authOutcome(auth.status), auth.message, null);
    }
    final client = _client(auth.token!);
    try {
      email = await client.userEmail();
      WebAuth.rememberAccount(email);
      if (choice == null) {
        final (remote, _, _) = await _readRemote(client);
        final local = await state.db.exportSnapshot();
        if (remote != null && !remote.isEmpty && !local.isEmpty && !_sameLive(local, remote)) {
          return (SyncOutcome.needsChoice, null, (local.liveTxnCount, remote.liveTxnCount));
        }
      } else if (choice == FirstSyncChoice.useDrive) {
        await state.db.wipeLocalOnly();
      }
    } on DriveException catch (e) {
      return (e.status == 0 ? SyncOutcome.offline : SyncOutcome.failed, e.message, null);
    } on SyncFormatException catch (e) {
      return (e.tooNew ? SyncOutcome.tooNew : SyncOutcome.failed, e.message, null);
    } finally {
      client.close();
    }
    enabled = true;
    dirty = true;
    lastError = null;
    await _save();
    _schedulePoll();
    final o = await syncNow(interactive: true);
    return (o, lastError, null);
  }

  /// Both have the same entries already (for example the same backup was restored on
  /// both): no need to ask.
  static bool _sameLive(SyncSnapshot a, SyncSnapshot b) {
    Set<String> live(SyncSnapshot s) => {
      for (final t in s.txns.values)
        if (!t.del) t.uid,
      for (final l in s.loans.values)
        if (!l.del) l.uid,
    };
    final x = live(a), y = live(b);
    return x.length == y.length && x.containsAll(y);
  }

  /// Turns sync off. The data stays on this device and in Drive.
  Future<void> disable() async {
    enabled = false;
    _debounce?.cancel();
    _poll?.cancel();
    fileId = null;
    remoteVersion = null;
    lastHash = null;
    dirty = false;
    lastError = null;
    await _save();
    if (await state.db.getMeta('drive_on') != '1') await DriveAuth.signOut();
  }

  // ------------------------------------------------------------ the sync itself

  Future<DriveAuthResult> _auth(bool interactive) => (authOverride ?? DriveAuth.authorize)(interactive: interactive);

  DriveClient _client(String token) => (clientOverride ?? DriveClient.new)(token);

  static SyncOutcome _authOutcome(DriveAuthStatus s) => switch (s) {
    DriveAuthStatus.notConfigured => SyncOutcome.notConfigured,
    DriveAuthStatus.offline => SyncOutcome.offline,
    DriveAuthStatus.needsConsent || DriveAuthStatus.canceled => SyncOutcome.needsSignIn,
    // web version: a quiet new sign-in comes soon; changes wait (no error).
    DriveAuthStatus.busy || DriveAuthStatus.later => SyncOutcome.busy,
    _ => SyncOutcome.failed,
  };

  /// Reads the sync file. If two were made at the same time (both devices turned sync
  /// on together), they are combined and the newer one is removed.
  Future<(SyncSnapshot?, String?, String?)> _readRemote(DriveClient client) async {
    if (fileId != null) {
      final v = await client.version(fileId!);
      if (v != null) {
        final snap = SyncSnapshot.decode(utf8.decode(await client.download(fileId!), allowMalformed: true));
        return (snap, fileId, v);
      }
      fileId = null; // deleted in Drive: look again / make a new one
    }
    final found = await client.findByName(DriveClient.syncFileName);
    if (found.isEmpty) return (null, null, null);
    var snap = SyncSnapshot.decode(utf8.decode(await client.download(found.first.id), allowMalformed: true));
    for (final extra in found.skip(1)) {
      try {
        final other = SyncSnapshot.decode(utf8.decode(await client.download(extra.id), allowMalformed: true));
        snap = SyncSnapshot.merge(snap, other);
        await client.delete(extra.id);
      } on SyncFormatException {
        // leave a file we do not understand alone
      }
    }
    return (snap, found.first.id, found.length > 1 ? null : found.first.version);
  }

  // FNV-1a, enough to notice "nothing changed since last time"
  static String _hash(String s) => fnv1a63(s);

  /// Syncs now. Never shows anything unless [interactive] (then Google may ask to sign in).
  Future<SyncOutcome> syncNow({bool interactive = false}) async {
    if (!_loaded) await load();
    if (!enabled) return SyncOutcome.off;
    if (busy) {
      // a change during a sync: run again right after it
      _debounce?.cancel();
      if (timers) _debounce = Timer(changeDelay, () => syncNow());
      return SyncOutcome.busy;
    }
    _debounce?.cancel();
    busy = true;
    notifyListeners();
    try {
      final auth = await _auth(interactive);
      if (auth.status != DriveAuthStatus.ok || auth.token == null) {
        final o = _authOutcome(auth.status);
        if (o != SyncOutcome.busy) {
          lastError = switch (o) {
            SyncOutcome.needsSignIn => tr('Google-এ আবার লগইন করতে হবে', 'Please sign in to Google again'),
            SyncOutcome.notConfigured => tr('Google সেটআপ শেষ হয়নি', 'Google setup is not finished'),
            SyncOutcome.offline => tr('ইন্টারনেট নেই', 'No internet connection'),
            _ => auth.message ?? tr('Google-এ ঢোকা যায়নি', 'Could not reach Google'),
          };
          await _save();
        }
        return o;
      }
      final client = _client(auth.token!);
      try {
        for (var attempt = 0; attempt < 4; attempt++) {
          final r = await _syncOnce(client);
          if (r != null) return r;
        }
        return SyncOutcome.busy; // kept changing; the next change tries again
      } on DriveException catch (e) {
        lastError = e.status == 0 ? tr('ইন্টারনেট নেই', 'No internet connection') : e.message;
        await _save();
        return e.status == 0 ? SyncOutcome.offline : SyncOutcome.failed;
      } on SyncFormatException catch (e) {
        lastError = e.tooNew
            ? tr(
                'Drive-এর সিঙ্ক ফাইলটা নতুন ভার্সনের অ্যাপের। এই অ্যাপটা আপডেট করুন।',
                'The sync file comes from a newer version of the app. Please update this app.',
              )
            : e.message;
        await _save();
        return e.tooNew ? SyncOutcome.tooNew : SyncOutcome.failed;
      } finally {
        client.close();
      }
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  /// One round. null = something changed on this device meanwhile, try again.
  Future<SyncOutcome?> _syncOnce(DriveClient client) async {
    final db = state.db;
    final (remote, id, version) = await _readRemote(client);
    final rev = db.revision;
    final local = await db.exportSnapshot();
    final merged = SyncSnapshot.merge(local, remote ?? SyncSnapshot()).resolve();
    final mergedText = merged.canonical;
    final changedHere = mergedText != local.canonical;
    final changedThere = remote == null || mergedText != remote.canonical;

    if (changedHere) {
      if (!await db.applySnapshot(merged, expectRevision: rev)) return null;
      await state.reload();
    } else if (db.revision != rev) {
      return null;
    }

    var newVersion = version;
    var newId = id;
    if (changedThere) {
      final by = isWeb ? 'web' : (isDesktop ? 'computer' : 'phone');
      final bytes = utf8.encode(merged.encode(by: by));
      if (newId == null) {
        final folder = await client.ensureFolder(knownId: await db.getMeta('drive_folder'));
        final f = await client.upload(folder, DriveClient.syncFileName, bytes);
        newId = f.id;
        newVersion = f.version;
      } else {
        // The other device wrote meanwhile: read again and combine with that too.
        final now = await client.version(newId);
        if (version != null && now != null && now != version) {
          fileId = newId;
          return null;
        }
        newVersion = await client.replaceContent(newId, bytes);
      }
    }
    fileId = newId;
    remoteVersion = newVersion;
    lastHash = _hash(mergedText);
    last = DateTime.now();
    lastError = null;
    if (db.revision == rev) dirty = false;
    await _save();
    if (dirty && timers) {
      _debounce?.cancel();
      _debounce = Timer(changeDelay, () => syncNow());
    }
    return changedHere || changedThere ? SyncOutcome.done : SyncOutcome.unchanged;
  }

  String statusLine() {
    if (!enabled) {
      return tr(
        'বন্ধ আছে। ফোন আর কম্পিউটার দুটোতেই একই Google অ্যাকাউন্টে চালু করলে দুটোতে একই হিসাব থাকবে।',
        'Off. Turn it on on your phone and your computer with the same Google account to keep the same data on both.',
      );
    }
    final l = last == null ? tr('এখনো হয়নি', 'not yet') : '${fmtDateLong(last!)}, ${fmtTime(last!)}';
    final waiting = dirty ? tr('\nনতুন পরিবর্তন পাঠানোর অপেক্ষায়', '\nNew changes are waiting to be sent') : '';
    return tr('শেষ সিঙ্ক: $l$waiting', 'Last sync: $l$waiting');
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _poll?.cancel();
    super.dispose();
  }
}

/// Automatic backup to Google Drive.
///
/// The user turns it on, picks how often (daily, every 3 days, weekly, monthly),
/// and the app uploads a full JSON backup to the "Halal Hisab Backup" folder in
/// their Drive when one is due. The check runs when the app is opened and when
/// it is closed / sent to the background; entries can only change while the app
/// is open, so this never misses a change. Nothing goes online while it is off.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../import_export/backup_service.dart';
import '../l10n/lang.dart';
import '../state/app_state.dart';
import '../utils/bn_date.dart';
import '../utils/fnv.dart';
import 'drive_client.dart';
import 'web_auth.dart';

enum BackupFrequency {
  daily('daily', 'প্রতিদিন', 'Daily'),
  every3Days('3days', '৩ দিনে', '3 days'),
  weekly('weekly', 'সাপ্তাহিক', 'Weekly'),
  monthly('monthly', 'মাসিক', 'Monthly');

  const BackupFrequency(this.key, this._bn, this._en);
  final String key;
  final String _bn;
  final String _en;
  String get label => tr(_bn, _en);

  DateTime next(DateTime last) => switch (this) {
    BackupFrequency.daily => last.add(const Duration(days: 1)),
    BackupFrequency.every3Days => last.add(const Duration(days: 3)),
    BackupFrequency.weekly => last.add(const Duration(days: 7)),
    BackupFrequency.monthly => DateTime(last.year, last.month + 1, last.day, last.hour, last.minute),
  };

  static BackupFrequency fromKey(String? k) =>
      BackupFrequency.values.firstWhere((f) => f.key == k, orElse: () => BackupFrequency.weekly);
}

/// empty: there is nothing to back up yet (a new phone, for example).
enum BackupOutcome { done, unchanged, notDue, off, empty, needsSignIn, notConfigured, offline, failed }

/// Settings and state, saved in the database's meta table.
class DriveBackupSettings {
  bool enabled = false;
  BackupFrequency frequency = BackupFrequency.weekly;
  DateTime? last;
  String? email;
  String? folderId;
  String? lastError;
  String? lastHash;
  int keep = 10;

  DateTime? get nextDue => !enabled ? null : (last == null ? DateTime.now() : frequency.next(last!));
}

class DriveBackup extends ChangeNotifier {
  DriveBackup._(this.state);
  final AppState state;

  static final _instances = Expando<DriveBackup>();

  /// One instance per app state.
  static DriveBackup of(AppState state) => _instances[state] ??= DriveBackup._(state);

  /// Only for tests: another way to reach "Drive".
  @visibleForTesting
  static Future<DriveAuthResult> Function({required bool interactive})? authOverride;
  @visibleForTesting
  static DriveClient Function(String token)? clientOverride;

  Future<DriveAuthResult> _auth({required bool interactive}) =>
      (authOverride ?? DriveAuth.authorize)(interactive: interactive);

  DriveClient _client(String token) => (clientOverride ?? DriveClient.new)(token);

  final settings = DriveBackupSettings();
  bool busy = false;
  bool _loaded = false;

  static const _kOn = 'drive_on',
      _kFreq = 'drive_freq',
      _kLast = 'drive_last',
      _kEmail = 'drive_email',
      _kFolder = 'drive_folder',
      _kError = 'drive_error',
      _kHash = 'drive_hash',
      _kKeep = 'drive_keep';

  static const filePrefix = 'halal_hisab_backup_';

  Future<void> load() async {
    final db = state.db;
    settings
      ..enabled = await db.getMeta(_kOn) == '1'
      ..frequency = BackupFrequency.fromKey(await db.getMeta(_kFreq))
      ..last = DateTime.tryParse(await db.getMeta(_kLast) ?? '')
      ..email = await db.getMeta(_kEmail)
      ..folderId = await db.getMeta(_kFolder)
      ..lastError = await db.getMeta(_kError)
      ..lastHash = await db.getMeta(_kHash)
      ..keep = int.tryParse(await db.getMeta(_kKeep) ?? '') ?? 10;
    if (settings.lastError?.isEmpty ?? false) settings.lastError = null;
    if (settings.email?.isEmpty ?? false) settings.email = null;
    if (settings.folderId?.isEmpty ?? false) settings.folderId = null;
    _loaded = true;
    notifyListeners();
  }

  Future<void> _save() async {
    final db = state.db;
    await db.setMeta(_kOn, settings.enabled ? '1' : '0');
    await db.setMeta(_kFreq, settings.frequency.key);
    await db.setMeta(_kLast, settings.last?.toIso8601String() ?? '');
    await db.setMeta(_kEmail, settings.email ?? '');
    await db.setMeta(_kFolder, settings.folderId ?? '');
    await db.setMeta(_kError, settings.lastError ?? '');
    await db.setMeta(_kHash, settings.lastHash ?? '');
    await db.setMeta(_kKeep, '${settings.keep}');
    notifyListeners();
  }

  Future<void> setFrequency(BackupFrequency f) async {
    settings.frequency = f;
    await _save();
  }

  /// Turns backup on: asks Google for permission (shows the account picker),
  /// then makes the first backup straight away.
  Future<(BackupOutcome, String?)> enable() async {
    final auth = await _auth(interactive: true);
    if (auth.status != DriveAuthStatus.ok || auth.token == null) {
      return (_authOutcome(auth.status), auth.message);
    }
    final client = _client(auth.token!);
    try {
      settings.email = await client.userEmail();
      WebAuth.rememberAccount(settings.email);
      settings.folderId = await client.ensureFolder(knownId: settings.folderId);
      settings.enabled = true;
      settings.lastError = null;
      await _save();
    } on DriveException catch (e) {
      return (e.status == 0 ? BackupOutcome.offline : BackupOutcome.failed, e.message);
    } finally {
      client.close();
    }
    return (await runIfDue(force: true), settings.lastError);
  }

  /// Turns backup off. The files already in Drive stay there. The Google permission is
  /// given back only if sync does not use it either.
  Future<void> disable() async {
    settings.enabled = false;
    await _save();
    if (await state.db.getMeta('sync_on') != '1') await DriveAuth.signOut();
  }

  static BackupOutcome _authOutcome(DriveAuthStatus s) => switch (s) {
    DriveAuthStatus.notConfigured => BackupOutcome.notConfigured,
    DriveAuthStatus.offline => BackupOutcome.offline,
    DriveAuthStatus.needsConsent || DriveAuthStatus.canceled => BackupOutcome.needsSignIn,
    // web version: a quiet new sign-in comes soon; the backup waits until then.
    DriveAuthStatus.later => BackupOutcome.notDue,
    _ => BackupOutcome.failed,
  };

  // FNV-1a, enough to notice "nothing changed since last time"
  static String _hash(String s) => fnv1a63(s);

  /// Makes a backup if one is due (or always with [force]).
  /// Never shows anything to the user unless [interactive] is true.
  Future<BackupOutcome> runIfDue({bool force = false, bool interactive = false}) async {
    if (!_loaded) await load();
    if (!settings.enabled) return BackupOutcome.off;
    if (busy) return BackupOutcome.notDue;
    // Never an empty backup: on a new phone it would stand on top of the real ones, and push
    // the oldest of them out.
    if (state.allTransactions.isEmpty && state.loans.isEmpty) return BackupOutcome.empty;
    final now = DateTime.now();
    if (!force && settings.last != null && now.isBefore(settings.frequency.next(settings.last!))) {
      return BackupOutcome.notDue;
    }
    final svc = BackupService(state);
    final json = svc.exportJson();
    final hash = _hash(json.replaceFirst(RegExp(r'"exportedAt": "[^"]*"'), ''));
    if (!force && hash == settings.lastHash) return BackupOutcome.unchanged;

    busy = true;
    notifyListeners();
    try {
      var auth = await _auth(interactive: interactive);
      if (auth.status != DriveAuthStatus.ok || auth.token == null) {
        final o = _authOutcome(auth.status);
        if (o == BackupOutcome.notDue) return o;
        settings.lastError = switch (o) {
          BackupOutcome.needsSignIn => tr('Google-এ আবার লগইন করতে হবে', 'Please sign in to Google again'),
          BackupOutcome.notConfigured => tr('Google সেটআপ শেষ হয়নি', 'Google setup is not finished'),
          BackupOutcome.offline => tr('ইন্টারনেট নেই', 'No internet connection'),
          _ => auth.message ?? tr('Google-এ ঢোকা যায়নি', 'Could not reach Google'),
        };
        await _save();
        return o;
      }
      for (var attempt = 0; attempt < 2; attempt++) {
        final client = _client(auth.token!);
        try {
          settings.folderId = await client.ensureFolder(knownId: settings.folderId);
          final stamp = now.toIso8601String().substring(0, 16).replaceAll(RegExp('[-:]'), '').replaceAll('T', '_');
          await client.upload(settings.folderId!, '$filePrefix$stamp.json', utf8.encode(json));
          await _prune(client, utf8.encode(json).length);
          settings
            ..last = now
            ..lastHash = hash
            ..lastError = null;
          await _save();
          return BackupOutcome.done;
        } on DriveException catch (e) {
          if (e.unauthorized && attempt == 0) {
            auth = await _auth(interactive: interactive);
            if (auth.token != null) continue;
          }
          settings.lastError = e.status == 0 ? tr('ইন্টারনেট নেই', 'No internet connection') : e.message;
          await _save();
          return e.status == 0 ? BackupOutcome.offline : BackupOutcome.failed;
        } finally {
          client.close();
        }
      }
      return BackupOutcome.failed;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  /// Keeps the newest ones ([DriveBackupSettings.keep]). An older one that is more than twice as
  /// big as the backup just made stays too: it holds far more than this device has now, so it may
  /// be the one that is needed (a new phone that was not restored yet).
  Future<void> _prune(DriveClient client, int size) async {
    try {
      final files = (await client.list(settings.folderId!)).where((f) => f.name.startsWith(filePrefix)).toList();
      for (final f in files.skip(settings.keep)) {
        if (f.size > size * 2) continue;
        await client.delete(f.id);
      }
    } catch (_) {
      // keeping a few extra old files is harmless
    }
  }

  /// For the restore list.
  Future<(List<DriveFile>, DriveClient)?> listBackups() async {
    final auth = await _auth(interactive: true);
    if (auth.token == null) return null;
    final client = _client(auth.token!);
    settings.folderId = await client.ensureFolder(knownId: settings.folderId);
    final files = (await client.list(
      settings.folderId!,
    )).where((f) => f.name.endsWith('.json') && f.name != DriveClient.syncFileName).toList();
    return (files, client);
  }

  String statusLine() {
    final s = settings;
    if (!s.enabled)
      return tr(
        'বন্ধ আছে। চালু না করলে অ্যাপ ইন্টারনেটে যায় না।',
        'Off. The app does not go online unless you turn this on.',
      );
    final last = s.last == null ? tr('এখনো হয়নি', 'not yet') : '${fmtDateLong(s.last!)}, ${fmtTime(s.last!)}';
    final next = s.nextDue!;
    final nextText = next.isBefore(DateTime.now()) ? tr('এখনই', 'now') : fmtDateLong(next);
    return tr('শেষ ব্যাকআপ: $last\nপরের ব্যাকআপ: $nextText', 'Last backup: $last\nNext backup: $nextText');
  }
}

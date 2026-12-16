import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../data/database.dart';
import '../l10n/lang.dart';

/// App lock: a password (PIN) the user sets, asked when the app opens. Optionally the
/// fingerprint / face or the phone's own screen lock can open it too.
///
/// Only a salted hash of the PIN is stored (in the meta table), never the PIN itself.
class AppLock extends ChangeNotifier {
  AppLock(this.db, {MethodChannel? channel}) : _channel = channel ?? const MethodChannel('halal_hisab/lock');

  static final _instances = Expando<AppLock>();

  /// The one lock for the app.
  static AppLock of(AppDatabase db) => _instances[db] ??= AppLock(db);

  final AppDatabase db;
  final MethodChannel _channel;

  static const _kOn = 'lock_on', _kHash = 'lock_hash', _kSalt = 'lock_salt', _kBio = 'lock_bio', _kLen = 'lock_len', _kFail = 'lock_fail', _kWait = 'lock_wait';

  /// The app locks again after it has been in the background this long.
  static const relockAfter = Duration(minutes: 1);

  /// Computer app: locks after this long without a mouse or keyboard touch, even while
  /// the window stays open (a computer is often left on with the app in the back).
  static const idleLockAfter = Duration(minutes: 5);

  static const minLength = 4, maxLength = 8;

  bool _enabled = false;
  bool _useDevice = false;
  String? _hash;
  String? _salt;
  int _len = 4;
  bool _locked = false;
  DateTime? _hiddenAt;

  int _wrong = 0;
  DateTime? _waitUntil;

  bool get enabled => _enabled;

  /// How many digits the PIN has (the pad checks as soon as that many are typed).
  int get pinLength => _len;

  /// Fingerprint / face / phone screen lock may open the app.
  bool get useDevice => _useDevice;

  /// The lock screen is showing.
  bool get locked => _locked;

  /// After 5 wrong PINs: wait until this time.
  DateTime? get waitUntil => _waitUntil != null && _waitUntil!.isAfter(DateTime.now()) ? _waitUntil : null;

  Future<void> load() async {
    _enabled = await db.getMeta(_kOn) == '1';
    _hash = await db.getMeta(_kHash);
    _salt = await db.getMeta(_kSalt);
    _useDevice = await db.getMeta(_kBio) == '1';
    _len = int.tryParse(await db.getMeta(_kLen) ?? '') ?? 4;
    _wrong = int.tryParse(await db.getMeta(_kFail) ?? '') ?? 0;
    final w = int.tryParse(await db.getMeta(_kWait) ?? '');
    _waitUntil = w == null ? null : DateTime.fromMillisecondsSinceEpoch(w);
    if (_hash == null || _salt == null) _enabled = false;
    _locked = _enabled;
  }

  // ---------------- PIN ----------------

  static bool validPin(String pin) => RegExp('^[0-9]{$minLength,$maxLength}\$').hasMatch(pin);

  static String hashPin(String pin, String salt) {
    // Many rounds of SHA-256, so a copied database does not give the PIN away quickly.
    List<int> d = utf8.encode('$salt:$pin');
    for (var i = 0; i < 20000; i++) {
      d = sha256.convert(d).bytes;
    }
    return base64.encode(d);
  }

  bool checkPin(String pin) {
    if (_hash == null || _salt == null || waitUntil != null) return false;
    if (hashPin(pin, _salt!) == _hash) {
      _wrong = 0;
      _waitUntil = null;
      db.setMeta(_kFail, '0');
      return true;
    }
    _wrong++;
    if (_wrong % 5 == 0) {
      // Every 5 wrong tries the wait doubles: 30 s, 1 min, 2 min ... up to 1 hour.
      // Remembered in the database, so closing the app does not skip it.
      final secs = min(3600, 30 * (1 << min(10, _wrong ~/ 5 - 1)));
      _waitUntil = DateTime.now().add(Duration(seconds: secs));
      db.setMeta(_kWait, '${_waitUntil!.millisecondsSinceEpoch}');
    }
    db.setMeta(_kFail, '$_wrong');
    return false;
  }

  /// Turns the lock on with this PIN (or changes the PIN).
  Future<void> setPin(String pin) async {
    final r = Random.secure();
    final salt = base64.encode(List.generate(16, (_) => r.nextInt(256)));
    _salt = salt;
    _hash = hashPin(pin, salt);
    _enabled = true;
    _len = pin.length;
    await db.setMeta(_kLen, '$_len');
    await db.setMeta(_kSalt, salt);
    await db.setMeta(_kHash, _hash!);
    await db.setMeta(_kOn, '1');
    notifyListeners();
  }

  Future<void> turnOff() async {
    _enabled = false;
    _locked = false;
    _hash = null;
    _salt = null;
    await db.setMeta(_kOn, '0');
    await db.setMeta(_kHash, '');
    await db.setMeta(_kSalt, '');
    notifyListeners();
  }

  Future<void> setUseDevice(bool v) async {
    _useDevice = v;
    await db.setMeta(_kBio, v ? '1' : '0');
    notifyListeners();
  }

  // ---------------- fingerprint / phone lock ----------------

  /// Does the phone have a screen lock (needed for fingerprint / face too)?
  Future<bool> deviceCanUnlock() async {
    try {
      return await _channel.invokeMethod<bool>('canUnlock') ?? false;
    } catch (_) {
      return false;
    }
  }

  bool _asking = false;

  /// Shows Android's fingerprint / face / screen lock prompt. true = the owner.
  Future<bool> askDevice() async {
    if (_asking) return false;
    _asking = true;
    try {
      final r = await _channel.invokeMethod<String>('unlock', {
        'title': tr('হালাল হিসাব খুলুন', 'Unlock Halal Hisab'),
        'cancel': tr('বাতিল', 'Cancel'),
      });
      return r == 'ok';
    } catch (_) {
      return false;
    } finally {
      _asking = false;
    }
  }

  // ---------------- locking ----------------

  /// Locks at once (if the lock is on).
  void lockNow() {
    if (!_enabled || _locked) return;
    _locked = true;
    notifyListeners();
  }

  // ---------------- computer app: idle and Windows lock ----------------

  DateTime _lastActivity = DateTime.now();
  Timer? _idleTimer;

  /// A mouse move, click, scroll or key press in the app.
  void activity() => _lastActivity = DateTime.now();

  /// Computer app only: lock after [idleLockAfter] without use, and as soon as Windows
  /// itself is locked (Windows key + L, sleep, switching user). The window reports that
  /// with "sessionLocked" on the lock channel.
  void startDesktopAutoLock({Duration check = const Duration(seconds: 15)}) {
    _lastActivity = DateTime.now();
    _idleTimer?.cancel();
    _idleTimer = Timer.periodic(check, (_) => checkIdle());
    HardwareKeyboard.instance.addHandler(_onKey);
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'sessionLocked') lockNow();
      return null;
    });
  }

  bool _onKey(KeyEvent _) {
    activity();
    return false; // only noticed, never taken from the app
  }

  /// Locks if the app has not been used for [idleLockAfter].
  void checkIdle([DateTime? now]) {
    if (!_enabled || _locked) return;
    if ((now ?? DateTime.now()).difference(_lastActivity) >= idleLockAfter) lockNow();
  }

  @override
  void dispose() {
    _idleTimer?.cancel();
    HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  void unlock() {
    _locked = false;
    _lastActivity = DateTime.now();
    _wrong = 0;
    _waitUntil = null;
    db.setMeta(_kFail, '0');
    notifyListeners();
  }

  /// The app went to the background.
  void appHidden() {
    // The fingerprint prompt itself can hide the app for a moment: ignore that.
    if (_asking) return;
    _hiddenAt = DateTime.now();
  }

  /// The app came back: lock again if it was away long enough.
  void appShown() {
    final h = _hiddenAt;
    _hiddenAt = null;
    if (!_enabled || _locked || h == null) return;
    if (DateTime.now().difference(h) >= relockAfter) {
      _locked = true;
      notifyListeners();
    }
  }
}

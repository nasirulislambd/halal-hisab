/// Google sign-in for the web version (iPhone from the Home Screen, or any browser).
///
/// A web page cannot keep a long-lived Google sign-in the way the phone and computer apps
/// do, so this uses Google's flow for browser apps: the page goes to Google's sign-in page
/// and Google sends it straight back to the app's own address with a short-lived (1 hour)
/// access token in the part after "#". Only this site's address is allowed to receive it
/// (it is registered in the "Web application" OAuth client in Google Cloud).
///
/// A full page change is used instead of a pop-up window, because pop-ups do not work
/// well in an app opened from the iPhone Home Screen.
///
/// Once the user has said yes, a new token comes without any question: the page goes to
/// Google with `prompt=none` and comes back a moment later (Google remembers the sign-in
/// in this web app's own cookies). That happens only when Drive backup or sync is on and
/// the old token has run out, when the app opens or comes back to the front.
///
/// The scope is "drive.file", as in the other apps: only the files the app made itself.
library;

import 'dart:async';
import 'dart:js_interop';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:web/web.dart' as web;

import 'drive_client.dart';

class WebAuth {
  WebAuth._();

  /// From the "Web application" OAuth client in Google Cloud (given to the build by
  /// GitHub; see the README). A browser app's client id is not secret.
  static const clientId = String.fromEnvironment('GOOGLE_WEB_CLIENT_ID');
  static const scope = 'https://www.googleapis.com/auth/drive.file';

  static bool get configured => clientId.isNotEmpty;

  static const _kToken = 'hh_g_token',
      _kExpires = 'hh_g_expires',
      _kState = 'hh_g_state',
      _kHint = 'hh_g_hint',
      _kSignedIn = 'hh_g_signed_in',
      _kSilentAt = 'hh_g_silent_at',
      _kNeedsSignIn = 'hh_g_needs_sign_in',
          // Written by the small script in web/index.html before the app starts.
          _kAnswer =
          'hh_oauth_answer';

  static web.Storage get _ls => web.window.localStorage;

  /// After coming back from Google's page: what the user was doing ("sync_on",
  /// "backup_on"…), so that screen opens and carries on. Read once and set to null.
  static final resume = ValueNotifier<String?>(null);

  /// Why Google gave no permission on that visit (null = it did).
  static String? resumeError;

  /// Set by a screen just before it asks for a sign-in: what to carry on with after
  /// Google's page (see [resume]).
  static String? nextResume;

  /// The saved token, while it is still good for at least a minute.
  static String? get _token {
    final t = _ls.getItem(_kToken);
    final e = int.tryParse(_ls.getItem(_kExpires) ?? '');
    if (t == null || t.isEmpty || e == null) return null;
    if (DateTime.now().millisecondsSinceEpoch > e - 60 * 1000) return null;
    return t;
  }

  /// Reads Google's answer (if the app was just opened by Google's page). Call once
  /// before the app starts.
  static void takeRedirectResult() {
    final raw = web.window.sessionStorage.getItem(_kAnswer);
    if (raw == null) return;
    web.window.sessionStorage.removeItem(_kAnswer);
    final Map<String, String> q;
    try {
      q = Uri.splitQueryString(raw);
    } catch (_) {
      return;
    }
    final expected = _ls.getItem(_kState);
    _ls.removeItem(_kState);
    final state = q['state'];
    // Not an answer to our own request: ignore it.
    if (expected == null || state == null || state != expected) return;
    final parts = state.split('.');
    final action = parts.length > 1 && parts[1].isNotEmpty ? parts[1] : null;
    final silent = parts.length > 2 && parts[2] == '1';

    final token = q['access_token'];
    if (token != null && token.isNotEmpty) {
      final granted = (q['scope'] ?? '').split(' ');
      if (!granted.contains(scope)) {
        // Signed in, but the Drive box was not ticked.
        if (action != null) resumeError = 'no_drive';
        _ls.setItem(_kNeedsSignIn, '1');
      } else {
        final secs = int.tryParse(q['expires_in'] ?? '') ?? 3600;
        _ls.setItem(_kToken, token);
        _ls.setItem(_kExpires, '${DateTime.now().millisecondsSinceEpoch + secs * 1000}');
        _ls.setItem(_kSignedIn, '1');
        _ls.removeItem(_kNeedsSignIn);
        resumeError = null;
      }
    } else {
      // A quiet visit that needs the user now (signed out of Google, permission
      // withdrawn…): wait for a tap on "Sync now" / "Sign in" instead of trying again.
      if (silent) _ls.setItem(_kNeedsSignIn, '1');
      if (action != null) resumeError = q['error'] ?? 'error';
    }
    resume.value = action;
  }

  /// When Drive backup or sync is on and the token has run out: goes to Google for a new
  /// one without asking anything (the page comes back a moment later). At most once in
  /// ten minutes, and never when Google said last time that it needs the user.
  /// true = the page is leaving now.
  static bool refreshSilentlyIfNeeded() {
    if (!configured || _token != null) return false;
    if (_ls.getItem(_kSignedIn) != '1' || _ls.getItem(_kNeedsSignIn) == '1') return false;
    if (web.window.navigator.onLine == false) return false;
    final now = DateTime.now().millisecondsSinceEpoch;
    final last = int.tryParse(_ls.getItem(_kSilentAt) ?? '') ?? 0;
    if (now - last < 10 * 60 * 1000) return false;
    _ls.setItem(_kSilentAt, '$now');
    _go(silent: true, action: null);
    return true;
  }

  /// The account's e-mail, so Google can pick it without asking (several accounts).
  static void rememberAccount(String? email) {
    if (email != null && email.isNotEmpty) _ls.setItem(_kHint, email);
  }

  /// A token for Drive. Without one, [interactive] goes to Google's page (the app opens
  /// again afterwards and [resume] says what to carry on with); otherwise nothing is
  /// shown and the answer says whether the user is needed (needsConsent) or a quiet
  /// visit will do it later (later).
  static Future<DriveAuthResult> authorize({required bool interactive}) async {
    if (!configured) return DriveAuthResult(DriveAuthStatus.notConfigured);
    final t = _token;
    if (t != null) return DriveAuthResult(DriveAuthStatus.ok, token: t);
    if (!interactive) {
      final quiet = _ls.getItem(_kSignedIn) == '1' && _ls.getItem(_kNeedsSignIn) != '1';
      return DriveAuthResult(quiet ? DriveAuthStatus.later : DriveAuthStatus.needsConsent);
    }
    if (web.window.navigator.onLine == false) return DriveAuthResult(DriveAuthStatus.offline);
    final action = nextResume;
    nextResume = null;
    _go(silent: false, action: action);
    // The page is leaving for Google's; this never finishes.
    return Completer<DriveAuthResult>().future;
  }

  /// Forgets the sign-in and tells Google to forget the permission.
  static Future<void> signOut() async {
    final t = _ls.getItem(_kToken);
    for (final k in [_kToken, _kExpires, _kHint, _kSignedIn, _kSilentAt, _kNeedsSignIn, _kState]) {
      _ls.removeItem(k);
    }
    if (t == null || t.isEmpty) return;
    try {
      // "no-cors": the answer is not needed (and Google's page does not allow reading it).
      await web.window
          .fetch(
            'https://oauth2.googleapis.com/revoke?token=${Uri.encodeQueryComponent(t)}'.toJS,
            web.RequestInit(method: 'POST', mode: 'no-cors'),
          )
          .toDart;
    } catch (_) {
      // not important if it fails
    }
  }

  static String _random() {
    final r = Random.secure();
    return [for (var i = 0; i < 16; i++) r.nextInt(256).toRadixString(16).padLeft(2, '0')].join();
  }

  /// The address Google sends the answer to: the app's own start page.
  static String get redirectUri => '${web.window.location.origin}/';

  static void _go({required bool silent, String? action}) {
    // state = random (checked on return) . what to carry on with . quiet visit or not
    final state = '${_random()}.${action ?? ''}.${silent ? 1 : 0}';
    _ls.setItem(_kState, state);
    final hint = _ls.getItem(_kHint);
    final url = Uri.https('accounts.google.com', '/o/oauth2/v2/auth', {
      'client_id': clientId,
      'redirect_uri': redirectUri,
      'response_type': 'token',
      'scope': scope,
      'include_granted_scopes': 'true',
      'state': state,
      'login_hint': ?hint,
      // Quiet: never show anything (an error comes back instead). Otherwise let the user
      // choose the account the first time; later Google goes straight back if it can.
      if (silent) 'prompt': 'none' else if (hint == null) 'prompt': 'select_account',
    });
    web.window.location.assign(url.toString());
  }
}

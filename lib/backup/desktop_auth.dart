/// Google sign-in for the Windows app (Drive backup and sync).
///
/// Uses Google's flow for desktop apps: the app opens the normal Google sign-in page in
/// the computer's browser, and Google sends the answer back to a tiny one-time listener
/// on this computer (127.0.0.1, a random port, closed right after). PKCE and a random
/// "state" make sure only this app can use the answer.
///
/// The scope is "drive.file" (the app can only see the files it made itself), the same as
/// the phone app. Google lets every app of the same Google Cloud project see those files,
/// so the phone and the computer find the same backup folder and sync file.
///
/// The long-lived refresh token is kept in a file encrypted with Windows' own data
/// protection (DPAPI): only the same Windows user on the same computer can read it.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../platform/open_file.dart';
import 'drive_client.dart';

class DesktopAuth {
  DesktopAuth._();

  /// From the "Desktop app" OAuth client in Google Cloud (given to the build by GitHub;
  /// see the README). Google treats a desktop app's client secret as not secret.
  static const clientId = String.fromEnvironment('GOOGLE_DESKTOP_CLIENT_ID');
  static const clientSecret = String.fromEnvironment('GOOGLE_DESKTOP_CLIENT_SECRET');

  static const scope = 'https://www.googleapis.com/auth/drive.file';

  static bool get configured => clientId.isNotEmpty;

  static String? _access;
  static DateTime? _expires;
  static Completer<DriveAuthResult>? _pending;
  static HttpServer? _listener;

  /// True while the sign-in page is open in the browser and the app waits for it.
  static final waiting = ValueNotifier<bool>(false);

  /// Gets a fresh access token. With [interactive] false nothing is shown: without a
  /// saved sign-in the answer is needsConsent.
  static Future<DriveAuthResult> authorize({required bool interactive}) async {
    if (!configured) return DriveAuthResult(DriveAuthStatus.notConfigured);
    if (_access != null && _expires != null && DateTime.now().isBefore(_expires!)) {
      return DriveAuthResult(DriveAuthStatus.ok, token: _access);
    }
    final refresh = await TokenStore.read();
    if (refresh != null) {
      final r = await _tokenRequest({'grant_type': 'refresh_token', 'refresh_token': refresh});
      if (r.status == DriveAuthStatus.ok || r.status == DriveAuthStatus.offline) return r;
      // The sign-in was withdrawn or ran out: forget it and sign in again.
      await TokenStore.clear();
    }
    if (!interactive) return DriveAuthResult(DriveAuthStatus.needsConsent);
    if (_pending != null) return DriveAuthResult(DriveAuthStatus.busy);
    return _signInWithBrowser();
  }

  /// Stops waiting for the browser (the Cancel button).
  static void cancel() {
    final c = _pending;
    if (c != null && !c.isCompleted) c.complete(DriveAuthResult(DriveAuthStatus.canceled));
    _listener?.close(force: true);
  }

  /// Signs out: tells Google to forget the permission and deletes the saved sign-in.
  static Future<void> signOut() async {
    final refresh = await TokenStore.read();
    _access = null;
    _expires = null;
    await TokenStore.clear();
    if (refresh != null) await DriveAuth.revoke(refresh);
  }

  // ------------------------------------------------------------ browser sign-in

  static String _random(int bytes) {
    final r = Random.secure();
    return base64UrlEncode(List<int>.generate(bytes, (_) => r.nextInt(256))).replaceAll('=', '');
  }

  /// PKCE (RFC 7636) S256 challenge for [verifier].
  static String challengeFor(String verifier) =>
      base64UrlEncode(sha256.convert(ascii.encode(verifier)).bytes).replaceAll('=', '');

  static Uri authUrl({required String redirect, required String state, required String challenge}) =>
      Uri.https('accounts.google.com', '/o/oauth2/v2/auth', {
        'client_id': clientId,
        'redirect_uri': redirect,
        'response_type': 'code',
        'scope': scope,
        'state': state,
        'code_challenge': challenge,
        'code_challenge_method': 'S256',
        'access_type': 'offline',
        'prompt': 'consent select_account',
      });

  static Future<DriveAuthResult> _signInWithBrowser() async {
    final done = _pending = Completer<DriveAuthResult>();
    final verifier = _random(48);
    final state = _random(24);
    HttpServer? server;
    try {
      server = _listener = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final redirect = 'http://127.0.0.1:${server.port}';
      server.listen((req) async {
        final q = req.uri.queryParameters;
        if (req.uri.path != '/' || (!q.containsKey('code') && !q.containsKey('error'))) {
          req.response.statusCode = HttpStatus.notFound;
          await req.response.close();
          return;
        }
        final ok = q['state'] == state && q['code'] != null;
        req.response.headers.contentType = ContentType.html;
        req.response.headers.set('Cache-Control', 'no-store');
        req.response.write(_page(ok));
        await req.response.close();
        if (done.isCompleted) return;
        if (!ok) {
          done.complete(
            DriveAuthResult(
              q['error'] == 'access_denied' ? DriveAuthStatus.canceled : DriveAuthStatus.error,
              message: q['error'],
            ),
          );
          return;
        }
        done.complete(
          await _tokenRequest({
            'grant_type': 'authorization_code',
            'code': q['code']!,
            'code_verifier': verifier,
            'redirect_uri': redirect,
          }),
        );
      });
      final url = authUrl(redirect: redirect, state: state, challenge: challengeFor(verifier));
      if (!await _openBrowser(url.toString())) {
        return DriveAuthResult(DriveAuthStatus.error, message: 'Could not open the browser');
      }
      waiting.value = true;
      return await done.future.timeout(
        const Duration(minutes: 5),
        onTimeout: () => DriveAuthResult(DriveAuthStatus.canceled),
      );
    } on SocketException catch (e) {
      return DriveAuthResult(DriveAuthStatus.error, message: e.message);
    } finally {
      waiting.value = false;
      _pending = null;
      _listener = null;
      await server?.close(force: true);
    }
  }

  static Future<bool> _openBrowser(String url) async {
    try {
      final r = Platform.isWindows
          ? await Process.run(windowsTool('rundll32.exe'), ['url.dll,FileProtocolHandler', url])
          : await Process.run(Platform.isMacOS ? 'open' : 'xdg-open', [url]);
      return r.exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  static String _page(bool ok) {
    final title = ok ? 'Signed in' : 'Not signed in';
    final text = ok
        ? 'Halal Hisab is connected to Google Drive. You can close this tab and go back to the app.'
        : 'Google did not give the permission. Close this tab and try again in Halal Hisab.';
    return '<!doctype html><html><head><meta charset="utf-8"><title>Halal Hisab - $title</title>'
        '<style>body{font-family:Segoe UI,system-ui,sans-serif;background:#F3F8F5;color:#0B2A20;'
        'display:flex;align-items:center;justify-content:center;height:100vh;margin:0}'
        '.c{background:#fff;border-radius:24px;padding:36px 40px;max-width:420px;'
        'box-shadow:0 8px 30px rgba(5,61,46,.12);text-align:center}'
        'h1{color:#107552;font-size:24px;margin:0 0 12px}p{line-height:1.5;margin:0}</style></head>'
        '<body><div class="c"><h1>$title</h1><p>$text</p></div></body></html>';
  }

  static Future<DriveAuthResult> _tokenRequest(Map<String, String> fields) async {
    final c = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      final req = await c.postUrl(Uri.parse('https://oauth2.googleapis.com/token'));
      req.headers.contentType = ContentType('application', 'x-www-form-urlencoded');
      req.write(Uri(queryParameters: {...fields, 'client_id': clientId, 'client_secret': clientSecret}).query);
      final res = await req.close().timeout(const Duration(seconds: 30));
      final body = await utf8.decodeStream(res);
      Map<String, dynamic> j = const {};
      try {
        j = jsonDecode(body) as Map<String, dynamic>;
      } catch (_) {}
      if (res.statusCode != 200 || j['access_token'] is! String) {
        final err = j['error'] as String?;
        return DriveAuthResult(
          err == 'invalid_client' || err == 'unauthorized_client'
              ? DriveAuthStatus.notConfigured
              : err == 'invalid_grant'
              ? DriveAuthStatus.needsConsent
              : DriveAuthStatus.error,
          message: (j['error_description'] as String?) ?? err ?? 'HTTP ${res.statusCode}',
        );
      }
      // Must allow Drive (the user can untick it on Google's page).
      final granted = ((j['scope'] as String?) ?? scope).split(' ');
      if (!granted.contains(scope)) {
        return DriveAuthResult(DriveAuthStatus.needsConsent, message: 'Google Drive access was not allowed');
      }
      _access = j['access_token'] as String;
      final secs = (j['expires_in'] as num?)?.toInt() ?? 3600;
      _expires = DateTime.now().add(Duration(seconds: max(60, secs - 120)));
      final refresh = j['refresh_token'] as String?;
      if (refresh != null) await TokenStore.write(refresh);
      return DriveAuthResult(DriveAuthStatus.ok, token: _access);
    } on SocketException catch (e) {
      return DriveAuthResult(DriveAuthStatus.offline, message: e.message);
    } on HandshakeException catch (e) {
      return DriveAuthResult(DriveAuthStatus.offline, message: e.message);
    } on TimeoutException {
      return DriveAuthResult(DriveAuthStatus.offline, message: 'Timed out');
    } catch (e) {
      return DriveAuthResult(DriveAuthStatus.error, message: '$e');
    } finally {
      c.close(force: true);
    }
  }
}

/// Keeps the refresh token in the app's own folder, encrypted for this Windows user.
class TokenStore {
  static Future<File> _file() async =>
      File(p.join((await getApplicationSupportDirectory()).path, 'google_sign_in.bin'));

  static Future<String?> read() async {
    try {
      final f = await _file();
      if (!await f.exists()) return null;
      final bytes = await f.readAsBytes();
      final plain = Platform.isWindows ? Dpapi.unprotect(bytes) : bytes;
      return plain == null ? null : utf8.decode(plain);
    } catch (_) {
      return null;
    }
  }

  static Future<void> write(String token) async {
    final f = await _file();
    await f.parent.create(recursive: true);
    final plain = Uint8List.fromList(utf8.encode(token));
    final data = Platform.isWindows ? Dpapi.protect(plain) : plain;
    if (data == null) return; // never keep it unencrypted on Windows
    await f.writeAsBytes(data, flush: true);
  }

  static Future<void> clear() async {
    try {
      final f = await _file();
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }
}

// ------------------------------------------------------------ Windows DPAPI

final class _Blob extends Struct {
  @Uint32()
  external int cbData;
  external Pointer<Uint8> pbData;
}

typedef _CryptNative =
    Int32 Function(Pointer<_Blob>, Pointer<Void>, Pointer<_Blob>, Pointer<Void>, Pointer<Void>, Uint32, Pointer<_Blob>);
typedef _CryptDart =
    int Function(Pointer<_Blob>, Pointer<Void>, Pointer<_Blob>, Pointer<Void>, Pointer<Void>, int, Pointer<_Blob>);

/// CryptProtectData / CryptUnprotectData: encryption tied to the Windows user account.
class Dpapi {
  static const _uiForbidden = 0x1;
  static final _crypt32 = DynamicLibrary.open('crypt32.dll');
  static final _kernel32 = DynamicLibrary.open('kernel32.dll');
  static final _protect = _crypt32.lookupFunction<_CryptNative, _CryptDart>('CryptProtectData');
  static final _unprotect = _crypt32.lookupFunction<_CryptNative, _CryptDart>('CryptUnprotectData');
  static final _localFree = _kernel32
      .lookupFunction<Pointer<Void> Function(Pointer<Void>), Pointer<Void> Function(Pointer<Void>)>('LocalFree');

  /// Extra input that has to match when decrypting (not secret, just app-specific).
  static final _entropy = utf8.encode('halal-hisab-google-sign-in');

  static Uint8List? protect(Uint8List data) => _run(_protect, data);
  static Uint8List? unprotect(Uint8List data) => _run(_unprotect, data);

  static Uint8List? _run(_CryptDart fn, Uint8List data) {
    final inBlob = calloc<_Blob>();
    final entBlob = calloc<_Blob>();
    final outBlob = calloc<_Blob>();
    final inBuf = calloc<Uint8>(max(1, data.length));
    final entBuf = calloc<Uint8>(_entropy.length);
    try {
      inBuf.asTypedList(data.length).setAll(0, data);
      entBuf.asTypedList(_entropy.length).setAll(0, _entropy);
      inBlob.ref
        ..cbData = data.length
        ..pbData = inBuf;
      entBlob.ref
        ..cbData = _entropy.length
        ..pbData = entBuf;
      final ok = fn(inBlob, nullptr, entBlob, nullptr, nullptr, _uiForbidden, outBlob);
      if (ok == 0 || outBlob.ref.pbData == nullptr) return null;
      final out = Uint8List.fromList(outBlob.ref.pbData.asTypedList(outBlob.ref.cbData));
      _localFree(outBlob.ref.pbData.cast());
      return out;
    } finally {
      calloc
        ..free(inBlob)
        ..free(entBlob)
        ..free(outBlob)
        ..free(inBuf)
        ..free(entBuf);
    }
  }
}

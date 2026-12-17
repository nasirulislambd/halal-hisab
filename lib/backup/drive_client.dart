/// Minimal Google Drive REST client for backups (no extra packages).
///
/// The access token comes from Android (Google Identity Services, see
/// MainActivity.kt), from [DesktopAuth] in the computer app, or from [WebAuth] in the
/// web version, and only has the "drive.file" scope: the app can see and change only
/// the files it created itself, nothing else in the user's Drive.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/services.dart';

import '../platform/platform.dart';
import 'desktop_auth_any.dart';
import 'drive_http.dart';
import 'web_auth.dart';

class DriveFile {
  DriveFile({required this.id, required this.name, required this.size, required this.created, this.version});
  final String id;
  final String name;
  final int size;
  final DateTime? created;

  /// Goes up with every change of the file.
  final String? version;
}

class DriveException implements Exception {
  DriveException(this.status, this.message);

  /// HTTP status, or 0 for network problems
  final int status;
  final String message;
  bool get unauthorized => status == 401;
  @override
  String toString() => 'Drive $status: $message';
}

/// later: web version only, the 1-hour token ran out and a quiet new one comes the next
/// time the app opens or comes back (not an error; changes wait until then).
enum DriveAuthStatus { ok, needsConsent, notConfigured, canceled, offline, busy, error, unsupported, later }

class DriveAuthResult {
  DriveAuthResult(this.status, {this.token, this.message});
  final DriveAuthStatus status;
  final String? token;
  final String? message;
}

/// Gets an access token from Android (in the Windows app from [DesktopAuth], in the web
/// version from [WebAuth]).
class DriveAuth {
  static const _channel = MethodChannel('halal_hisab/google_drive');

  /// interactive=false never shows anything; it returns needsConsent instead.
  static Future<DriveAuthResult> authorize({required bool interactive}) async {
    if (isWeb) return WebAuth.authorize(interactive: interactive);
    if (isDesktop) return DesktopAuth.authorize(interactive: interactive);
    try {
      final r = await _channel.invokeMapMethod<String, Object?>('authorize', {'interactive': interactive});
      final status = switch (r?['status']) {
        'ok' => DriveAuthStatus.ok,
        'needs_consent' => DriveAuthStatus.needsConsent,
        'not_configured' => DriveAuthStatus.notConfigured,
        'canceled' => DriveAuthStatus.canceled,
        'offline' => DriveAuthStatus.offline,
        'busy' => DriveAuthStatus.busy,
        _ => DriveAuthStatus.error,
      };
      return DriveAuthResult(status, token: r?['token'] as String?, message: r?['message'] as String?);
    } on MissingPluginException {
      return DriveAuthResult(DriveAuthStatus.unsupported);
    } on PlatformException catch (e) {
      return DriveAuthResult(DriveAuthStatus.error, message: e.message);
    }
  }

  /// Turns off the Google permission when neither backup nor sync uses it any more.
  static Future<void> signOut() async {
    if (isWeb) return WebAuth.signOut();
    if (isDesktop) return DesktopAuth.signOut();
    final auth = await authorize(interactive: false);
    if (auth.token != null) await revoke(auth.token!);
  }

  /// Tells Google to forget the permission.
  static Future<void> revoke(String token) async {
    final c = DriveHttp();
    try {
      await c.send(
        'POST',
        Uri.parse('https://oauth2.googleapis.com/revoke'),
        {'content-type': 'application/x-www-form-urlencoded'},
        utf8.encode('token=${Uri.encodeQueryComponent(token)}'),
      );
    } catch (_) {
      // not important if it fails
    } finally {
      c.close();
    }
  }
}

class DriveClient {
  DriveClient(this.token, {Uri? apiBase, Uri? uploadBase})
    : _api = apiBase ?? Uri.parse('https://www.googleapis.com/drive/v3/'),
      _upload = uploadBase ?? Uri.parse('https://www.googleapis.com/upload/drive/v3/'),
      _http = DriveHttp();

  final String token;
  final Uri _api;
  final Uri _upload;
  final DriveHttp _http;

  static const folderName = 'Halal Hisab Backup';

  /// The one file that phone and computer share for sync (in the same folder).
  static const syncFileName = 'halal_hisab_sync.json';
  static const _folderMime = 'application/vnd.google-apps.folder';

  void close() => _http.close();

  Future<(int, Uint8List)> _send(String method, Uri url, {List<int>? body, String? contentType}) async {
    try {
      final (status, bytes) = await _http.send(method, url, {
        'authorization': 'Bearer $token',
        'content-type': ?contentType,
      }, body);
      if (status >= 300) {
        var msg = utf8.decode(bytes, allowMalformed: true);
        try {
          msg = (jsonDecode(msg)['error']['message'] as String?) ?? msg;
        } catch (_) {}
        throw DriveException(status, msg);
      }
      return (status, bytes);
    } on DriveException {
      rethrow;
    } catch (e) {
      // No connection, a timeout, a cut-off answer…
      throw DriveException(0, '$e');
    }
  }

  Future<Map<String, dynamic>> _json(String method, Uri url, {Object? body}) async {
    final (_, bytes) = await _send(
      method,
      url,
      body: body == null ? null : utf8.encode(jsonEncode(body)),
      contentType: body == null ? null : 'application/json; charset=UTF-8',
    );
    if (bytes.isEmpty) return {};
    return jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
  }

  /// The signed-in account's e-mail (shown on the backup screen).
  Future<String?> userEmail() async {
    try {
      final j = await _json('GET', _api.resolve('about?fields=user(emailAddress)'));
      return (j['user'] as Map?)?['emailAddress'] as String?;
    } on DriveException catch (e) {
      if (e.unauthorized) rethrow;
      return null;
    }
  }

  /// Finds the backup folder this app created, or creates it.
  Future<String> ensureFolder({String? knownId}) async {
    if (knownId != null) {
      try {
        final j = await _json('GET', _api.resolve('files/$knownId?fields=id,trashed'));
        if (j['trashed'] != true) return knownId;
      } on DriveException catch (e) {
        if (e.status != 404) rethrow;
      }
    }
    final q = "mimeType='$_folderMime' and name='$folderName' and trashed=false";
    final j = await _json(
      'GET',
      _api.resolve('files').replace(queryParameters: {'q': q, 'fields': 'files(id,name)', 'spaces': 'drive'}),
    );
    final files = (j['files'] as List?) ?? const [];
    if (files.isNotEmpty) return files.first['id'] as String;
    final created = await _json(
      'POST',
      _api.resolve('files?fields=id'),
      body: {'name': folderName, 'mimeType': _folderMime},
    );
    return created['id'] as String;
  }

  Future<DriveFile> upload(String folderId, String name, List<int> content) async {
    final boundary = 'hh-boundary-${DateTime.now().microsecondsSinceEpoch}';
    final meta = jsonEncode({
      'name': name,
      'parents': [folderId],
      'mimeType': 'application/json',
    });
    final body = BytesBuilder(copy: false)
      ..add(utf8.encode('--$boundary\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n$meta\r\n'))
      ..add(utf8.encode('--$boundary\r\nContent-Type: application/json\r\n\r\n'))
      ..add(content)
      ..add(utf8.encode('\r\n--$boundary--\r\n'));
    final (_, bytes) = await _send(
      'POST',
      _upload
          .resolve('files')
          .replace(queryParameters: {'uploadType': 'multipart', 'fields': 'id,name,size,createdTime,version'}),
      body: body.takeBytes(),
      contentType: 'multipart/related; boundary=$boundary',
    );
    return _file(jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>);
  }

  /// Backups in the folder, newest first.
  Future<List<DriveFile>> list(String folderId) async {
    final out = <DriveFile>[];
    String? page;
    do {
      final j = await _json(
        'GET',
        _api
            .resolve('files')
            .replace(
              queryParameters: {
                'q': "'$folderId' in parents and trashed=false",
                'orderBy': 'createdTime desc',
                'fields': 'nextPageToken,files(id,name,size,createdTime)',
                'pageSize': '100',
                'pageToken': ?page,
              },
            ),
      );
      for (final f in (j['files'] as List?) ?? const []) {
        out.add(_file(f as Map<String, dynamic>));
      }
      page = j['nextPageToken'] as String?;
    } while (page != null && out.length < 1000);
    return out;
  }

  /// Files this app made with the given name (anywhere in its Drive files), oldest first.
  Future<List<DriveFile>> findByName(String name) async {
    final j = await _json(
      'GET',
      _api
          .resolve('files')
          .replace(
            queryParameters: {
              'q': "name='${name.replaceAll("'", r"\'")}' and trashed=false",
              'orderBy': 'createdTime',
              'fields': 'files(id,name,size,createdTime,version)',
              'pageSize': '20',
              'spaces': 'drive',
            },
          ),
    );
    return [for (final f in (j['files'] as List?) ?? const []) _file(f as Map<String, dynamic>)];
  }

  /// The file's version number (goes up with every change), or null if it was deleted.
  Future<String?> version(String fileId) async {
    try {
      final j = await _json('GET', _api.resolve('files/$fileId?fields=version,trashed'));
      if (j['trashed'] == true) return null;
      return '${j['version']}';
    } on DriveException catch (e) {
      if (e.status == 404) return null;
      rethrow;
    }
  }

  /// Replaces a file's content. Returns the new version number.
  Future<String> replaceContent(String fileId, List<int> content) async {
    final (_, bytes) = await _send(
      'PATCH',
      _upload.resolve('files/$fileId').replace(queryParameters: {'uploadType': 'media', 'fields': 'id,version'}),
      body: content,
      contentType: 'application/json',
    );
    return '${(jsonDecode(utf8.decode(bytes)) as Map)['version']}';
  }

  Future<Uint8List> download(String fileId) async {
    final (_, bytes) = await _send('GET', _api.resolve('files/$fileId?alt=media'));
    return bytes;
  }

  Future<void> delete(String fileId) async {
    await _send('DELETE', _api.resolve('files/$fileId'));
  }

  static DriveFile _file(Map<String, dynamic> j) => DriveFile(
    id: j['id'] as String,
    name: (j['name'] as String?) ?? '',
    size: int.tryParse('${j['size'] ?? 0}') ?? 0,
    created: DateTime.tryParse((j['createdTime'] as String?) ?? '')?.toLocal(),
    version: j['version'] == null ? null : '${j['version']}',
  );
}

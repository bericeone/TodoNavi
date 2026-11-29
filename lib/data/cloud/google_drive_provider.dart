import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import 'cloud_storage_provider.dart';
import 'google_drive_auth.dart';

class GoogleDriveProvider implements CloudStorageProvider {
  GoogleDriveProvider(this.auth, this.client);
  final GoogleDriveAuth auth;
  final http.Client client;
  static const maxBytes = 128 * 1024 * 1024;
  static const _fields =
      'id,name,size,createdTime,md5Checksum,appProperties,spaces';
  @override
  CloudAccount? get account => auth.account;

  Future<http.StreamedResponse> _send(http.Request Function() request) async {
    for (var attempt = 0; attempt < 2; attempt++) {
      final current = request();
      current.followRedirects = false;
      current.headers['Authorization'] =
          'Bearer ${await auth.accessToken(forceRefresh: attempt == 1)}';
      final response = await client
          .send(current)
          .timeout(const Duration(seconds: 60));
      if (response.statusCode != 401 || attempt == 1) return response;
      await response.stream.drain<void>();
    }
    throw const CloudFailure('Google session expired. Reconnect.', 'Google 会话已过期，请重新连接。');
  }

  Future<http.Response> _request(
    String method,
    Uri uri, {
    Map<String, String>? headers,
    List<int>? body,
    Set<int> accepted = const {200},
  }) async {
    final stream = await _send(() {
      final request = http.Request(method, uri);
      if (headers != null) request.headers.addAll(headers);
      if (body != null) request.bodyBytes = body;
      return request;
    });
    final response = await http.Response.fromStream(stream)
        .timeout(const Duration(seconds: 60));
    if (!accepted.contains(response.statusCode)) _fail(response.statusCode);
    return response;
  }

  Never _fail(int status) => throw (switch (status) {
    401 => const CloudFailure(
      'Google session expired or was revoked. Reconnect Google Drive.',
      'Google 会话已过期或已撤销，请重新连接 Google Drive。',
    ),
    403 => const CloudFailure(
      'Google Drive denied access. Check backup permission and storage quota.',
      'Google Drive 拒绝访问，请检查备份权限和存储配额。',
    ),
    404 => const CloudFailure(
      'This cloud backup is no longer available.',
      '此云备份已不可用。',
    ),
    429 => const CloudFailure(
      'Google Drive is busy. Try again later.',
      'Google Drive 正忙，请稍后重试。',
    ),
    >= 500 => const CloudFailure(
      'Google Drive is temporarily unavailable. Try again later.',
      'Google Drive 暂时不可用，请稍后重试。',
    ),
    _ => CloudFailure(
      'Google Drive request failed (HTTP $status).',
      'Google Drive 请求失败（HTTP $status）。',
    ),
  });

  void _checkAccount(String id) {
    if (account?.id != id) {
      throw const CloudFailure(
        'Google account changed. Reload the backup list.',
        'Google 账号已更改，请重新加载备份列表。',
      );
    }
  }

  CloudObject _object(Map<String, dynamic> data, String accountId) {
    final properties =
        (data['appProperties'] as Map?)?.cast<String, String>() ?? {};
    final bytes = int.tryParse('${data['size']}') ?? -1;
    if (data['id'] is! String ||
        data['name'] is! String ||
        bytes < 1 ||
        bytes > maxBytes ||
        properties['application'] != 'todorbit' ||
        !(data['spaces'] as List? ?? []).contains('appDataFolder') ||
        data['md5Checksum'] is! String) {
      throw const CloudFailure(
        'Invalid or unsupported Google Drive backup metadata.',
        'Google Drive 备份元数据无效或不受支持。',
      );
    }
    return CloudObject(
      id: data['id'] as String,
      accountId: accountId,
      name: data['name'] as String,
      bytes: bytes,
      createdAt: DateTime.parse(data['createdTime'] as String).toUtc(),
      properties: properties,
      md5: data['md5Checksum'] as String,
    );
  }

  @override
  Future<List<CloudObject>> list() async {
    final accountId = account?.id;
    if (accountId == null) {
      throw const CloudFailure('Connect Google Drive first.', '请先连接 Google Drive。');
    }
    final result = <CloudObject>[];
    String? page;
    final seen = <String>{};
    do {
      final response = await _request(
        'GET',
        Uri.https('www.googleapis.com', '/drive/v3/files', {
          'spaces': 'appDataFolder',
          'q': "trashed = false and appProperties has { key='application' and value='todorbit' }",
          'fields': 'nextPageToken,files($_fields)',
          'pageSize': '100',
          'orderBy': 'createdTime desc',
          'pageToken': ?page,
        }),
      );
      _checkAccount(accountId);
      final data = jsonDecode(response.body) as Map;
      for (final item in data['files'] as List) {
        result.add(_object((item as Map).cast<String, dynamic>(), accountId));
      }
      page = data['nextPageToken'] as String?;
      if (page != null && !seen.add(page)) {
        throw const CloudFailure('Google Drive returned a repeated page.', 'Google Drive 返回了重复的列表页。');
      }
    } while (page != null);
    return result;
  }

  Future<CloudObject> _inspect(String id, String accountId) async {
    _checkAccount(accountId);
    final response = await _request(
      'GET',
      Uri.https(
        'www.googleapis.com',
        '/drive/v3/files/${Uri.encodeComponent(id)}',
        {'fields': _fields},
      ),
    );
    _checkAccount(accountId);
    return _object(
      (jsonDecode(response.body) as Map).cast<String, dynamic>(),
      accountId,
    );
  }

  @override
  Future<CloudObject> upload(
    Uint8List bytes,
    Map<String, String> properties,
    CloudProgress progress,
  ) async {
    final accountId = account?.id;
    if (accountId == null) {
      throw const CloudFailure('Connect Google Drive first.', '请先连接 Google Drive。');
    }
    if (bytes.isEmpty || bytes.length > maxBytes) {
      throw const CloudFailure('Backup exceeds the 128 MiB cloud limit.', '备份超过 128 MiB 的云端大小限制。');
    }
    final name =
        'todonavi-${properties['kind']}-${properties['backupId']}.tdbackup';
    final start = await _request(
      'POST',
      Uri.https('www.googleapis.com', '/upload/drive/v3/files', {
        'uploadType': 'resumable',
        'fields': 'id',
      }),
      headers: {
        'Content-Type': 'application/json; charset=UTF-8',
        'X-Upload-Content-Type': 'application/octet-stream',
        'X-Upload-Content-Length': '${bytes.length}',
      },
      body: utf8.encode(
        jsonEncode({
          'name': name,
          'parents': ['appDataFolder'],
          'appProperties': {...properties, 'application': 'todorbit'},
        }),
      ),
    );
    final location = Uri.tryParse(start.headers['location'] ?? '');
    if (location == null ||
        location.scheme != 'https' ||
        location.host != 'www.googleapis.com' ||
        !location.path.startsWith('/upload/drive/v3/files') ||
        location.userInfo.isNotEmpty ||
        (location.hasPort && location.port != 443)) {
      throw const CloudFailure(
        'Google Drive returned an invalid upload session.',
        'Google Drive 返回了无效的上传会话。',
      );
    }
    const chunkSize = 1024 * 1024;
    String? id;
    for (var offset = 0; offset < bytes.length; offset += chunkSize) {
      _checkAccount(accountId);
      final end = (offset + chunkSize).clamp(0, bytes.length);
      final response = await _request(
        'PUT',
        location,
        headers: {
          'Content-Type': 'application/octet-stream',
          'Content-Range': 'bytes $offset-${end - 1}/${bytes.length}',
        },
        body: bytes.sublist(offset, end),
        accepted: const {200, 201, 308},
      );
      if (end < bytes.length) {
        if (response.statusCode != 308 ||
            response.headers['range'] != 'bytes=0-${end - 1}') {
          throw const CloudFailure(
            'Google Drive did not confirm the uploaded chunk. Retry the backup.',
            'Google Drive 未确认收到上传的分段，请重试备份。',
          );
        }
      } else {
        if (response.statusCode == 308) {
          throw const CloudFailure('Google Drive did not complete the upload.', 'Google Drive 未完成上传。');
        }
        id = (jsonDecode(response.body) as Map)['id'] as String?;
      }
      progress('Uploading encrypted backup', end, bytes.length);
    }
    if (id == null) {
      throw const CloudFailure('Google Drive did not confirm the backup.', 'Google Drive 未确认备份。');
    }
    progress('Verifying stored backup', bytes.length, bytes.length);
    final stored = await _inspect(id, accountId);
    if (stored.bytes != bytes.length ||
        stored.md5 != md5.convert(bytes).toString() ||
        stored.properties['backupId'] != properties['backupId']) {
      throw const CloudFailure(
        'Stored backup verification failed. Existing snapshots are unchanged.',
        '已存储的备份校验失败，现有快照未受影响。',
      );
    }
    // Read back and SHA-256 check before reporting success, even where Drive
    // does not expose a SHA-256 checksum for a binary object.
    final downloaded = await download(
      stored,
      (stage, done, total) => progress('Verifying remote content', done, total),
    );
    if (sha256.convert(downloaded) != sha256.convert(bytes)) {
      throw const CloudFailure(
        'Stored backup content did not match the upload.',
        '已存储的备份内容与上传内容不一致。',
      );
    }
    await _request(
      'PATCH',
      Uri.https(
        'www.googleapis.com',
        '/drive/v3/files/${Uri.encodeComponent(id)}',
      ),
      headers: {'Content-Type': 'application/json'},
      body: utf8.encode(
        jsonEncode({
          'appProperties': {...stored.properties, 'verified': 'true'},
        }),
      ),
    );
    final verified = await _inspect(id, accountId);
    if (verified.properties['verified'] != 'true' ||
        verified.md5 != stored.md5 ||
        verified.bytes != stored.bytes) {
      throw const CloudFailure(
        'Google Drive could not confirm the verified backup metadata.',
        'Google Drive 无法确认已校验备份的元数据。',
      );
    }
    return verified;
  }

  @override
  Future<Uint8List> download(CloudObject object, CloudProgress progress) async {
    _checkAccount(object.accountId);
    final checked = await _inspect(object.id, object.accountId);
    if (checked.bytes != object.bytes ||
        checked.md5 != object.md5 ||
        checked.properties['backupId'] != object.properties['backupId']) {
      throw const CloudFailure('Cloud backup changed. Reload the list.', '云备份已更改，请重新加载列表。');
    }
    final response = await _send(
      () => http.Request(
        'GET',
        Uri.https(
          'www.googleapis.com',
          '/drive/v3/files/${Uri.encodeComponent(object.id)}',
          {'alt': 'media'},
        ),
      ),
    );
    if (response.statusCode != 200) {
      await response.stream.drain<void>();
      _fail(response.statusCode);
    }
    final builder = BytesBuilder(copy: false);
    await for (final chunk in response.stream.timeout(
      const Duration(seconds: 60),
    )) {
      _checkAccount(object.accountId);
      builder.add(chunk);
      if (builder.length > object.bytes || builder.length > maxBytes) {
        throw const CloudFailure('Cloud backup exceeded its declared size.', '云备份超出了清单中声明的大小。');
      }
      progress('Downloading encrypted backup', builder.length, object.bytes);
    }
    final bytes = builder.takeBytes();
    if (bytes.length != object.bytes ||
        md5.convert(bytes).toString() != object.md5) {
      throw const CloudFailure(
        'Cloud backup download is incomplete or corrupted.',
        '下载的云备份不完整或已损坏。',
      );
    }
    return bytes;
  }

  @override
  Future<void> delete(CloudObject object) async {
    _checkAccount(object.accountId);
    await _inspect(object.id, object.accountId);
    await _request(
      'DELETE',
      Uri.https(
        'www.googleapis.com',
        '/drive/v3/files/${Uri.encodeComponent(object.id)}',
      ),
      accepted: const {204},
    );
  }
}

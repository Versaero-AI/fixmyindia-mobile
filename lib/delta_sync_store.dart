import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';

/// Account-scoped, bounded local replica for the server delta feed.
/// A page and its resume cursor are persisted in the same atomic replacement.
class DeltaSyncStore {
  DeltaSyncStore({required this.scope, Directory? directory})
    : _directory = directory;

  final String scope;
  final Directory? _directory;
  static const int maxBytes = 4 * 1024 * 1024;
  static const int maxRowsPerResource = 500;
  static const _storage = FlutterSecureStorage();
  static const _tokenKey = 'fixmyindia_access_token';

  static int _hash(String value) {
    var hash = 0x811c9dc5;
    for (final unit in value.codeUnits) {
      hash = ((hash ^ unit) * 0x01000193) & 0xffffffff;
    }
    return hash;
  }

  static Future<DeltaSyncStore?> forCurrentAccount() async {
    final token = await _storage.read(key: _tokenKey);
    if (token == null || token.isEmpty) return null;
    return DeltaSyncStore(scope: _hash(token).toRadixString(16));
  }

  Future<File> _file() async {
    final root = _directory ?? await getApplicationSupportDirectory();
    final folder = Directory('${root.path}/delta-sync');
    await folder.create(recursive: true);
    return File('${folder.path}/account-$scope.json');
  }

  Future<Map<String, dynamic>> _read() async {
    try {
      final file = await _file();
      if (!await file.exists() || await file.length() > maxBytes) {
        return {'version': 1, 'resources': <String, dynamic>{}, 'cursor': null};
      }
      final value = jsonDecode(await file.readAsString());
      if (value is! Map ||
          value['version'] != 1 ||
          value['resources'] is! Map) {
        return {'version': 1, 'resources': <String, dynamic>{}, 'cursor': null};
      }
      return Map<String, dynamic>.from(value);
    } catch (_) {
      return {'version': 1, 'resources': <String, dynamic>{}, 'cursor': null};
    }
  }

  Future<String?> readCursor() async {
    final value = await _read();
    return value['cursor'] is String ? value['cursor'] as String : null;
  }

  Future<void> commitPage(Map<String, dynamic> page, String cursor) async {
    if (cursor.isEmpty) throw ArgumentError.value(cursor, 'cursor');
    final state = await _read();
    final resources = Map<String, dynamic>.from(state['resources'] as Map);
    for (final key in const ['posts', 'comments', 'notifications']) {
      final incoming = page[key];
      if (incoming is! List) throw FormatException('Invalid $key delta list');
      final rows = <String, Map<String, dynamic>>{};
      final previous = resources[key];
      if (previous is List) {
        for (final row in previous.whereType<Map>()) {
          if (row['id'] is String)
            rows[row['id'] as String] = Map<String, dynamic>.from(row);
        }
      }
      for (final row in incoming.whereType<Map>()) {
        if (row['id'] is! String) continue;
        final id = row['id'] as String;
        if (row['deleted'] == true || row['status'] == 'removed') {
          rows.remove(id);
        } else {
          rows[id] = Map<String, dynamic>.from(row);
        }
      }
      final merged = rows.values.toList()
        ..sort(
          (a, b) => (b['updatedAt'] ?? b['createdAt'] ?? '')
              .toString()
              .compareTo((a['updatedAt'] ?? a['createdAt'] ?? '').toString()),
        );
      resources[key] = merged.take(maxRowsPerResource).toList();
    }
    final profile = page['profile'];
    if (profile != null && profile is Map)
      resources['profile'] = Map<String, dynamic>.from(profile);
    final next = {'version': 1, 'resources': resources, 'cursor': cursor};
    final encoded = jsonEncode(next);
    if (utf8.encode(encoded).length > maxBytes) {
      throw const FileSystemException('Delta cache reached its storage limit.');
    }
    final file = await _file();
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(encoded, flush: true);
    // Rename replaces atomically on the app's local filesystem.
    await temp.rename(file.path);
  }

  Future<List<Map<String, dynamic>>> readRows(String resource) async {
    if (!const ['posts', 'comments', 'notifications'].contains(resource)) {
      throw ArgumentError.value(resource, 'resource');
    }
    final state = await _read();
    final rows = (state['resources'] as Map)[resource];
    return rows is List
        ? rows
              .whereType<Map>()
              .map((row) => Map<String, dynamic>.from(row))
              .toList()
        : <Map<String, dynamic>>[];
  }

  Future<List<Map<String, dynamic>>> readCommentsForPost(String postId) async {
    if (postId.isEmpty) throw ArgumentError.value(postId, 'postId');
    final rows = await readRows('comments');
    final matching = rows
        .where((row) => row['postId'] == postId && row['status'] != 'removed')
        .toList();
    matching.sort(
      (a, b) => (a['createdAt'] ?? '').toString().compareTo(
        (b['createdAt'] ?? '').toString(),
      ),
    );
    return matching;
  }

  Future<Map<String, dynamic>?> readProfile() async {
    final state = await _read();
    final profile = (state['resources'] as Map)['profile'];
    return profile is Map ? Map<String, dynamic>.from(profile) : null;
  }

  Future<void> clear() async {
    final file = await _file();
    if (await file.exists()) await file.delete();
    final temp = File('${file.path}.tmp');
    if (await temp.exists()) await temp.delete();
  }
}

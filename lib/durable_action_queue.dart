import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Small durable outbox for retry-safe user mutations only.
/// Records must carry a server-enforced idempotency key and the exact payload.
class DurableActionQueue {
  DurableActionQueue({this.directory});

  final Directory? directory;
  static const int maxRecords = 100;
  static const int maxBytes = 256 * 1024;

  Future<File> _file() async {
    final root = directory ?? await getApplicationSupportDirectory();
    final actionsDirectory = Directory('${root.path}/pending-actions');
    await actionsDirectory.create(recursive: true);
    return File('${actionsDirectory.path}/outbox.json');
  }

  Future<List<Map<String, dynamic>>> load() async {
    try {
      final file = await _file();
      if (!await file.exists() || await file.length() > maxBytes) return [];
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map ||
          decoded['version'] != 1 ||
          decoded['actions'] is! List) {
        return [];
      }
      return (decoded['actions'] as List)
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .where(
            (row) =>
                row['requestId'] is String &&
                row['scope'] is String &&
                row['kind'] is String &&
                row['payload'] is Map &&
                row['createdAt'] is String,
          )
          .toList(growable: true);
    } catch (_) {
      return [];
    }
  }

  Future<void> put({
    required String requestId,
    required String scope,
    required String kind,
    required Map<String, dynamic> payload,
  }) async {
    if (requestId.isEmpty || scope.isEmpty || kind.isEmpty) {
      throw ArgumentError('A request ID, scope and kind are required.');
    }
    final actions = await load();
    actions.removeWhere((row) => row['requestId'] == requestId);
    actions.add({
      'requestId': requestId,
      'scope': scope,
      'kind': kind,
      'payload': payload,
      'createdAt': DateTime.now().toUtc().toIso8601String(),
    });
    if (actions.length > maxRecords) {
      throw const FileSystemException('Pending action queue is full.');
    }
    await _write(actions);
  }

  Future<Map<String, dynamic>?> find({
    required String scope,
    required String kind,
  }) async {
    final actions = await load();
    for (final action in actions.reversed) {
      if (action['scope'] == scope && action['kind'] == kind) return action;
    }
    return null;
  }

  Future<void> remove(String requestId) async {
    final actions = await load();
    actions.removeWhere((row) => row['requestId'] == requestId);
    await _write(actions);
  }

  Future<void> _write(List<Map<String, dynamic>> actions) async {
    final file = await _file();
    final temp = File('${file.path}.tmp');
    final encoded = jsonEncode({'version': 1, 'actions': actions});
    if (utf8.encode(encoded).length > maxBytes) {
      throw const FileSystemException(
        'Pending action queue exceeds its storage limit.',
      );
    }
    await temp.writeAsString(encoded, flush: true);
    // Rename over the previous file in one filesystem operation. Deleting the
    // old file first creates a crash window in which every pending action is lost.
    await temp.rename(file.path);
  }
}

import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Small, best-effort cache for the public nearby feed.
///
/// Following feeds are intentionally excluded because their visibility is
/// account-specific. Cached data is a read-only fallback, never a write queue.
class FeedCache {
  FeedCache({Directory? directory}) : _directory = directory;

  final Directory? _directory;
  static const int maxRecords = 150;
  static const int maxBytes = 2 * 1024 * 1024;

  int _stableHash(String value) {
    var hash = 0x811c9dc5;
    for (final unit in value.codeUnits) {
      hash = ((hash ^ unit) * 0x01000193) & 0xffffffff;
    }
    return hash;
  }

  Future<File> _file({String? state, String? district}) async {
    final root = _directory ?? await getApplicationSupportDirectory();
    final key =
        '${(state ?? '').trim().toLowerCase()}|${(district ?? '').trim().toLowerCase()}';
    return File(
      '${root.path}/public-feed-${_stableHash(key).toRadixString(16)}.json',
    );
  }

  Future<void> save(
    List<dynamic> posts, {
    String? state,
    String? district,
  }) async {
    try {
      final rows = posts.whereType<Map>().take(maxRecords).toList();
      final encoded = jsonEncode({
        'version': 1,
        'savedAt': DateTime.now().toUtc().toIso8601String(),
        'posts': rows,
      });
      if (utf8.encode(encoded).length > maxBytes) return;
      final file = await _file(state: state, district: district);
      await file.parent.create(recursive: true);
      final temporary = File('${file.path}.tmp');
      await temporary.writeAsString(encoded, flush: true);
      if (await file.exists()) await file.delete();
      await temporary.rename(file.path);
    } catch (_) {
      // Cache failures must never turn a successful network request into error.
    }
  }

  Future<List<dynamic>?> load({String? state, String? district}) async {
    try {
      final file = await _file(state: state, district: district);
      if (!await file.exists() || await file.length() > maxBytes) return null;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map ||
          decoded['version'] != 1 ||
          decoded['posts'] is! List) {
        return null;
      }
      return (decoded['posts'] as List).whereType<Map>().toList();
    } catch (_) {
      return null;
    }
  }
}

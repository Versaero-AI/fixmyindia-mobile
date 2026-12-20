import 'api_service.dart';

/// Consumes the backend's versioned delta feed without confusing its cursor
/// with the independent WebSocket event cursor.
///
/// The caller must apply each page durably before this service commits its
/// cursor. If apply throws, the same page is fetched again on the next run.
class DeltaSyncService {
  DeltaSyncService(
    this.api, {
    Future<String?> Function()? cursorReader,
    Future<void> Function(String)? cursorWriter,
    Future<void> Function(Map<String, dynamic>, String)? pageCommitter,
  }) : _cursorReader = cursorReader ?? api.readDeltaSyncCursor,
       _cursorWriter = cursorWriter ?? api.saveDeltaSyncCursor,
       _pageCommitter = pageCommitter;

  final ApiService api;
  final Future<String?> Function() _cursorReader;
  final Future<void> Function(String) _cursorWriter;
  final Future<void> Function(Map<String, dynamic>, String)? _pageCommitter;
  bool _running = false;

  Future<int> sync({
    required Future<void> Function(Map<String, dynamic> page) apply,
    int maxPages = 10,
  }) async {
    if (_running) return 0;
    if (maxPages < 1 || maxPages > 100) {
      throw ArgumentError.value(
        maxPages,
        'maxPages',
        'must be between 1 and 100',
      );
    }
    _running = true;
    try {
      var cursor = await _cursorReader();
      var appliedPages = 0;
      while (appliedPages < maxPages) {
        final suffix = cursor == null || cursor.isEmpty
            ? ''
            : '?cursor=${Uri.encodeQueryComponent(cursor)}';
        final response = await api.get('/sync$suffix');
        if (response is! Map ||
            response['version'] != 1 ||
            response['cursor'] is! String ||
            response['hasMore'] is! Map) {
          throw const ApiException('The sync server returned an invalid page.');
        }
        final page = Map<String, dynamic>.from(response);
        final nextCursor = response['cursor'] as String;
        if (nextCursor.isEmpty) {
          throw const ApiException('The sync server returned an empty cursor.');
        }
        if (_pageCommitter != null) {
          // Store and cursor are committed in one atomic local-file replacement.
          await _pageCommitter(page, nextCursor);
        } else {
          await apply(page);
          // Commit only after the consumer confirms that the page was applied.
          await _cursorWriter(nextCursor);
        }
        cursor = nextCursor;
        appliedPages++;
        final hasMore = Map<String, dynamic>.from(response['hasMore'] as Map);
        if (!hasMore.values.any((value) => value == true)) break;
      }
      return appliedPages;
    } finally {
      _running = false;
    }
  }
}

import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:web_socket_channel/web_socket_channel.dart';

import 'api_service.dart';

/// Authenticated, resumable realtime connection for the signed-in user.
/// JWTs are never placed in the WebSocket URL. A short-lived, single-use
/// ticket is obtained over HTTPS for every connection attempt.
class RealtimeService {
  RealtimeService(
    ApiService api, {
    Future<String> Function()? ticketProvider,
    WebSocketChannel Function(Uri)? channelConnector,
    String? baseUrl,
    Future<String?> Function()? cursorReader,
    Future<void> Function(String)? cursorWriter,
  }) : _api = api,
       _cursorReader = cursorReader ?? api.readRealtimeCursor,
       _cursorWriter = cursorWriter ?? api.saveRealtimeCursor,
       _ticketProvider = ticketProvider ?? api.requestWebSocketTicket,
       _channelConnector = channelConnector ?? WebSocketChannel.connect,
       _baseUrlOverride = baseUrl;

  final Future<String?> Function() _cursorReader;
  final Future<void> Function(String) _cursorWriter;
  final Future<String> Function() _ticketProvider;
  final WebSocketChannel Function(Uri) _channelConnector;
  final ApiService _api;
  final String? _baseUrlOverride;
  String get _baseUrl => _baseUrlOverride ?? _api.apiBaseUrl;
  final _events = StreamController<Map<String, dynamic>>.broadcast();
  final _connectionEvents = StreamController<bool>.broadcast();
  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _subscription;
  Timer? _retryTimer;
  Timer? _heartbeat;
  bool _wanted = false;
  bool _connecting = false;
  bool _disposed = false;
  int _retryAttempt = 0;
  String? _lastEventId;
  bool _cursorLoaded = false;
  int _sessionGeneration = 0;
  Future<void> _cursorWriteChain = Future<void>.value();
  // Pub/sub live delivery can overlap the Redis replay sent on reconnect.
  // Suppress exact stream-event duplicates without growing memory forever.
  final LinkedHashSet<String> _seenEventIds = LinkedHashSet<String>();
  static const int _maxRememberedEventIds = 512;
  final Map<String, bool> _pendingAcknowledgements = {};
  final Map<String, bool> _inFlightAcknowledgements = {};
  final Set<String> _pendingPresenceSubscriptions = {};

  Stream<Map<String, dynamic>> get events => _events.stream;
  Stream<bool> get connectionEvents => _connectionEvents.stream;
  bool get isConnected => _channel != null;

  void _setConnectionState(bool connected) {
    if (_connectionEvents.isClosed) return;
    _connectionEvents.add(connected);
  }

  int get pendingAcknowledgementCount =>
      _pendingAcknowledgements.length + _inFlightAcknowledgements.length;
  String? get lastEventId => _lastEventId;

  void acknowledge(String messageId, {bool read = false}) {
    if (messageId.isEmpty || _disposed) return;
    // Keep the strongest receipt until a live socket can send it. A read
    // receipt supersedes a delivered receipt for the same message.
    _pendingAcknowledgements[messageId] =
        read || (_pendingAcknowledgements[messageId] ?? false);
    _flushAcknowledgements();
  }

  void _flushAcknowledgements() {
    final channel = _channel;
    if (channel == null || _pendingAcknowledgements.isEmpty) return;
    for (final entry in _pendingAcknowledgements.entries.toList()) {
      // Keep at most one unconfirmed receipt per message. A stronger read
      // receipt can remain queued until the delivered receipt is confirmed.
      if (_inFlightAcknowledgements.containsKey(entry.key)) continue;
      try {
        channel.sink.add(
          jsonEncode({
            'type': 'ack',
            'messageId': entry.key,
            'event': entry.value ? 'read' : 'delivered',
          }),
        );
        _pendingAcknowledgements.remove(entry.key);
        _inFlightAcknowledgements[entry.key] = entry.value;
      } catch (_) {
        // Leave unsent receipts queued for the next connection.
        return;
      }
    }
  }

  void subscribePresence(String conversationId) {
    if (conversationId.isEmpty || _disposed) return;
    final channel = _channel;
    if (channel == null) {
      _pendingPresenceSubscriptions.add(conversationId);
      return;
    }
    try {
      channel.sink.add(
        jsonEncode({
          'type': 'presence_subscribe',
          'conversationId': conversationId,
        }),
      );
    } catch (_) {
      _pendingPresenceSubscriptions.add(conversationId);
    }
  }

  void sendTyping(String conversationId, {required bool typing}) {
    final channel = _channel;
    if (channel == null || conversationId.isEmpty || _disposed) return;
    try {
      channel.sink.add(
        jsonEncode({
          'type': typing ? 'typing_start' : 'typing_stop',
          'conversationId': conversationId,
        }),
      );
    } catch (_) {}
  }

  void _flushPresenceSubscriptions() {
    final pending = _pendingPresenceSubscriptions.toList();
    _pendingPresenceSubscriptions.clear();
    for (final conversationId in pending) {
      subscribePresence(conversationId);
    }
  }

  void connect() {
    if (_disposed) return;
    _wanted = true;
    _retryTimer?.cancel();
    unawaited(_open());
  }

  Future<void> _open() async {
    if (!_wanted || _disposed || _connecting || _channel != null) return;
    _connecting = true;
    final generation = _sessionGeneration;
    try {
      if (!_cursorLoaded) {
        final savedCursor = await _cursorReader();
        if (!_wanted || _disposed || generation != _sessionGeneration) return;
        if (savedCursor != null && savedCursor.isNotEmpty) {
          _lastEventId = savedCursor;
        }
        _cursorLoaded = true;
      }
      final ticket = await _ticketProvider();
      // A sign-out/background transition may happen while the HTTPS ticket
      // request is pending. Never open a socket after the caller withdrew it.
      if (!_wanted || _disposed || generation != _sessionGeneration) return;
      final base = Uri.parse(_baseUrl);
      final uri = base.replace(
        scheme: 'wss',
        path: '/ws/',
        queryParameters: {'ticket': ticket},
        fragment: '',
      );
      final channel = _channelConnector(uri);
      _channel = channel;
      await channel.ready.timeout(const Duration(seconds: 10));
      if (!_wanted || _disposed || generation != _sessionGeneration) {
        await channel.sink.close();
        return;
      }
      _retryAttempt = 0;
      _setConnectionState(true);
      _subscription = channel.stream.listen(
        _onFrame,
        onError: (Object error, StackTrace stack) => _lost(channel),
        onDone: () => _lost(channel),
        cancelOnError: true,
      );
      _heartbeat?.cancel();
      _heartbeat = Timer.periodic(const Duration(seconds: 25), (_) {
        if (identical(_channel, channel)) {
          try {
            channel.sink.add(jsonEncode({'type': 'ping'}));
          } catch (_) {}
        }
      });
    } catch (_) {
      final failed = _channel;
      _channel = null;
      _setConnectionState(false);
      _heartbeat?.cancel();
      _heartbeat = null;
      if (failed != null) {
        try {
          await failed.sink.close();
        } catch (_) {}
      }
      _scheduleRetry();
    } finally {
      _connecting = false;
      // connect() may be called again while an earlier ticket request is still
      // pending (for example, a quick app resume after a pause). That call
      // cannot start a second request while _connecting is true. Once the old
      // request settles, make sure the newly requested connection is retried.
      if (_wanted && !_disposed && _channel == null && _retryTimer == null) {
        _scheduleRetry();
      }
    }
  }

  void _onFrame(dynamic frame) {
    if (frame is! String) return;
    try {
      final decoded = jsonDecode(frame);
      if (decoded is! Map) return;
      final event = Map<String, dynamic>.from(decoded);
      if (event['type'] == 'connected') {
        _retryAttempt = 0;
        _channel?.sink.add(
          jsonEncode({'type': 'resume', 'lastEventId': _lastEventId}),
        );
        _flushAcknowledgements();
        _flushPresenceSubscriptions();
        return;
      }
      if (event['type'] == 'ack:ok') {
        final messageId = event['messageId']?.toString();
        if (messageId != null) {
          _inFlightAcknowledgements.remove(messageId);
          _flushAcknowledgements();
        }
        return;
      }
      if (event['type'] == 'pong' || event['type'] == 'replayed') return;
      final id = event['eventId'];
      if (id is String && id.isNotEmpty) {
        if (!_seenEventIds.add(id)) return;
        if (_seenEventIds.length > _maxRememberedEventIds) {
          _seenEventIds.remove(_seenEventIds.first);
        }
        if (_isNewerEventId(id, _lastEventId)) {
          _lastEventId = id;
          // Serialize writes so a slower earlier secure-storage operation
          // cannot overwrite a newer replay cursor. Late, out-of-order events
          // are still emitted, but never move the resume cursor backwards.
          _cursorWriteChain = _cursorWriteChain
              .then((_) => _cursorWriter(id))
              .catchError((Object _) {});
        }
      }
      _events.add(event);
    } catch (_) {
      // Ignore malformed frames without taking down the authenticated socket.
    }
  }

  bool _isNewerEventId(String candidate, String? current) {
    if (current == null || current.isEmpty) return true;
    final nextParts = candidate.split('-');
    final currentParts = current.split('-');
    if (nextParts.length != 2 || currentParts.length != 2) return true;
    final nextTime = int.tryParse(nextParts[0]);
    final nextSequence = int.tryParse(nextParts[1]);
    final currentTime = int.tryParse(currentParts[0]);
    final currentSequence = int.tryParse(currentParts[1]);
    if (nextTime == null ||
        nextSequence == null ||
        currentTime == null ||
        currentSequence == null) {
      return true;
    }
    return nextTime > currentTime ||
        (nextTime == currentTime && nextSequence > currentSequence);
  }

  void _restoreInFlightAcknowledgements() {
    for (final entry in _inFlightAcknowledgements.entries) {
      _pendingAcknowledgements[entry.key] =
          entry.value || (_pendingAcknowledgements[entry.key] ?? false);
    }
    _inFlightAcknowledgements.clear();
  }

  void _lost(WebSocketChannel channel) {
    if (!identical(_channel, channel)) return;
    _channel = null;
    _setConnectionState(false);
    _restoreInFlightAcknowledgements();
    _heartbeat?.cancel();
    _heartbeat = null;
    _subscription = null;
    if (_wanted && !_disposed) _scheduleRetry();
  }

  void _scheduleRetry() {
    if (!_wanted || _disposed) return;
    _retryTimer?.cancel();
    final seconds = (1 << _retryAttempt.clamp(0, 5)).clamp(1, 30).toInt();
    _retryAttempt++;
    _retryTimer = Timer(Duration(seconds: seconds), () => unawaited(_open()));
  }

  /// Ends the current account's realtime session and drops every piece of
  /// in-memory state that could otherwise cross an account boundary.
  /// Call before clearing/replacing the authenticated token.
  Future<void> resetForAccountChange() async {
    await disconnect();
    // Wait for queued cursor writes before clearing the persisted cursor.
    await _cursorWriteChain;
    _lastEventId = null;
    _cursorLoaded = false;
    _seenEventIds.clear();
    _pendingAcknowledgements.clear();
    _inFlightAcknowledgements.clear();
    _pendingPresenceSubscriptions.clear();
    _retryAttempt = 0;
    await _cursorWriter('');
  }

  Future<void> disconnect() async {
    // Invalidate any in-flight ticket/socket attempt before allowing a new
    // account session to connect. A stale ticket must never bind to that one.
    _sessionGeneration++;
    _wanted = false;
    _setConnectionState(false);
    _restoreInFlightAcknowledgements();
    _retryTimer?.cancel();
    _heartbeat?.cancel();
    final sub = _subscription;
    _subscription = null;
    if (sub != null) await sub.cancel();
    final channel = _channel;
    _channel = null;
    if (channel != null) await channel.sink.close();
  }

  Future<void> dispose() async {
    _disposed = true;
    await disconnect();
    await _events.close();
    await _connectionEvents.close();
  }
}

final realtime = RealtimeService(api);

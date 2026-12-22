import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:web_socket_channel/web_socket_channel.dart';

import 'package:fixmyindia_mobile/api_service.dart';
import 'package:fixmyindia_mobile/main.dart';
import 'package:fixmyindia_mobile/map_utils.dart';
import 'package:fixmyindia_mobile/input_validation.dart';
import 'package:fixmyindia_mobile/realtime_service.dart';

class _TestWebSocketSink implements WebSocketSink {
  _TestWebSocketSink(this._controller);
  final StreamController<dynamic> _controller;
  final List<dynamic> sent = [];
  @override
  void add(dynamic data) {
    sent.add(data);
  }

  @override
  void addError(Object error, [StackTrace? stackTrace]) {}
  @override
  Future<void> addStream(Stream<dynamic> stream) =>
      _controller.addStream(stream);
  @override
  Future<void> close([int? closeCode, String? closeReason]) =>
      _controller.close();
  @override
  Future<void> get done => _controller.done;
}

class _TestWebSocketChannel implements WebSocketChannel {
  final StreamController<dynamic> controller = StreamController<dynamic>();
  late final WebSocketSink _sink = _TestWebSocketSink(controller);
  @override
  Stream<dynamic> get stream => controller.stream;
  @override
  WebSocketSink get sink => _sink;
  @override
  Future<void> get ready async {}
  @override
  String? get protocol => null;
  @override
  int? get closeCode => null;
  @override
  String? get closeReason => null;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _UnauthorizedClient extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async =>
      http.StreamedResponse(
        Stream.value(utf8.encode('{"error":"Session expired"}')),
        401,
      );
}

class _CaptureIssueClient extends http.BaseClient {
  Map<String, dynamic>? payload;
  String responseBody = '{"id":"post-1"}';

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (request is http.Request &&
        (request.method == 'POST' || request.method == 'PATCH')) {
      payload = jsonDecode(request.body) as Map<String, dynamic>;
    }
    return http.StreamedResponse(
      Stream.value(utf8.encode(responseBody)),
      200,
      headers: {'content-type': 'application/json'},
    );
  }
}

class _PagedPostsClient extends http.BaseClient {
  final requestedOffsets = <int>[];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final offset = int.parse(request.url.queryParameters['offset']!);
    final limit = int.parse(request.url.queryParameters['limit']!);
    requestedOffsets.add(offset);
    final count = offset == 0 ? limit : 40;
    final posts = List.generate(
      count,
      (index) => {'id': 'post-${offset + index}'},
    );
    return http.StreamedResponse(
      Stream.value(utf8.encode(jsonEncode(posts))),
      200,
    );
  }
}

void main() {
  test('updateProfile can explicitly clear the public avatar path', () async {
    final client = _CaptureIssueClient();
    final service = ApiService(
      client: client,
      baseUrl: 'https://api.example.test',
      tokenReader: () async => 'test-token',
      tokenClearer: () async {},
    );

    await service.updateProfile({'avatarPath': null});

    expect(client.payload, containsPair('avatarPath', null));
    client.close();
  });

  test(
    'createIssue sends a stable client request ID for idempotent retries',
    () async {
      final client = _CaptureIssueClient();
      final service = ApiService(
        client: client,
        baseUrl: 'https://api.example.test',
        tokenReader: () async => 'test-token',
        tokenClearer: () async {},
      );

      await service.createIssue(
        imageUrl: '/files/report.jpg',
        description: 'Broken streetlight',
        category: 'Streetlight',
        latitude: 20.2,
        longitude: 85.8,
        state: 'Odisha',
        district: 'Nayagarh',
        anonymous: true,
        clientRequestId: '550e8400-e29b-41d4-a716-446655440000',
      );

      expect(
        client.payload?['clientRequestId'],
        '550e8400-e29b-41d4-a716-446655440000',
      );
      expect(client.payload?['imageUrl'], '/files/report.jpg');
      client.close();
    },
  );

  test(
    'createIssue sends incident provenance and per-photo GPS metadata',
    () async {
      final client = _CaptureIssueClient();
      final service = ApiService(
        client: client,
        baseUrl: 'https://api.example.test',
        tokenReader: () async => 'test-token',
        tokenClearer: () async {},
      );
      final metadata = [
        {
          'latitude': 20.2961,
          'longitude': 85.8245,
          'gpsAddress': 'Bhubaneswar, Odisha',
          'capturedAt': '2026-12-21T10:00:00.000Z',
        },
      ];

      await service.createIssue(
        imageUrl: '/files/primary.jpg',
        attachments: const ['/files/extra.jpg'],
        description: 'Broken road',
        category: 'Road',
        latitude: 20.31,
        longitude: 85.84,
        state: 'Odisha',
        district: 'Khordha',
        anonymous: true,
        clientRequestId: '550e8400-e29b-41d4-a716-446655440000',
        evidenceMetadata: metadata,
        incidentAddress: 'Near Unit 4, Bhubaneswar',
        locationSource: 'map_selected',
      );

      expect(client.payload?['attachments'], ['/files/extra.jpg']);
      expect(client.payload?['evidenceMetadata'], metadata);
      expect(client.payload?['incidentAddress'], 'Near Unit 4, Bhubaneswar');
      expect(client.payload?['locationSource'], 'map_selected');
      expect(client.payload?['lat'], 20.31);
      expect(client.payload?['lng'], 85.84);
      client.close();
    },
  );

  test(
    'findIssueSubmission returns null when the server has no committed report',
    () async {
      final client = _CaptureIssueClient()..responseBody = '{"found":false}';
      final service = ApiService(
        client: client,
        baseUrl: 'https://api.example.test',
        tokenReader: () async => 'test-token',
        tokenClearer: () async {},
      );

      expect(
        await service.findIssueSubmission(
          '550e8400-e29b-41d4-a716-446655440000',
        ),
        isNull,
      );
      client.close();
    },
  );

  test(
    'findIssueSubmission returns the original report when already committed',
    () async {
      final client = _CaptureIssueClient()
        ..responseBody = '{"found":true,"post":{"id":"post-1"}}';
      final service = ApiService(
        client: client,
        baseUrl: 'https://api.example.test',
        tokenReader: () async => 'test-token',
        tokenClearer: () async {},
      );

      final result = await service.findIssueSubmission(
        '550e8400-e29b-41d4-a716-446655440000',
      );
      expect(result?['id'], 'post-1');
      client.close();
    },
  );

  test('map coordinates reject missing, invalid and default locations', () {
    expect(reportMapPoint({'lat': null, 'lng': 85}), isNull);
    expect(reportMapPoint({'lat': '20.2', 'lng': 85}), isNull);
    expect(reportMapPoint({'lat': 91, 'lng': 85}), isNull);
    expect(reportMapPoint({'lat': 20, 'lng': 181}), isNull);
    expect(reportMapPoint({'lat': double.nan, 'lng': 85}), isNull);
    expect(reportMapPoint({'lat': 20, 'lng': double.infinity}), isNull);
    expect(reportMapPoint({'lat': 0, 'lng': 0}), isNull);
  });

  test('map coordinates preserve valid GPS points', () {
    final point = reportMapPoint({'lat': 20.2961, 'lng': 85.8245});
    expect(point?.latitude, closeTo(20.2961, 0.000001));
    expect(point?.longitude, closeTo(85.8245, 0.000001));
  });

  test('Indian mobile validation accepts only ten-digit mobile numbers', () {
    expect(isValidIndianMobile('9876543210'), isTrue);
    expect(isValidIndianMobile(' 9876543210 '), isTrue);
    expect(isValidIndianMobile('5876543210'), isFalse);
    expect(isValidIndianMobile('987654321'), isFalse);
    expect(isValidIndianMobile('98765432100'), isFalse);
    expect(isValidIndianMobile('abcdefghij'), isFalse);
  });

  test('OTP validation requires exactly six digits', () {
    expect(isValidOtp('123456'), isTrue);
    expect(isValidOtp(' 123456 '), isTrue);
    expect(isValidOtp('12345'), isFalse);
    expect(isValidOtp('1234567'), isFalse);
    expect(isValidOtp('12a456'), isFalse);
  });

  test(
    'realtime does not open a socket when disconnected during ticket request',
    () async {
      final ticket = Completer<String>();
      var socketAttempts = 0;
      final service = RealtimeService(
        ApiService(baseUrl: 'https://api.example.com'),
        cursorReader: () async => null,
        ticketProvider: () => ticket.future,
        channelConnector: (_) {
          socketAttempts++;
          throw StateError('socket must not be opened after disconnect');
        },
      );

      service.connect();
      await Future<void>.delayed(Duration.zero);
      await service.disconnect();
      ticket.complete('single-use-ticket');
      await Future<void>.delayed(Duration.zero);

      expect(socketAttempts, 0);
      await service.dispose();
    },
  );

  test(
    'restores the saved realtime cursor before requesting a socket',
    () async {
      var cursorReads = 0;
      var ticketRequests = 0;
      final service = RealtimeService(
        ApiService(baseUrl: 'https://api.example.com'),
        cursorReader: () async {
          cursorReads++;
          return '1734690000000-4';
        },
        cursorWriter: (_) async {},
        ticketProvider: () async {
          ticketRequests++;
          return 'ticket';
        },
        channelConnector: (_) => throw StateError('offline'),
      );

      service.connect();
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(cursorReads, 1);
      expect(ticketRequests, 1);
      expect(service.lastEventId, '1734690000000-4');
      await service.dispose();
    },
  );

  test(
    'deduplicates replay/live overlap and never moves cursor backwards',
    () async {
      final channel = _TestWebSocketChannel();
      final savedCursors = <String>[];
      final received = <Map<String, dynamic>>[];
      final service = RealtimeService(
        ApiService(baseUrl: 'https://api.example.com'),
        cursorReader: () async => null,
        cursorWriter: (id) async => savedCursors.add(id),
        ticketProvider: () async => 'ticket',
        channelConnector: (_) => channel,
      );
      final subscription = service.events.listen(received.add);

      service.connect();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      channel.controller.add(jsonEncode({'type': 'connected'}));
      await Future<void>.delayed(const Duration(milliseconds: 10));

      final newest = jsonEncode({
        'type': 'message_created',
        'eventId': '1734690000000-5',
        'messageId': 'message-new',
      });
      channel.controller.add(newest); // live pub/sub copy
      channel.controller.add(newest); // replay copy of the same Redis entry
      channel.controller.add(
        jsonEncode({
          'type': 'message_created',
          'eventId': '1734690000000-4',
          'messageId': 'message-late',
        }),
      ); // unique but delivered out of order
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(received.map((event) => event['messageId']), [
        'message-new',
        'message-late',
      ]);
      expect(service.lastEventId, '1734690000000-5');
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(savedCursors, ['1734690000000-5']);

      await subscription.cancel();
      await service.dispose();
    },
  );

  test(
    'account reset clears the replay cursor and in-memory event state',
    () async {
      final channel = _TestWebSocketChannel();
      final writtenCursors = <String>[];
      final service = RealtimeService(
        ApiService(baseUrl: 'https://api.example.com'),
        cursorReader: () async => '1734690000000-8',
        cursorWriter: (id) async => writtenCursors.add(id),
        ticketProvider: () async => 'ticket',
        channelConnector: (_) => channel,
      );

      service.connect();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      channel.controller.add(jsonEncode({'type': 'connected'}));
      channel.controller.add(
        jsonEncode({
          'type': 'message_created',
          'eventId': '1734690000000-9',
          'messageId': 'old-account-message',
        }),
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(service.lastEventId, '1734690000000-9');

      await service.resetForAccountChange();
      expect(service.lastEventId, isNull);
      expect(service.pendingAcknowledgementCount, 0);
      expect(writtenCursors.last, isEmpty);

      await service.dispose();
    },
  );

  test(
    'queues presence subscriptions and sends typing on the live socket',
    () async {
      final channel = _TestWebSocketChannel();
      final service = RealtimeService(
        ApiService(baseUrl: 'https://api.example.com'),
        cursorReader: () async => null,
        cursorWriter: (_) async {},
        ticketProvider: () async => 'ticket',
        channelConnector: (_) => channel,
      );
      service.subscribePresence('conversation-1');
      service.connect();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      channel.controller.add(jsonEncode({'type': 'connected'}));
      await Future<void>.delayed(const Duration(milliseconds: 10));
      service.sendTyping('conversation-1', typing: true);
      service.sendTyping('conversation-1', typing: false);
      final sent = channel.sink as _TestWebSocketSink;
      final frames = sent.sent
          .map((v) => jsonDecode(v as String) as Map)
          .toList();
      expect(
        frames.any(
          (v) =>
              v['type'] == 'presence_subscribe' &&
              v['conversationId'] == 'conversation-1',
        ),
        isTrue,
      );
      expect(frames.any((v) => v['type'] == 'typing_start'), isTrue);
      expect(frames.any((v) => v['type'] == 'typing_stop'), isTrue);
      await service.dispose();
    },
  );

  test('queues and upgrades receipts until realtime is connected', () async {
    final service = RealtimeService(
      ApiService(baseUrl: 'https://api.example.com'),
      cursorReader: () async => null,
      ticketProvider: () => Completer<String>().future,
    );

    service.acknowledge('message-1');
    service.acknowledge('message-1', read: true);
    service.acknowledge('message-2');

    expect(service.pendingAcknowledgementCount, 2);
    await service.dispose();
  });

  test(
    'retries when reconnect is requested while a ticket request is pending',
    () async {
      final firstTicket = Completer<String>();
      var ticketRequests = 0;
      final service = RealtimeService(
        ApiService(baseUrl: 'https://api.example.com'),
        cursorReader: () async => null,
        ticketProvider: () {
          ticketRequests++;
          return ticketRequests == 1
              ? firstTicket.future
              : Future<String>.value('retry-ticket');
        },
        channelConnector: (_) => throw StateError('offline'),
      );

      service.connect();
      await Future<void>.delayed(Duration.zero);
      await service.disconnect();
      service.connect();
      firstTicket.complete('stale-ticket');
      await Future<void>.delayed(const Duration(milliseconds: 1200));

      expect(ticketRequests, greaterThanOrEqualTo(2));
      await service.dispose();
    },
  );

  testWidgets(
    'uses the built-in FMI endpoint without showing API setup to citizens',
    (tester) async {
      await tester.pumpWidget(const FixMyIndiaApp());
      expect(find.text('Service address'), findsNothing);
      expect(find.text('Connect to FixMyIndia'), findsNothing);
      expect(find.text('Secure connection only'), findsNothing);
    },
  );

  test(
    'expires an unauthorized session once across concurrent API calls',
    () async {
      var cleared = 0;
      var expiryEvents = 0;
      final service = ApiService(
        client: _UnauthorizedClient(),
        tokenReader: () async => 'expired-token',
        tokenClearer: () async {
          cleared++;
        },
        baseUrl: 'https://api.example.com',
      );
      final subscription = service.authExpired.listen((_) => expiryEvents++);

      await expectLater(service.get('/users/me'), throwsA(isA<ApiException>()));
      await expectLater(
        service.get('/notifications/count'),
        throwsA(isA<ApiException>()),
      );
      await Future<void>.delayed(Duration.zero);

      expect(cleared, 1);
      expect(expiryEvents, 1);
      await subscription.cancel();
    },
  );

  group('ApiService.isSecureApiBaseUrl', () {
    test('accepts HTTPS endpoints using a public IP address', () {
      expect(ApiService.isSecureApiBaseUrl('https://160.250.205.83'), isTrue);
      expect(
        ApiService.isSecureApiBaseUrl('https://160.250.205.83:8443'),
        isTrue,
      );
    });

    test('rejects cleartext HTTP and non-HTTPS schemes', () {
      expect(ApiService.isSecureApiBaseUrl('http://203.0.113.10'), isFalse);
      expect(ApiService.isSecureApiBaseUrl('ws://203.0.113.10'), isFalse);
      expect(ApiService.isSecureApiBaseUrl('ftp://example.com'), isFalse);
    });

    test('rejects malformed or credential-bearing API URLs', () {
      expect(ApiService.isSecureApiBaseUrl(''), isFalse);
      expect(ApiService.isSecureApiBaseUrl('not a URL'), isFalse);
      expect(
        ApiService.isSecureApiBaseUrl('https://user:pass@example.com'),
        isFalse,
      );
      expect(
        ApiService.isSecureApiBaseUrl('https://example.com?token=secret'),
        isFalse,
      );
      expect(
        ApiService.isSecureApiBaseUrl('https://example.com/#fragment'),
        isFalse,
      );
    });
  });

  test(
    'map report loading pages through results without changing feed size',
    () async {
      final client = _PagedPostsClient();
      final service = ApiService(
        client: client,
        tokenReader: () async => null,
        baseUrl: 'https://api.example.com',
      );

      final mapPosts = await service.fetchPosts(loadAllPages: true);

      expect(mapPosts, hasLength(140));
      expect(client.requestedOffsets, [0, 100]);
      expect(mapPosts.first['id'], 'post-0');
      expect(mapPosts.last['id'], 'post-139');
    },
  );

  test('regular feed remains a single lightweight page', () async {
    final client = _PagedPostsClient();
    final service = ApiService(
      client: client,
      tokenReader: () async => null,
      baseUrl: 'https://api.example.com',
    );

    final posts = await service.fetchPosts();

    expect(posts, hasLength(50));
    expect(client.requestedOffsets, [0]);
  });

  group('ApiService.decodeResponse', () {
    test('includes the HTTP status when an error body is not JSON', () {
      final response = http.Response('upstream unavailable', 502);

      expect(
        () => ApiService.decodeResponse(response),
        throwsA(
          isA<ApiException>()
              .having((error) => error.statusCode, 'statusCode', 502)
              .having(
                (error) => error.message,
                'message',
                'Request failed (502). Please try again.',
              ),
        ),
      );
    });

    test('preserves a server-provided error message', () {
      final response = http.Response(
        '{"error":"Your session has expired."}',
        401,
        headers: {'content-type': 'application/json'},
      );

      expect(
        () => ApiService.decodeResponse(response),
        throwsA(
          isA<ApiException>()
              .having((error) => error.statusCode, 'statusCode', 401)
              .having(
                (error) => error.message,
                'message',
                'Your session has expired.',
              ),
        ),
      );
    });

    test('decodes a successful JSON response', () {
      final response = http.Response('{"status":"ok"}', 200);

      expect(ApiService.decodeResponse(response), {'status': 'ok'});
    });
  });

  testWidgets('profile workspaces render only backend-enabled modules', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: ProfileSettingsScreen(
          profile: {'role': 'govt'},
          platformConfig: Future.value({
            'workspaces': {
              'govt': ['government', 'feed'],
            },
          }),
          onSignOut: () async {},
          onUseVoiceTranscript: (_, __) {},
          onEditProfile: () {},
          onChangeAvatar: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Government operations'), findsOneWidget);
    expect(find.text('Map operations'), findsNothing);
    expect(find.text('Voice report'), findsNothing);
    expect(find.text('Community initiatives'), findsNothing);
    expect(find.text('Help and support'), findsNothing);
    expect(find.text('Admin operations'), findsNothing);
  });
}

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:fixmyindia_mobile/api_service.dart';
import 'package:fixmyindia_mobile/main.dart';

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
      (index) => {'id': 'post-' + (offset + index).toString()},
    );
    return http.StreamedResponse(
      Stream.value(utf8.encode(jsonEncode(posts))),
      200,
    );
  }
}

void main() {
  testWidgets(
    'shows API setup instructions before a service endpoint is configured',
    (tester) async {
      await tester.pumpWidget(const FixMyIndiaApp());
      expect(find.text('Connect the service'), findsOneWidget);
      expect(find.textContaining('API_BASE_URL'), findsOneWidget);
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
}

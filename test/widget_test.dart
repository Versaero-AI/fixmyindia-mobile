import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:fixmyindia_mobile/api_service.dart';
import 'package:fixmyindia_mobile/main.dart';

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

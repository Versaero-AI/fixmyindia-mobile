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

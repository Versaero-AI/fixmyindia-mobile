import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:fixmyindia_mobile/api_service.dart';
import 'package:fixmyindia_mobile/delta_sync_service.dart';

Map<String, dynamic> page({
  required String cursor,
  Map<String, dynamic> hasMore = const {
    'posts': false,
    'comments': false,
    'notifications': false,
    'profile': false,
  },
}) => {
  'version': 1,
  'cursor': cursor,
  'hasMore': hasMore,
  'posts': <dynamic>[],
  'comments': <dynamic>[],
  'notifications': <dynamic>[],
  'profile': null,
};

void main() {
  test(
    'applies each page before persisting its cursor and follows hasMore',
    () async {
      final requested = <Uri>[];
      final saved = <String>[];
      final applied = <String>[];
      final client = MockClient((request) async {
        requested.add(request.url);
        if (requested.length == 1) {
          return http.Response(
            jsonEncode(
              page(
                cursor: 'cursor-one',
                hasMore: const {
                  'posts': true,
                  'comments': false,
                  'notifications': false,
                  'profile': false,
                },
              ),
            ),
            200,
          );
        }
        return http.Response(jsonEncode(page(cursor: 'cursor-two')), 200);
      });
      final api = ApiService(
        client: client,
        tokenReader: () async => 'test-token',
        baseUrl: 'https://example.test',
      );
      final sync = DeltaSyncService(
        api,
        cursorReader: () async => null,
        cursorWriter: (value) async => saved.add(value),
      );

      final count = await sync.sync(
        apply: (value) async {
          applied.add(value['cursor'] as String);
          expect(saved.length, applied.length - 1);
        },
      );

      expect(count, 2);
      expect(applied, ['cursor-one', 'cursor-two']);
      expect(saved, ['cursor-one', 'cursor-two']);
      expect(requested.first.queryParameters, isEmpty);
      expect(requested[1].queryParameters['cursor'], 'cursor-one');
    },
  );

  test('does not advance cursor when applying a page fails', () async {
    final saved = <String>[];
    final client = MockClient(
      (_) async => http.Response(jsonEncode(page(cursor: 'cursor-next')), 200),
    );
    final api = ApiService(
      client: client,
      tokenReader: () async => 'test-token',
      baseUrl: 'https://example.test',
    );
    final sync = DeltaSyncService(
      api,
      cursorReader: () async => 'cursor-before',
      cursorWriter: (value) async => saved.add(value),
    );

    await expectLater(
      sync.sync(apply: (_) async => throw StateError('local store failed')),
      throwsStateError,
    );
    expect(saved, isEmpty);
  });

  test('rejects malformed pages without advancing cursor', () async {
    final saved = <String>[];
    final client = MockClient((_) async => http.Response('{"version":1}', 200));
    final api = ApiService(
      client: client,
      tokenReader: () async => 'test-token',
      baseUrl: 'https://example.test',
    );
    final sync = DeltaSyncService(
      api,
      cursorReader: () async => null,
      cursorWriter: (value) async => saved.add(value),
    );

    await expectLater(
      sync.sync(apply: (_) async {}),
      throwsA(isA<ApiException>()),
    );
    expect(saved, isEmpty);
  });

  test('validates the page limit', () async {
    final api = ApiService(
      tokenReader: () async => 'test-token',
      baseUrl: 'https://example.test',
    );
    final sync = DeltaSyncService(
      api,
      cursorReader: () async => null,
      cursorWriter: (_) async {},
    );
    await expectLater(
      sync.sync(apply: (_) async {}, maxPages: 0),
      throwsArgumentError,
    );
  });
}

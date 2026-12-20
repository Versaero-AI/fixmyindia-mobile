import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fixmyindia_mobile/feed_cache.dart';

void main() {
  late Directory directory;
  late FeedCache cache;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('fixmyindia-feed-cache-');
    cache = FeedCache(directory: directory);
  });

  tearDown(() async {
    if (await directory.exists()) await directory.delete(recursive: true);
  });

  test('persists and restores a public feed for its location', () async {
    final posts = [
      {'id': 'p1', 'description': 'Broken streetlight', 'status': 'active'},
      {'id': 'p2', 'description': 'Open drain', 'status': 'active'},
    ];
    await cache.save(posts, state: 'Odisha', district: 'Nayagarh');

    expect(await cache.load(state: 'Odisha', district: 'Nayagarh'), posts);
  });

  test(
    'normalizes location keys but keeps different locations separate',
    () async {
      await cache.save(
        [
          {'id': 'p1'},
        ],
        state: ' Odisha ',
        district: 'Nayagarh',
      );

      expect(await cache.load(state: 'odisha', district: 'nayagarh'), [
        {'id': 'p1'},
      ]);
      expect(await cache.load(state: 'Odisha', district: 'Khordha'), isNull);
    },
  );

  test('returns null for corrupt cache files', () async {
    final path = await cache.load(state: 'Odisha');
    expect(path, isNull);

    final file = File(
      '${directory.path}/public-feed-${_hashForTest('odisha|')}.json',
    );
    await directory.create(recursive: true);
    await file.writeAsString('{not json');
    expect(await cache.load(state: 'Odisha'), isNull);
  });

  test('limits cached rows to the configured maximum', () async {
    final posts = List.generate(
      FeedCache.maxRecords + 20,
      (i) => {'id': 'p$i'},
    );
    await cache.save(posts);
    final restored = await cache.load();
    expect(restored, hasLength(FeedCache.maxRecords));
  });

  test('delta fallback is active-only and respects selected location', () {
    final rows = [
      {
        'id': 'p1',
        'state': 'Odisha',
        'district': 'Nayagarh',
        'status': 'active',
      },
      {
        'id': 'p2',
        'state': 'Odisha',
        'district': 'Khordha',
        'status': 'active',
      },
      {
        'id': 'p3',
        'state': 'Odisha',
        'district': 'Nayagarh',
        'status': 'removed',
      },
    ];

    final fallback = FeedCache.deltaFallbackForLocation(
      rows,
      state: ' odisha ',
      district: 'NAYAGARH',
    );

    expect(fallback.map((row) => row['id']), ['p1']);
  });

  test(
    'replacing an existing feed snapshot keeps the new cache readable',
    () async {
      await cache.save([
        {'id': 'old'},
      ], state: 'Odisha');
      await cache.save([
        {'id': 'new'},
      ], state: 'Odisha');

      expect(await cache.load(state: 'Odisha'), [
        {'id': 'new'},
      ]);
    },
  );
}

int _hashForTest(String value) {
  var hash = 0x811c9dc5;
  for (final unit in value.codeUnits) {
    hash = ((hash ^ unit) * 0x01000193) & 0xffffffff;
  }
  return hash;
}

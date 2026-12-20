import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fixmyindia_mobile/delta_sync_store.dart';

Map<String, dynamic> delta({
  List<Map<String, dynamic>> posts = const [],
  List<Map<String, dynamic>> comments = const [],
  List<Map<String, dynamic>> notifications = const [],
  Map<String, dynamic>? profile,
}) => {
  'posts': posts,
  'comments': comments,
  'notifications': notifications,
  'profile': profile,
};

void main() {
  late Directory root;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('fixmyindia-delta-');
  });
  tearDown(() async {
    if (await root.exists()) await root.delete(recursive: true);
  });

  test(
    'commits resource rows and cursor together and merges retries by ID',
    () async {
      final store = DeltaSyncStore(scope: 'account-a', directory: root);
      await store.commitPage(
        delta(
          posts: [
            {'id': 'p1', 'description': 'first', 'updatedAt': '2026-01-01'},
          ],
          notifications: [
            {'id': 'n1', 'message': 'hello'},
          ],
        ),
        'cursor-1',
      );
      await store.commitPage(
        delta(
          posts: [
            {'id': 'p1', 'description': 'updated', 'updatedAt': '2026-01-02'},
            {'id': 'p2', 'description': 'second'},
          ],
          notifications: [
            {'id': 'n1', 'deleted': true},
            {'id': 'n2', 'message': 'new'},
          ],
          profile: {'id': 'u1', 'displayName': 'User'},
        ),
        'cursor-2',
      );
      expect(await store.readCursor(), 'cursor-2');
      expect((await store.readRows('posts')).map((row) => row['id']), [
        'p1',
        'p2',
      ]);
      expect((await store.readRows('posts')).first['description'], 'updated');
      expect((await store.readRows('notifications')).map((row) => row['id']), [
        'n2',
      ]);
      expect((await store.readProfile())?['id'], 'u1');
    },
  );

  test(
    'cached comments are scoped to a post and sorted oldest first',
    () async {
      final store = DeltaSyncStore(scope: 'comment-cache', directory: root);
      await store.commitPage(
        delta(
          comments: [
            {
              'id': 'c2',
              'postId': 'p1',
              'text': 'second',
              'createdAt': '2026-01-02',
            },
            {
              'id': 'c3',
              'postId': 'p2',
              'text': 'other post',
              'createdAt': '2026-01-03',
            },
            {
              'id': 'c1',
              'postId': 'p1',
              'text': 'first',
              'createdAt': '2026-01-01',
            },
          ],
        ),
        'comments-cursor',
      );
      final cached = await store.readCommentsForPost('p1');
      expect(cached.map((row) => row['id']), ['c1', 'c2']);
      expect(await store.readCommentsForPost('p2'), hasLength(1));
    },
  );

  test('account scopes cannot read another account data', () async {
    final a = DeltaSyncStore(scope: 'a', directory: root);
    final b = DeltaSyncStore(scope: 'b', directory: root);
    await a.commitPage(
      delta(
        posts: [
          {'id': 'private-a'},
        ],
      ),
      'cursor-a',
    );
    expect(await b.readCursor(), isNull);
    expect(await b.readRows('posts'), isEmpty);
  });

  test('bounds rows per resource and rejects oversized pages without cursor advance', () async {
    final store = DeltaSyncStore(scope: 'bounded-large', directory: root);
    final rows = List.generate(
      DeltaSyncStore.maxRowsPerResource + 20,
      (i) => {'id': 'p$i', 'description': 'row'},
    );
    await store.commitPage(delta(posts: rows), 'cursor-ok');
    expect(
      (await store.readRows('posts')).length,
      DeltaSyncStore.maxRowsPerResource,
    );
    final huge = List.generate(
      DeltaSyncStore.maxRowsPerResource,
      (i) => {'id': 'x$i', 'description': 'z' * 12000},
    );
    final oversizedStore = DeltaSyncStore(scope: 'oversized', directory: root);
    await expectLater(
      oversizedStore.commitPage(delta(posts: huge), 'cursor-bad'),
      throwsA(isA<FileSystemException>()),
    );
    expect(await oversizedStore.readCursor(), isNull);
  });
}

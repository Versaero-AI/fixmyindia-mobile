import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fixmyindia_mobile/durable_action_queue.dart';

void main() {
  late Directory root;
  late DurableActionQueue queue;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('fmi-outbox-');
    queue = DurableActionQueue(directory: root);
  });

  tearDown(() async {
    if (await root.exists()) await root.delete(recursive: true);
  });

  test(
    'pending action survives a new queue instance and retains exact payload',
    () async {
      await queue.put(
        requestId: 'request-1',
        scope: 'chat:user-1:conversation-1',
        kind: 'text-message',
        payload: {'ciphertext': 'opaque-encrypted-payload'},
      );

      final restored = await DurableActionQueue(directory: root)
          .find(scope: 'chat:user-1:conversation-1', kind: 'text-message');
      expect(restored?['requestId'], 'request-1');
      expect(
        (restored?['payload'] as Map)['ciphertext'],
        'opaque-encrypted-payload',
      );
      expect((restored?['payload'] as Map).containsKey('text'), isFalse);
    },
  );

  test('scopes keep different users and destinations isolated', () async {
    await queue.put(
      requestId: 'request-a',
      scope: 'comment:user-a:post-1',
      kind: 'comment',
      payload: {'text': 'private comment'},
    );
    expect(
      await queue.find(scope: 'comment:user-b:post-1', kind: 'comment'),
      isNull,
    );
    expect(
      await queue.find(scope: 'comment:user-a:post-2', kind: 'comment'),
      isNull,
    );
  });

  test(
    'removing a committed action leaves other pending actions intact',
    () async {
      await queue.put(
        requestId: 'one',
        scope: 'comment:u:p1',
        kind: 'comment',
        payload: {'text': 'one'},
      );
      await queue.put(
        requestId: 'two',
        scope: 'comment:u:p2',
        kind: 'comment',
        payload: {'text': 'two'},
      );
      await queue.remove('one');
      expect(await queue.find(scope: 'comment:u:p1', kind: 'comment'), isNull);
      expect(
        (await queue.find(
          scope: 'comment:u:p2',
          kind: 'comment',
        ))?['requestId'],
        'two',
      );
    },
  );

  test('same request ID is updated rather than duplicated', () async {
    await queue.put(
      requestId: 'same',
      scope: 'comment:u:p',
      kind: 'comment',
      payload: {'text': 'old'},
    );
    await queue.put(
      requestId: 'same',
      scope: 'comment:u:p',
      kind: 'comment',
      payload: {'text': 'new'},
    );
    final rows = await queue.load();
    expect(rows, hasLength(1));
    expect((rows.single['payload'] as Map)['text'], 'new');
  });
}

import 'dart:io';

import 'package:fixmyindia_mobile/durable_action_queue.dart';
import 'package:fixmyindia_mobile/pending_action_reconciler.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory root;
  late DurableActionQueue queue;
  late PendingActionReconciler reconciler;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('fmi-reconcile-');
    queue = DurableActionQueue(directory: root);
    reconciler = PendingActionReconciler(queue);
  });

  tearDown(() async {
    if (await root.exists()) await root.delete(recursive: true);
  });

  Future<void> addAction({
    String requestId = 'request-1',
    String scope = 'comment:user-1:post-1',
  }) => queue.put(
    requestId: requestId,
    scope: scope,
    kind: 'comment',
    payload: const {'text': 'pending'},
  );

  test('removes the exact action after server confirms it committed', () async {
    await addAction();
    final seen = <String>[];

    final removed = await reconciler.reconcile(
      scope: 'comment:user-1:post-1',
      kind: 'comment',
      isCommitted: (id) async {
        seen.add(id);
        return true;
      },
    );

    expect(removed, isTrue);
    expect(seen, ['request-1']);
    expect(
      await queue.find(scope: 'comment:user-1:post-1', kind: 'comment'),
      isNull,
    );
  });

  test('keeps an uncommitted action available for user retry', () async {
    await addAction();

    final removed = await reconciler.reconcile(
      scope: 'comment:user-1:post-1',
      kind: 'comment',
      isCommitted: (_) async => false,
    );

    expect(removed, isFalse);
    expect(
      (await queue.find(
        scope: 'comment:user-1:post-1',
        kind: 'comment',
      ))?['requestId'],
      'request-1',
    );
  });

  test('keeps the action when the status lookup fails', () async {
    await addAction();

    final removed = await reconciler.reconcile(
      scope: 'comment:user-1:post-1',
      kind: 'comment',
      isCommitted: (_) async => throw const SocketException('offline'),
    );

    expect(removed, isFalse);
    expect(
      (await queue.find(
        scope: 'comment:user-1:post-1',
        kind: 'comment',
      ))?['requestId'],
      'request-1',
    );
  });

  test('never probes an action under another account or destination', () async {
    await addAction();
    var probed = false;

    final removed = await reconciler.reconcile(
      scope: 'comment:user-2:post-1',
      kind: 'comment',
      isCommitted: (_) async {
        probed = true;
        return true;
      },
    );

    expect(removed, isFalse);
    expect(probed, isFalse);
    expect(
      (await queue.find(
        scope: 'comment:user-1:post-1',
        kind: 'comment',
      ))?['requestId'],
      'request-1',
    );
  });
}

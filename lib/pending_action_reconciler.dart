import 'durable_action_queue.dart';

/// Clears an outbox record only when the server confirms that the exact
/// request ID is already committed. Network failures leave it available for a
/// user initiated retry through the existing idempotent POST endpoint.
class PendingActionReconciler {
  PendingActionReconciler(this.queue);

  final DurableActionQueue queue;

  Future<bool> reconcile({
    required String scope,
    required String kind,
    required Future<bool> Function(String requestId) isCommitted,
  }) async {
    final action = await queue.find(scope: scope, kind: kind);
    if (action == null) return false;
    final requestId = action['requestId']?.toString();
    if (requestId == null || requestId.isEmpty) return false;
    try {
      if (!await isCommitted(requestId)) return false;
    } catch (_) {
      // A failed lookup is ambiguous. Keep the durable action for explicit
      // retry; its server idempotency key prevents duplicate writes.
      return false;
    }
    await queue.remove(requestId);
    return true;
  }
}

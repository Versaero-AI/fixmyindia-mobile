import 'dart:async';

import 'package:flutter/widgets.dart';

import 'realtime_service.dart';

/// Local invalidation bus for mutations completed in this app. The server
/// socket remains the cross-device source; this covers immediate local writes.
final ValueNotifier<int> appDataRevision = ValueNotifier<int>(0);

void notifyAppDataChanged() => appDataRevision.value++;

/// Reuses the authenticated app-wide socket to invalidate visible screens.
/// Events are coalesced so a burst of related notifications causes one GET,
/// not a thundering herd of duplicate requests.
mixin RealtimeRefreshMixin<T extends StatefulWidget> on State<T> {
  StreamSubscription<Map<String, dynamic>>? _realtimeRefreshSubscription;
  Timer? _realtimeRefreshDebounce;

  void _onLocalDataChanged() {
    if (!mounted) return;
    _realtimeRefreshDebounce?.cancel();
    _realtimeRefreshDebounce = Timer(const Duration(milliseconds: 120), () {
      if (mounted) onRealtimeRefresh();
    });
  }

  void startRealtimeRefresh() {
    appDataRevision.addListener(_onLocalDataChanged);
    _realtimeRefreshSubscription ??= realtime.events.listen((event) {
      if (!shouldRefreshForRealtimeEvent(event)) return;
      _realtimeRefreshDebounce?.cancel();
      _realtimeRefreshDebounce = Timer(const Duration(milliseconds: 350), () {
        if (mounted) onRealtimeRefresh();
      });
    });
  }

  /// Screens opt in only to domains that can affect their current data.
  /// Transport acknowledgements, heartbeats and unrelated events never trigger
  /// HTTP reloads.
  bool shouldRefreshForRealtimeEvent(Map<String, dynamic> event) =>
      event['type'] == 'domain_invalidation' &&
      event['domain'] is String &&
      (event['domain'] as String).isNotEmpty;

  /// Override in a screen with its own data reload operation.
  void onRealtimeRefresh() {}

  @override
  void dispose() {
    _realtimeRefreshDebounce?.cancel();
    appDataRevision.removeListener(_onLocalDataChanged);
    _realtimeRefreshSubscription?.cancel();
    super.dispose();
  }
}

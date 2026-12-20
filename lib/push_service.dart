import 'dart:async';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:uuid/uuid.dart';

import 'api_service.dart';

/// Optional Firebase Cloud Messaging integration. It stays dormant until the
/// Firebase app identifiers are supplied as dart-defines at build time.
class PushService {
  static const _apiKey = String.fromEnvironment('FIREBASE_API_KEY');
  static const _appId = String.fromEnvironment('FIREBASE_APP_ID');
  static const _senderId = String.fromEnvironment(
    'FIREBASE_MESSAGING_SENDER_ID',
  );
  static const _projectId = String.fromEnvironment('FIREBASE_PROJECT_ID');
  static const _iosBundleId = String.fromEnvironment('FIREBASE_IOS_BUNDLE_ID');
  static const _storage = FlutterSecureStorage();
  static const _uuid = Uuid();

  final _events = StreamController<bool>.broadcast();
  StreamSubscription<String>? _tokenSubscription;
  StreamSubscription<RemoteMessage>? _messageSubscription;
  StreamSubscription<RemoteMessage>? _openedSubscription;
  String? _deviceId;
  bool _initialized = false;
  bool _available = false;

  Stream<bool> get events => _events.stream;
  bool get isConfigured =>
      _apiKey.isNotEmpty &&
      _appId.isNotEmpty &&
      _senderId.isNotEmpty &&
      _projectId.isNotEmpty;

  Future<bool> initialize() async {
    if (_initialized) return _available;
    _initialized = true;
    if (!isConfigured) return false;
    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(
          options: FirebaseOptions(
            apiKey: _apiKey,
            appId: _appId,
            messagingSenderId: _senderId,
            projectId: _projectId,
            iosBundleId: _iosBundleId.isEmpty ? null : _iosBundleId,
          ),
        );
      }
      await FirebaseMessaging.instance.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
      final profile = await api.get('/users/me');
      if (profile is! Map || profile['id'] is! String) {
        _initialized = false;
        return false;
      }
      final userId = profile['id'] as String;
      final storageKey = 'fixmyindia_device_id_$userId';
      _deviceId = await _storage.read(key: storageKey);
      if (_deviceId == null || _deviceId!.isEmpty) {
        _deviceId = _uuid.v4();
        await _storage.write(key: storageKey, value: _deviceId);
      }
      await _registerDevice();
      final token = await FirebaseMessaging.instance.getToken();
      if (token != null && token.isNotEmpty) await _registerToken(token);
      _tokenSubscription = FirebaseMessaging.instance.onTokenRefresh.listen((
        token,
      ) {
        unawaited(_registerToken(token));
      });
      _messageSubscription = FirebaseMessaging.onMessage.listen(
        (_) => _events.add(false),
      );
      _openedSubscription = FirebaseMessaging.onMessageOpenedApp.listen(
        (_) => _events.add(true),
      );
      final initial = await FirebaseMessaging.instance.getInitialMessage();
      if (initial != null) _events.add(true);
      _available = true;
      return true;
    } catch (_) {
      // Missing platform services/credentials must never prevent the core app
      // from starting. Retry a configured integration on the next resume.
      _initialized = false;
      return false;
    }
  }

  Future<void> _registerDevice() async {
    final id = _deviceId;
    if (id == null) return;
    await api.post('/devices/register', {
      'deviceId': id,
      'clientId': 'fixmyindia-mobile',
      'deviceLabel': Platform.isAndroid
          ? 'Android phone'
          : Platform.isIOS
          ? 'iPhone'
          : 'Mobile device',
      'capabilities': {
        'realtime': true,
        'push': true,
        'platform': Platform.operatingSystem,
      },
    });
  }

  Future<void> _registerToken(String token) async {
    final id = _deviceId;
    if (id == null || token.isEmpty) return;
    try {
      await api.post('/devices/push-token', {
        'deviceId': id,
        'pushToken': token,
        'platform': Platform.isIOS ? 'ios' : 'android',
      });
    } catch (_) {}
  }

  Future<void> unregister() async {
    final id = _deviceId;
    if (id == null) return;
    try {
      await api.post('/devices/unregister', {'deviceId': id});
    } catch (_) {}
    await _tokenSubscription?.cancel();
    _tokenSubscription = null;
    await _messageSubscription?.cancel();
    _messageSubscription = null;
    await _openedSubscription?.cancel();
    _openedSubscription = null;
    _deviceId = null;
    _initialized = false;
    _available = false;
  }

  Future<void> dispose() async {
    await _tokenSubscription?.cancel();
    await _messageSubscription?.cancel();
    await _openedSubscription?.cancel();
    await _events.close();
  }
}

final pushService = PushService();

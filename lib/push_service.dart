import 'dart:async';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:uuid/uuid.dart';

import 'api_service.dart';

/// Optional Firebase Cloud Messaging integration. Android identifiers fall
/// back to the registered Firebase app; dart-defines can override them.
class PushService {
  static const _apiKey = String.fromEnvironment(
    'FIREBASE_API_KEY',
    defaultValue: 'AIzaSyDhs-jP3nfanK-nzyloOlMQ3cedBLrfWg4',
  );
  static const _appId = String.fromEnvironment(
    'FIREBASE_APP_ID',
    defaultValue: '1:900155428203:android:b11ce2fe2e0e22b618d02e',
  );
  static const _senderId = String.fromEnvironment(
    'FIREBASE_MESSAGING_SENDER_ID',
    defaultValue: '900155428203',
  );
  static const _projectId = String.fromEnvironment(
    'FIREBASE_PROJECT_ID',
    defaultValue: 'fixmyindia',
  );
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
  int _generation = 0;
  Future<bool>? _initializing;
  Future<void>? _tokenSync;

  Stream<bool> get events => _events.stream;
  bool get isConfigured =>
      (Platform.isAndroid || _iosBundleId.isNotEmpty) &&
      _apiKey.isNotEmpty &&
      _appId.isNotEmpty &&
      _senderId.isNotEmpty &&
      _projectId.isNotEmpty;

  Future<bool> initialize() {
    if (_initialized) {
      return _syncCurrentToken(_generation).then((_) => _available);
    }
    final pending = _initializing;
    if (pending != null) return pending;
    final generation = _generation;
    final task = _initialize(generation);
    _initializing = task;
    return task.whenComplete(() {
      if (identical(_initializing, task)) _initializing = null;
    });
  }

  bool _isCurrent(int generation) => generation == _generation;

  Future<void> _syncCurrentToken(int generation) {
    final pending = _tokenSync;
    if (pending != null) return pending;
    final task = _readAndRegisterCurrentToken(generation);
    _tokenSync = task;
    return task.whenComplete(() {
      if (identical(_tokenSync, task)) _tokenSync = null;
    });
  }

  Future<void> _readAndRegisterCurrentToken(int generation) async {
    if (!_isCurrent(generation) || _deviceId == null) return;
    try {
      final token = await FirebaseMessaging.instance.getToken();
      if (_isCurrent(generation) && token != null && token.isNotEmpty) {
        await _registerToken(token, generation);
      }
    } catch (_) {
      // A later app-resume initialization retries transient token failures.
    }
  }

  Future<bool> _initialize(int generation) async {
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
      if (!_isCurrent(generation)) return false;
      final profile = await api.get('/users/me');
      if (!_isCurrent(generation)) return false;
      if (profile is! Map || profile['id'] is! String) {
        return false;
      }
      final userId = profile['id'] as String;
      final storageKey = 'fixmyindia_device_id_$userId';
      _deviceId = await _storage.read(key: storageKey);
      if (!_isCurrent(generation)) return false;
      if (_deviceId == null || _deviceId!.isEmpty) {
        _deviceId = _uuid.v4();
        await _storage.write(key: storageKey, value: _deviceId);
      }
      if (!_isCurrent(generation)) return false;
      await _registerDevice(generation);
      if (!_isCurrent(generation)) return false;
      final token = await FirebaseMessaging.instance.getToken();
      if (!_isCurrent(generation)) return false;
      if (token != null && token.isNotEmpty) {
        await _registerToken(token, generation);
      }
      if (!_isCurrent(generation)) return false;
      _tokenSubscription = FirebaseMessaging.instance.onTokenRefresh.listen((
        token,
      ) {
        if (_isCurrent(generation)) {
          unawaited(_registerToken(token, generation));
        }
      });
      _messageSubscription = FirebaseMessaging.onMessage.listen(
        (_) => _events.add(false),
      );
      _openedSubscription = FirebaseMessaging.onMessageOpenedApp.listen(
        (_) => _events.add(true),
      );
      final initial = await FirebaseMessaging.instance.getInitialMessage();
      if (initial != null) _events.add(true);
      if (!_isCurrent(generation)) return false;
      _initialized = true;
      _available = true;
      return true;
    } catch (_) {
      // Missing platform services/credentials must never prevent the core app
      // from starting. Retry a configured integration on the next resume.
      if (_isCurrent(generation)) {
        _initialized = false;
        _available = false;
      }
      return false;
    }
  }

  Future<void> _registerDevice(int generation) async {
    final id = _deviceId;
    if (id == null || !_isCurrent(generation)) return;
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

  Future<void> _registerToken(String token, int generation) async {
    final id = _deviceId;
    if (id == null || token.isEmpty || !_isCurrent(generation)) return;
    try {
      await api.post('/devices/push-token', {
        'deviceId': id,
        'pushToken': token,
        'platform': Platform.isIOS ? 'ios' : 'android',
      });
    } catch (_) {}
  }

  Future<void> unregister() async {
    // Invalidate every pending initialization/token-refresh callback first.
    _generation++;
    final id = _deviceId;
    final pending = _initializing;
    if (pending != null) {
      try {
        await pending;
      } catch (_) {}
    }
    await _tokenSubscription?.cancel();
    _tokenSubscription = null;
    await _messageSubscription?.cancel();
    _messageSubscription = null;
    await _openedSubscription?.cancel();
    _openedSubscription = null;
    if (id != null) {
      try {
        await api.post('/devices/unregister', {'deviceId': id});
      } catch (_) {}
    }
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

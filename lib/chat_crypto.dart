import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'api_service.dart';

/// Device-local X25519 identity and AES-256-GCM message encryption.
/// Private material never leaves Android Keystore-backed secure storage.
class ChatCrypto {
  ChatCrypto(this.api);
  final ApiService api;
  static const _storage = FlutterSecureStorage();
  static const _algorithmName = 'X25519-HKDF-SHA256-AES256GCM-v1';
  static const _privateKey = 'fmi_chat_x25519_private_v1';
  static const _publicKey = 'fmi_chat_x25519_public_v1';
  static const _deviceIdKey = 'fmi_chat_device_id_v1';
  final X25519 _exchange = X25519();
  final Hkdf _hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);
  final AesGcm _cipher = AesGcm.with256bits();

  Future<void> ensureRegistered() async {
    var private = await _storage.read(key: _privateKey);
    var public = await _storage.read(key: _publicKey);
    var deviceId = await _storage.read(key: _deviceIdKey);
    if (private == null || public == null || deviceId == null) {
      final seed = List<int>.generate(32, (_) => Random.secure().nextInt(256));
      final pair = await _exchange.newKeyPairFromSeed(seed);
      final pub = await pair.extractPublicKey();
      private = base64Encode(seed);
      public = base64Encode(pub.bytes);
      deviceId = base64UrlEncode(
        List<int>.generate(18, (_) => Random.secure().nextInt(256)),
      );
      await _storage.write(key: _privateKey, value: private);
      await _storage.write(key: _publicKey, value: public);
      await _storage.write(key: _deviceIdKey, value: deviceId);
    }
    final existing = await api.get('/users/keys/me?limit=100&offset=0');
    final registered =
        existing is List &&
        existing.any(
          (k) =>
              k is Map &&
              k['deviceId'] == deviceId &&
              k['algorithm'] == _algorithmName &&
              k['publicKey'] == public,
        );
    if (!registered) {
      await api.post('/users/keys', {
        'publicKey': public,
        'algorithm': _algorithmName,
        'deviceId': deviceId,
      });
    }
  }

  Future<String> get myPublicKey async =>
      (await _storage.read(key: _publicKey)) ??
      (throw StateError('Chat key is not registered'));

  Future<SecretKey> _conversationKey(
    String conversationId,
    String peerPublicKey,
  ) async {
    await ensureRegistered();
    final privateBytes = base64Decode((await _storage.read(key: _privateKey))!);
    final pair = await _exchange.newKeyPairFromSeed(privateBytes);
    final peer = SimplePublicKey(
      base64Decode(peerPublicKey),
      type: KeyPairType.x25519,
    );
    final shared = await _exchange.sharedSecretKey(
      keyPair: pair,
      remotePublicKey: peer,
    );
    return _hkdf.deriveKey(
      secretKey: shared,
      nonce: utf8.encode('FixMyIndia-chat-v1'),
      info: utf8.encode(conversationId),
    );
  }

  Future<String> encrypt(
    String conversationId,
    String peerPublicKey,
    String plaintext,
  ) async {
    final key = await _conversationKey(conversationId, peerPublicKey);
    final box = await _cipher.encrypt(
      utf8.encode(plaintext),
      secretKey: key,
      aad: utf8.encode(conversationId),
    );
    return jsonEncode({
      'v': 1,
      'alg': _algorithmName,
      'nonce': base64Encode(box.nonce),
      'ciphertext': base64Encode(box.cipherText),
      'mac': base64Encode(box.mac.bytes),
    });
  }

  Future<String> decrypt(
    String conversationId,
    String peerPublicKey,
    String payload,
  ) async {
    final value = jsonDecode(payload);
    if (value is! Map || value['v'] != 1 || value['alg'] != _algorithmName)
      throw const FormatException('Unsupported encrypted message format');
    final key = await _conversationKey(conversationId, peerPublicKey);
    final box = SecretBox(
      base64Decode(value['ciphertext'] as String),
      nonce: base64Decode(value['nonce'] as String),
      mac: Mac(base64Decode(value['mac'] as String)),
    );
    return utf8.decode(
      await _cipher.decrypt(
        box,
        secretKey: key,
        aad: utf8.encode(conversationId),
      ),
    );
  }
}

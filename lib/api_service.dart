import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;

class ApiException implements Exception {
  const ApiException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;
  @override
  String toString() => message;
}

class ApiService {
  ApiService({
    http.Client? client,
    Future<String?> Function()? tokenReader,
    String? baseUrl,
    Future<void> Function()? tokenClearer,
  }) : _tokenClearer = tokenClearer ?? _clearStoredSession,
       _client = client ?? http.Client(),
       _tokenReader =
           tokenReader ?? (() => _secureStorage.read(key: _tokenKey)),
       _baseUrl = baseUrl ?? ApiService.baseUrl;
  // Official FMI endpoint is built into the app so citizens never need
  // to enter infrastructure details during first launch.
  static const String baseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://160.250.205.83',
  );
  static const String _tokenKey = 'fixmyindia_access_token';
  static const String _apiBaseUrlKey = 'fixmyindia_api_base_url';
  static const String _realtimeCursorKey = 'fixmyindia_realtime_cursor';
  static const String _deltaSyncCursorKey = 'fixmyindia_delta_sync_cursor';
  final http.Client _client;
  final Future<String?> Function() _tokenReader;
  String _baseUrl;
  String get apiBaseUrl => _baseUrl;

  void configureBaseUrl(String value) {
    final normalized = value.trim().replaceFirst(RegExp(r'/+$'), '');
    if (!isSecureApiBaseUrl(normalized)) {
      throw const ApiException('Enter a valid HTTPS API address.');
    }
    _baseUrl = normalized;
  }

  static Future<String?> readSavedBaseUrl() =>
      _secureStorage.read(key: _apiBaseUrlKey);

  static Future<void> saveBaseUrl(String value) => _secureStorage.write(
    key: _apiBaseUrlKey,
    value: value.trim().replaceFirst(RegExp(r'/+$'), ''),
  );
  static const FlutterSecureStorage _secureStorage = FlutterSecureStorage();
  static Future<void> _clearStoredSession() async {
    await _secureStorage.delete(key: _tokenKey);
    await _secureStorage.delete(key: _realtimeCursorKey);
    await _secureStorage.delete(key: _deltaSyncCursorKey);
  }

  final Future<void> Function() _tokenClearer;
  final StreamController<void> _authExpired =
      StreamController<void>.broadcast();
  bool _expiryEmitted = false;
  Stream<void> get authExpired => _authExpired.stream;

  static bool isSecureApiBaseUrl(String value) {
    final uri = Uri.tryParse(value.trim());
    return uri != null &&
        uri.hasAuthority &&
        uri.scheme.toLowerCase() == 'https' &&
        uri.host.isNotEmpty &&
        uri.userInfo.isEmpty &&
        !uri.hasQuery &&
        !uri.hasFragment;
  }

  bool get isConfigured => isSecureApiBaseUrl(_baseUrl);
  Future<String?> readToken() => _tokenReader();
  Future<void> saveToken(String token) async {
    // A newly authenticated account must never inherit another account's
    // replay position.
    await _secureStorage.delete(key: _realtimeCursorKey);
    await _secureStorage.delete(key: _deltaSyncCursorKey);
    await _secureStorage.write(key: _tokenKey, value: token);
    _expiryEmitted = false;
  }

  Future<String?> readRealtimeCursor() =>
      _secureStorage.read(key: _realtimeCursorKey);

  Future<void> saveRealtimeCursor(String eventId) async {
    if (eventId.isEmpty) {
      await _secureStorage.delete(key: _realtimeCursorKey);
      return;
    }
    await _secureStorage.write(key: _realtimeCursorKey, value: eventId);
  }

  Future<String?> readDeltaSyncCursor() =>
      _secureStorage.read(key: _deltaSyncCursorKey);

  Future<void> saveDeltaSyncCursor(String cursor) async {
    if (cursor.isEmpty) return;
    await _secureStorage.write(key: _deltaSyncCursorKey, value: cursor);
  }

  Future<void> logout() async {
    await _tokenClearer();
  }

  Future<void> _expireSession() async {
    if (_expiryEmitted) return;
    _expiryEmitted = true;
    try {
      await _tokenClearer();
    } finally {
      if (!_authExpired.isClosed) _authExpired.add(null);
    }
  }

  Uri _uri(String path) {
    if (!isConfigured)
      throw const ApiException(
        'The API address has not been configured for this build.',
      );
    final normalizedBase = _baseUrl.endsWith('/')
        ? _baseUrl.substring(0, _baseUrl.length - 1)
        : _baseUrl;
    return Uri.parse('$normalizedBase$path');
  }

  Future<Map<String, String>> _headers({bool json = true}) async {
    final headers = <String, String>{};
    if (json) headers['Content-Type'] = 'application/json';
    final token = await readToken();
    if (token != null && token.isNotEmpty)
      headers['Authorization'] = 'Bearer $token';
    return headers;
  }

  dynamic _decode(http.Response response) {
    if (response.statusCode == 401) unawaited(_expireSession());
    return decodeResponse(response);
  }

  static dynamic decodeResponse(http.Response response) {
    dynamic body;
    try {
      body = response.body.isEmpty ? null : jsonDecode(response.body);
    } on FormatException {
      body = null;
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final message = body is Map && body['error'] is String
          ? body['error'] as String
          : 'Request failed (${response.statusCode}). Please try again.';
      throw ApiException(message, statusCode: response.statusCode);
    }
    return body;
  }

  Future<dynamic> get(String path) async {
    try {
      return _decode(await _client.get(_uri(path), headers: await _headers()));
    } on SocketException {
      throw const ApiException(
        'Could not reach FixMyIndia. Check your connection.',
      );
    } on http.ClientException {
      throw const ApiException('Network request failed. Please try again.');
    }
  }

  Future<Uint8List> getBytes(String path) async {
    try {
      final response = await _client.get(
        _uri(path),
        headers: await _headers(json: false),
      );
      if (response.statusCode == 401) unawaited(_expireSession());
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw ApiException(
          'Could not load private evidence (${response.statusCode}).',
          statusCode: response.statusCode,
        );
      }
      return response.bodyBytes;
    } on SocketException {
      throw const ApiException(
        'Could not load evidence. Check your connection.',
      );
    } on http.ClientException {
      throw const ApiException('Evidence request failed. Please try again.');
    }
  }

  Future<dynamic> post(String path, Map<String, dynamic> payload) async {
    try {
      return _decode(
        await _client.post(
          _uri(path),
          headers: await _headers(),
          body: jsonEncode(payload),
        ),
      );
    } on SocketException {
      throw const ApiException(
        'Could not reach FixMyIndia. Check your connection.',
      );
    } on http.ClientException {
      throw const ApiException('Network request failed. Please try again.');
    }
  }

  Future<dynamic> patch(String path, Map<String, dynamic> payload) async {
    try {
      return _decode(
        await _client.patch(
          _uri(path),
          headers: await _headers(),
          body: jsonEncode(payload),
        ),
      );
    } on SocketException {
      throw const ApiException(
        'Could not reach FixMyIndia. Check your connection.',
      );
    } on http.ClientException {
      throw const ApiException('Network request failed. Please try again.');
    }
  }

  Future<dynamic> delete(String path) async {
    try {
      return _decode(
        await _client.delete(_uri(path), headers: await _headers()),
      );
    } on SocketException {
      throw const ApiException(
        'Could not reach FixMyIndia. Check your connection.',
      );
    } on http.ClientException {
      throw const ApiException('Network request failed. Please try again.');
    }
  }

  Future<int> unreadNotificationCount() async {
    final value = await get('/notifications/count');
    return value is Map && value['unread'] is num
        ? (value['unread'] as num).toInt()
        : 0;
  }

  Future<void> markNotificationsRead([List<String>? ids]) async {
    await post(
      '/notifications/mark-read',
      ids == null ? const {} : {'ids': ids},
    );
  }

  Future<void> followUser(String userId) async =>
      post('/follow/$userId', const {});
  Future<void> unfollowUser(String userId) async => delete('/follow/$userId');
  Future<dynamic> updateProfile(Map<String, dynamic> changes) =>
      patch('/users/me', changes);
  Future<Map<String, dynamic>> checkUsername(String username) async {
    final value = await get(
      '/users/check-username?username=${Uri.encodeQueryComponent(username)}',
    );
    if (value is! Map)
      throw const ApiException('Could not check username availability.');
    return Map<String, dynamic>.from(value);
  }

  Future<dynamic> startConversation(String userId) =>
      post('/chat/conversations', {'userId': userId});

  Future<String> requestWebSocketTicket() async {
    final result = await post('/users/ws-ticket', const {});
    if (result is! Map || result['ticket'] is! String)
      throw const ApiException(
        'The realtime service returned an invalid ticket.',
      );
    return result['ticket'] as String;
  }

  Future<void> requestOtp(String phone) async =>
      post('/auth/request-otp', {'phone': phone});
  Future<Map<String, dynamic>> verifyOtp(
    String phone,
    String otp, {
    String? username,
  }) async {
    final result = await post('/auth/verify-otp', {
      'phone': phone,
      'otp': otp,
      if (username != null && username.trim().isNotEmpty)
        'username': username.trim().toLowerCase(),
    });
    if (result is! Map<String, dynamic> || result['token'] is! String)
      throw const ApiException(
        'The server returned an invalid login response.',
      );
    await saveToken(result['token'] as String);
    return result;
  }

  Future<List<dynamic>> fetchPosts({
    String? state,
    String? district,
    bool following = false,
    bool loadAllPages = false,
    int maxRecords = 500,
  }) async {
    final path = following ? '/posts/following' : '/posts';
    final pageSize = loadAllPages && !following ? 100 : 50;
    final recordLimit = loadAllPages && !following
        ? maxRecords.clamp(pageSize, 1000).toInt()
        : pageSize;
    final collected = <dynamic>[];

    while (true) {
      final query = <String, String>{
        'sort': 'recent',
        'limit': pageSize.toString(),
        'offset': collected.length.toString(),
      };
      if (state != null && state.trim().isNotEmpty) {
        query['state'] = state.trim();
      }
      if (district != null && district.trim().isNotEmpty) {
        query['district'] = district.trim();
      }

      final result = await get('$path?${Uri(queryParameters: query).query}');
      if (result is! List) {
        throw const ApiException(
          'The issue feed returned an unexpected response.',
        );
      }
      collected.addAll(result);
      if (result.length < pageSize || collected.length >= recordLimit) {
        return collected.length > recordLimit
            ? collected.sublist(0, recordLimit)
            : collected;
      }
    }
  }

  Future<List<dynamic>> fetchUserPosts(String userId) async {
    final result = await get('/posts/user/$userId?limit=50&offset=0');
    if (result is List) return result;
    throw const ApiException(
      'The profile reports returned an unexpected response.',
    );
  }

  Future<Map<String, dynamic>> fetchPlatformConfig() async {
    final result = await get('/platform/config');
    if (result is! Map) {
      throw const ApiException(
        'The platform configuration response was invalid.',
      );
    }
    return Map<String, dynamic>.from(result);
  }

  Future<Map<String, dynamic>?> fetchKyc() async {
    try {
      final result = await get('/users/kyc');
      return result is Map<String, dynamic> ? result : null;
    } on ApiException catch (e) {
      if (e.statusCode == 404) return null;
      rethrow;
    }
  }

  Future<Map<String, dynamic>> submitKyc({
    required String docType,
    required String docNumber,
    required String fullName,
    required File document,
  }) async {
    final request = http.MultipartRequest('POST', _uri('/users/kyc'));
    request.headers.addAll(await _headers(json: false));
    request.fields.addAll({
      'docType': docType,
      'docNumber': docNumber,
      'fullName': fullName,
    });
    request.files.add(await http.MultipartFile.fromPath('file', document.path));
    try {
      final body = _decode(
        await http.Response.fromStream(await request.send()),
      );
      if (body is! Map<String, dynamic>)
        throw const ApiException('Invalid KYC response.');
      return body;
    } on SocketException {
      throw const ApiException('Could not submit KYC. Check your connection.');
    }
  }

  Future<String> uploadPrivateAudio(File audio) async {
    final request = http.MultipartRequest(
      'POST',
      _uri('/storage/upload?visibility=private'),
    );
    request.headers.addAll(await _headers(json: false));
    request.files.add(
      await http.MultipartFile.fromPath(
        'file',
        audio.path,
        filename: 'voice-report.m4a',
      ),
    );
    try {
      final response = await http.Response.fromStream(await request.send());
      final body = _decode(response);
      if (body is! Map || body['uploadId'] is! String) {
        throw const ApiException('The audio upload response was incomplete.');
      }
      return body['uploadId'] as String;
    } on SocketException {
      throw const ApiException(
        'Could not upload the recording. Check your connection.',
      );
    } on http.ClientException {
      throw const ApiException('Audio upload failed. Please try again.');
    }
  }

  Future<String> uploadPrivateEvidence(File file) async {
    final request = http.MultipartRequest(
      'POST',
      _uri('/storage/upload?visibility=private'),
    );
    request.headers.addAll(await _headers(json: false));
    request.files.add(
      await http.MultipartFile.fromPath(
        'file',
        file.path,
        filename: file.uri.pathSegments.isEmpty
            ? 'case-evidence.jpg'
            : file.uri.pathSegments.last,
      ),
    );
    try {
      final response = await http.Response.fromStream(await request.send());
      final body = _decode(response);
      if (body is! Map || body['uploadId'] is! String) {
        throw const ApiException(
          'The evidence upload response was incomplete.',
        );
      }
      return body['uploadId'] as String;
    } on SocketException {
      throw const ApiException(
        'Could not upload evidence. Check your connection.',
      );
    } on http.ClientException {
      throw const ApiException('Evidence upload failed. Please try again.');
    }
  }

  Future<String> uploadPublicImage(
    File image, {
    required String uploadRequestId,
  }) async {
    final sourceBytes = await image.readAsBytes();
    final decoded = img.decodeImage(sourceBytes);
    if (decoded == null)
      throw const ApiException(
        'This photo format could not be read. Choose a JPG or PNG photo.',
      );
    final bounded = decoded.width > 1800 || decoded.height > 1800
        ? img.copyResize(
            decoded,
            width: decoded.width >= decoded.height ? 1800 : null,
            height: decoded.height > decoded.width ? 1800 : null,
            interpolation: img.Interpolation.average,
          )
        : decoded;
    final jpegBytes = img.encodeJpg(bounded, quality: 86);
    final request = http.MultipartRequest(
      'POST',
      _uri(
        '/storage/upload?visibility=public&uploadRequestId=${Uri.encodeQueryComponent(uploadRequestId)}',
      ),
    );
    request.headers.addAll(await _headers(json: false));
    request.files.add(
      http.MultipartFile.fromBytes('file', jpegBytes, filename: 'report.jpg'),
    );
    try {
      final response = await http.Response.fromStream(await request.send());
      final body = _decode(response);
      if (body is! Map || body['path'] is! String)
        throw const ApiException('The image upload response was incomplete.');
      return body['path'] as String;
    } on SocketException {
      throw const ApiException(
        'Could not upload the image. Check your connection.',
      );
    } on http.ClientException {
      throw const ApiException('Image upload failed. Please try again.');
    }
  }

  /// Uploads a public post attachment without transcoding it. GIF animation
  /// and MP4 video bytes are preserved; the backend verifies the real file type.
  Future<String> uploadPublicMedia(
    File file, {
    required String uploadRequestId,
  }) async {
    final extension = file.uri.pathSegments.last.split('.').last.toLowerCase();
    final allowed = {'gif', 'mp4', 'm4v', 'jpg', 'jpeg', 'png', 'webp'};
    if (!allowed.contains(extension)) {
      throw const ApiException('Choose a GIF, video, or supported image file.');
    }
    final request = http.MultipartRequest(
      'POST',
      _uri(
        '/storage/upload?visibility=public&uploadRequestId=${Uri.encodeQueryComponent(uploadRequestId)}',
      ),
    );
    request.headers.addAll(await _headers(json: false));
    request.files.add(
      await http.MultipartFile.fromPath(
        'file',
        file.path,
        filename: file.uri.pathSegments.last,
      ),
    );
    try {
      final response = await http.Response.fromStream(await request.send());
      final body = _decode(response);
      if (body is! Map || body['path'] is! String) {
        throw const ApiException('The media upload response was incomplete.');
      }
      return body['path'] as String;
    } on SocketException {
      throw const ApiException(
        'Could not upload media. Check your connection.',
      );
    } on http.ClientException {
      throw const ApiException('Media upload failed. Please try again.');
    }
  }

  /// Upload an FMI-camera MP4 directly to ImageKit, then register it with
  /// the backend so the report API receives a normal authorised /files path.
  Future<String> uploadIssueVideo(
    File video, {
    required String uploadRequestId,
    required Map<String, dynamic> evidenceMetadata,
  }) async {
    final size = await video.length();
    if (size <= 0 || size > 50 * 1024 * 1024) {
      throw const ApiException('Video must be between 1 byte and 50 MB.');
    }
    final auth = await get('/storage/imagekit-auth');
    if (auth is! Map ||
        [
          'token',
          'signature',
          'publicKey',
          'expire',
        ].any((k) => auth[k] == null)) {
      throw const ApiException('ImageKit upload authorization was incomplete.');
    }
    final request = http.MultipartRequest(
      'POST',
      Uri.parse('https://upload.imagekit.io/api/v1/files/upload'),
    );
    request.fields.addAll({
      'publicKey': auth['publicKey'].toString(),
      'token': auth['token'].toString(),
      'signature': auth['signature'].toString(),
      'expire': auth['expire'].toString(),
      'fileName': 'fmi_evidence_${uploadRequestId}.mp4',
      'folder': '/fmi/reports/videos',
      'useUniqueFileName': 'true',
    });
    request.files.add(
      await http.MultipartFile.fromPath(
        'file',
        video.path,
        filename: 'evidence.mp4',
      ),
    );
    try {
      final response = await http.Response.fromStream(await request.send());
      final uploaded = jsonDecode(response.body);
      if (response.statusCode < 200 ||
          response.statusCode >= 300 ||
          uploaded is! Map ||
          uploaded['fileId'] is! String) {
        throw const ApiException(
          'ImageKit could not accept this video. Please retry.',
        );
      }
      final registered = await post('/storage/imagekit-register', {
        'fileId': uploaded['fileId'],
        'uploadRequestId': uploadRequestId,
        'evidenceMetadata': evidenceMetadata,
      });
      if (registered is! Map || registered['path'] is! String) {
        throw const ApiException(
          'The server did not register the uploaded video.',
        );
      }
      return registered['path'] as String;
    } on SocketException {
      throw const ApiException(
        'Could not upload video. Check your connection.',
      );
    } on http.ClientException {
      throw const ApiException('Video upload failed. Please try again.');
    } on FormatException {
      throw const ApiException('ImageKit returned an invalid upload response.');
    }
  }

  Future<Map<String, dynamic>?> findIssueSubmission(
    String clientRequestId,
  ) async {
    final result = await get(
      '/posts/submissions/${Uri.encodeComponent(clientRequestId)}',
    );
    if (result is! Map<String, dynamic> || result['found'] is! bool) {
      throw const ApiException(
        'The server returned an invalid report submission status.',
      );
    }
    if (result['found'] == false) return null;
    final post = result['post'];
    if (post is! Map<String, dynamic>) {
      throw const ApiException(
        'The server returned an invalid reconciled report.',
      );
    }
    return post;
  }

  Future<dynamic> createIssue({
    required String imageUrl,
    List<String> attachments = const [],
    required String description,
    required String category,
    required double latitude,
    required double longitude,
    required String state,
    required String district,
    required bool anonymous,
    required String clientRequestId,
    String? voiceSubmissionId,
    List<Map<String, dynamic>> evidenceMetadata = const [],
    String incidentAddress = '',
    String locationSource = 'gps_captured',
  }) => post('/posts', {
    'imageUrl': imageUrl,
    if (attachments.isNotEmpty) 'attachments': attachments,
    'description': description,
    'category': category,
    'lat': latitude,
    'lng': longitude,
    'state': state,
    'district': district,
    'isAnonymous': anonymous,
    'clientRequestId': clientRequestId,
    if (voiceSubmissionId != null) 'voiceSubmissionId': voiceSubmissionId,
    if (evidenceMetadata.isNotEmpty) 'evidenceMetadata': evidenceMetadata,
    if (incidentAddress.isNotEmpty) 'incidentAddress': incidentAddress,
    'locationSource': locationSource,
  });
}

late ApiService api = ApiService();

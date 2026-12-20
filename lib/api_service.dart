import 'dart:convert';
import 'dart:io';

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
  ApiService({http.Client? client}) : _client = client ?? http.Client();
  static const String baseUrl = String.fromEnvironment('API_BASE_URL');
  static const String _tokenKey = 'fixmyindia_access_token';
  final http.Client _client;
  static const FlutterSecureStorage _secureStorage = FlutterSecureStorage();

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

  bool get isConfigured => isSecureApiBaseUrl(baseUrl);
  Future<String?> readToken() => _secureStorage.read(key: _tokenKey);
  Future<void> saveToken(String token) =>
      _secureStorage.write(key: _tokenKey, value: token);
  Future<void> logout() => _secureStorage.delete(key: _tokenKey);

  Uri _uri(String path) {
    if (!isConfigured) {
      throw const ApiException(
        'The API address has not been configured for this build.',
      );
    }
    final normalizedBase = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    return Uri.parse('$normalizedBase$path');
  }

  Future<Map<String, String>> _headers({bool json = true}) async {
    final headers = <String, String>{};
    if (json) headers['Content-Type'] = 'application/json';
    final token = await readToken();
    if (token != null && token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }
    return headers;
  }

  dynamic _decode(http.Response response) => decodeResponse(response);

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
      final response = await _client.get(_uri(path), headers: await _headers());
      return _decode(response);
    } on SocketException {
      throw const ApiException(
        'Could not reach FixMyIndia. Check your connection.',
      );
    } on http.ClientException {
      throw const ApiException('Network request failed. Please try again.');
    }
  }

  Future<dynamic> post(String path, Map<String, dynamic> payload) async {
    try {
      final response = await _client.post(
        _uri(path),
        headers: await _headers(),
        body: jsonEncode(payload),
      );
      return _decode(response);
    } on SocketException {
      throw const ApiException(
        'Could not reach FixMyIndia. Check your connection.',
      );
    } on http.ClientException {
      throw const ApiException('Network request failed. Please try again.');
    }
  }

  Future<String> requestWebSocketTicket() async {
    final result = await post('/users/ws-ticket', const {});
    if (result is! Map || result['ticket'] is! String) {
      throw const ApiException(
        'The realtime service returned an invalid ticket.',
      );
    }
    return result['ticket'] as String;
  }

  Future<void> requestOtp(String phone) async {
    await post('/auth/request-otp', {'phone': phone});
  }

  Future<Map<String, dynamic>> verifyOtp(String phone, String otp) async {
    final result = await post('/auth/verify-otp', {'phone': phone, 'otp': otp});
    if (result is! Map<String, dynamic> || result['token'] is! String) {
      throw const ApiException(
        'The server returned an invalid login response.',
      );
    }
    await saveToken(result['token'] as String);
    return result;
  }

  Future<List<dynamic>> fetchPosts({String? state, String? district}) async {
    final query = <String, String>{
      'sort': 'recent',
      'limit': '50',
      'offset': '0',
    };
    if (state != null && state.trim().isNotEmpty) query['state'] = state.trim();
    if (district != null && district.trim().isNotEmpty)
      query['district'] = district.trim();
    final result = await get('/posts?${Uri(queryParameters: query).query}');
    if (result is List) return result;
    throw const ApiException('The issue feed returned an unexpected response.');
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
      final response = await http.Response.fromStream(await request.send());
      final body = _decode(response);
      if (body is! Map<String, dynamic>)
        throw const ApiException('Invalid KYC response.');
      return body;
    } on SocketException {
      throw const ApiException('Could not submit KYC. Check your connection.');
    }
  }

  Future<String> uploadPublicImage(File image) async {
    // Gallery providers can return PNG/WebP or platform-specific source files.
    // Normalise the pixels to a real JPEG before upload so the backend's strict
    // MIME, extension and magic-byte checks all agree. Metadata is not copied.
    final sourceBytes = await image.readAsBytes();
    final decoded = img.decodeImage(sourceBytes);
    if (decoded == null) {
      throw const ApiException(
        'This photo format could not be read. Choose a JPG or PNG photo.',
      );
    }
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
      _uri('/storage/upload?visibility=public'),
    );
    request.headers.addAll(await _headers(json: false));
    request.files.add(
      http.MultipartFile.fromBytes('file', jpegBytes, filename: 'report.jpg'),
    );
    try {
      final streamed = await request.send();
      final response = await http.Response.fromStream(streamed);
      final body = _decode(response);
      if (body is! Map || body['path'] is! String) {
        throw const ApiException('The image upload response was incomplete.');
      }
      return body['path'] as String;
    } on SocketException {
      throw const ApiException(
        'Could not upload the image. Check your connection.',
      );
    } on http.ClientException {
      throw const ApiException('Image upload failed. Please try again.');
    }
  }

  Future<dynamic> createIssue({
    required String imageUrl,
    required String description,
    required String category,
    required double latitude,
    required double longitude,
    required String state,
    required String district,
    required bool anonymous,
  }) {
    return post('/posts', {
      'imageUrl': imageUrl,
      'description': description,
      'category': category,
      'lat': latitude,
      'lng': longitude,
      'state': state,
      'district': district,
      'isAnonymous': anonymous,
    });
  }
}

final api = ApiService();

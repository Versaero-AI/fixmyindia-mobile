import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

class ReportDraft {
  const ReportDraft({
    required this.category,
    required this.description,
    required this.imagePath,
    required this.latitude,
    required this.longitude,
    required this.state,
    required this.district,
    required this.anonymous,
    required this.clientRequestId,
    this.submissionPending = false,
    this.voiceSubmissionId,
    this.uploadedPublicPath,
  });

  final String category;
  final String description;
  final String imagePath;
  final double latitude;
  final double longitude;
  final String state;
  final String district;
  final bool anonymous;
  final String clientRequestId;
  final bool submissionPending;
  final String? voiceSubmissionId;
  final String? uploadedPublicPath;

  Map<String, dynamic> toJson() => {
    'version': 1,
    'category': category,
    'description': description,
    'imagePath': imagePath,
    'latitude': latitude,
    'longitude': longitude,
    'state': state,
    'district': district,
    'anonymous': anonymous,
    'clientRequestId': clientRequestId,
    'submissionPending': submissionPending,
    if (voiceSubmissionId != null) 'voiceSubmissionId': voiceSubmissionId,
    if (uploadedPublicPath != null) 'uploadedPublicPath': uploadedPublicPath,
  };
}

/// Stores one private, on-device report draft. Drafts are never uploaded until
/// the user explicitly submits the report.
class ReportDraftStore {
  ReportDraftStore({Directory? directory}) : _directory = directory;

  final Directory? _directory;
  static const int maxDraftBytes = 12 * 1024 * 1024;

  Future<Directory> _root() async {
    final root = _directory ?? await getApplicationSupportDirectory();
    final drafts = Directory('${root.path}/report-drafts');
    await drafts.create(recursive: true);
    return drafts;
  }

  Future<File> _metadataFile() async =>
      File('${(await _root()).path}/current.json');

  Future<void> save({
    required String category,
    required String description,
    required File image,
    required double latitude,
    required double longitude,
    required String state,
    required String district,
    required bool anonymous,
    required String clientRequestId,
    bool submissionPending = false,
    String? voiceSubmissionId,
    String? uploadedPublicPath,
  }) async {
    final bytes = await image.length();
    if (bytes <= 0 || bytes > maxDraftBytes) {
      throw const FileSystemException(
        'Report photo is too large to save as a draft.',
      );
    }
    final root = await _root();
    final imageTarget = File('${root.path}/evidence.jpg');
    final imageTemp = File('${root.path}/evidence.tmp');
    await imageTemp.writeAsBytes(await image.readAsBytes(), flush: true);
    if (await imageTarget.exists()) await imageTarget.delete();
    await imageTemp.rename(imageTarget.path);

    final draft = ReportDraft(
      category: category,
      description: description,
      imagePath: imageTarget.path,
      latitude: latitude,
      longitude: longitude,
      state: state,
      district: district,
      anonymous: anonymous,
      clientRequestId: clientRequestId,
      submissionPending: submissionPending,
      voiceSubmissionId: voiceSubmissionId,
      uploadedPublicPath: uploadedPublicPath,
    );
    final metadata = await _metadataFile();
    final temp = File('${metadata.path}.tmp');
    await temp.writeAsString(jsonEncode(draft.toJson()), flush: true);
    if (await metadata.exists()) await metadata.delete();
    await temp.rename(metadata.path);
  }

  Future<ReportDraft?> load() async {
    try {
      final metadata = await _metadataFile();
      if (!await metadata.exists() || await metadata.length() > 16 * 1024) {
        return null;
      }
      final decoded = jsonDecode(await metadata.readAsString());
      if (decoded is! Map || decoded['version'] != 1) return null;
      final imagePath = decoded['imagePath'];
      final latitude = decoded['latitude'];
      final longitude = decoded['longitude'];
      if (imagePath is! String || latitude is! num || longitude is! num) {
        return null;
      }
      final expectedImagePath = '${(await _root()).path}/evidence.jpg';
      if (imagePath != expectedImagePath) return null;
      final image = File(imagePath);
      if (!await image.exists() ||
          await image.length() <= 0 ||
          await image.length() > maxDraftBytes) {
        return null;
      }
      return ReportDraft(
        category: decoded['category'] is String
            ? decoded['category'] as String
            : '',
        description: decoded['description'] is String
            ? decoded['description'] as String
            : '',
        imagePath: image.path,
        latitude: latitude.toDouble(),
        longitude: longitude.toDouble(),
        state: decoded['state'] is String ? decoded['state'] as String : '',
        district: decoded['district'] is String
            ? decoded['district'] as String
            : '',
        anonymous: decoded['anonymous'] == true,
        clientRequestId: decoded['clientRequestId'] is String
            ? decoded['clientRequestId'] as String
            : '',
        submissionPending: decoded['submissionPending'] == true,
        uploadedPublicPath: decoded['uploadedPublicPath'] is String
            ? decoded['uploadedPublicPath'] as String
            : null,
        voiceSubmissionId: decoded['voiceSubmissionId'] is String
            ? decoded['voiceSubmissionId'] as String
            : null,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> clear() async {
    try {
      final root = await _root();
      if (await root.exists()) await root.delete(recursive: true);
    } catch (_) {}
  }
}

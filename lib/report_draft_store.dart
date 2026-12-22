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
    this.additionalImagePaths = const [],
    this.uploadedAttachmentPaths = const {},
    this.attachmentUploadRequestIds = const [],
    this.evidenceMetadata = const [],
    this.incidentAddress = '',
    this.locationSource = 'gps_captured',
    this.videoPath,
    this.uploadedVideoPath,
    this.videoUploadRequestId,
    this.videoMetadata,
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
  final List<String> additionalImagePaths;
  final Map<String, String> uploadedAttachmentPaths;
  final List<String> attachmentUploadRequestIds;
  final List<Map<String, dynamic>> evidenceMetadata;
  final String incidentAddress;
  final String locationSource;
  final String? videoPath;
  final String? uploadedVideoPath;
  final String? videoUploadRequestId;
  final Map<String, dynamic>? videoMetadata;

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
    'additionalImagePaths': additionalImagePaths,
    'uploadedAttachmentPaths': uploadedAttachmentPaths,
    'attachmentUploadRequestIds': attachmentUploadRequestIds,
    'evidenceMetadata': evidenceMetadata,
    'incidentAddress': incidentAddress,
    'locationSource': locationSource,
    if (videoPath != null) 'videoPath': videoPath,
    if (uploadedVideoPath != null) 'uploadedVideoPath': uploadedVideoPath,
    if (videoUploadRequestId != null)
      'videoUploadRequestId': videoUploadRequestId,
    if (videoMetadata != null) 'videoMetadata': videoMetadata,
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
    List<File> additionalImages = const [],
    Map<String, String> uploadedAttachmentPaths = const {},
    List<String> attachmentUploadRequestIds = const [],
    List<Map<String, dynamic>> evidenceMetadata = const [],
    String incidentAddress = '',
    String locationSource = 'gps_captured',
    File? additionalVideo,
    String? uploadedVideoPath,
    String? videoUploadRequestId,
    Map<String, dynamic>? videoMetadata,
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

    if (attachmentUploadRequestIds.isNotEmpty &&
        attachmentUploadRequestIds.length != additionalImages.length) {
      throw const FileSystemException(
        'Attachment upload identities must match the photo count.',
      );
    }
    if (additionalImages.length > 7) {
      throw const FileSystemException('A report can contain at most 8 photos.');
    }
    if (evidenceMetadata.isNotEmpty &&
        evidenceMetadata.length != additionalImages.length + 1) {
      throw const FileSystemException(
        'Evidence metadata must match the primary and additional photos.',
      );
    }
    if (!const {
      'gps_captured',
      'user_corrected_address',
      'map_selected',
    }.contains(locationSource)) {
      throw const FileSystemException('Invalid incident location source.');
    }
    final attachmentDir = Directory('${root.path}/attachments');
    if (await attachmentDir.exists())
      await attachmentDir.delete(recursive: true);
    await attachmentDir.create(recursive: true);
    final copiedAttachmentPaths = <String>[];
    for (var i = 0; i < additionalImages.length; i++) {
      final source = additionalImages[i];
      final size = await source.length();
      if (size <= 0 || size > maxDraftBytes) {
        throw const FileSystemException(
          'An additional report photo is too large.',
        );
      }
      final target = File('${attachmentDir.path}/evidence_$i.jpg');
      await target.writeAsBytes(await source.readAsBytes(), flush: true);
      copiedAttachmentPaths.add(target.path);
    }
    String? copiedVideoPath;
    if (additionalVideo != null) {
      final videoBytes = await additionalVideo.length();
      if (videoBytes <= 0 || videoBytes > 50 * 1024 * 1024) {
        throw const FileSystemException(
          'Report video exceeds the 50 MB draft limit.',
        );
      }
      final videoTarget = File('${attachmentDir.path}/evidence_video.mp4');
      await videoTarget.writeAsBytes(
        await additionalVideo.readAsBytes(),
        flush: true,
      );
      copiedVideoPath = videoTarget.path;
    }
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
      additionalImagePaths: copiedAttachmentPaths,
      uploadedAttachmentPaths: {
        for (var i = 0; i < additionalImages.length; i++)
          if (uploadedAttachmentPaths.containsKey(additionalImages[i].path))
            copiedAttachmentPaths[i]:
                uploadedAttachmentPaths[additionalImages[i].path]!,
      },
      attachmentUploadRequestIds: attachmentUploadRequestIds,
      evidenceMetadata: evidenceMetadata,
      incidentAddress: incidentAddress,
      locationSource: locationSource,
      videoPath: copiedVideoPath,
      uploadedVideoPath: uploadedVideoPath,
      videoUploadRequestId: videoUploadRequestId,
      videoMetadata: videoMetadata,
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
      final attachmentPaths = decoded['additionalImagePaths'] is List
          ? (decoded['additionalImagePaths'] as List)
                .whereType<String>()
                .toList()
          : <String>[];
      if (attachmentPaths.length > 7) return null;
      final evidence = decoded['evidenceMetadata'];
      if (evidence is List &&
          evidence.isNotEmpty &&
          evidence.length != attachmentPaths.length + 1)
        return null;
      final uploadIds = decoded['attachmentUploadRequestIds'];
      if (uploadIds is List &&
          uploadIds.isNotEmpty &&
          uploadIds.length != attachmentPaths.length)
        return null;
      final source = decoded['locationSource'];
      if (source is String &&
          !const {
            'gps_captured',
            'user_corrected_address',
            'map_selected',
          }.contains(source))
        return null;
      for (final path in attachmentPaths) {
        if (!path.startsWith('${(await _root()).path}/attachments/'))
          return null;
        final attachment = File(path);
        if (!await attachment.exists() ||
            await attachment.length() <= 0 ||
            await attachment.length() > maxDraftBytes)
          return null;
      }
      String? videoPath;
      final storedVideoPath = decoded['videoPath'];
      if (storedVideoPath is String) {
        final expectedVideoPath =
            '${(await _root()).path}/attachments/evidence_video.mp4';
        if (storedVideoPath != expectedVideoPath) return null;
        final video = File(storedVideoPath);
        if (!await video.exists() ||
            await video.length() <= 0 ||
            await video.length() > 50 * 1024 * 1024)
          return null;
        videoPath = storedVideoPath;
      }
      final uploaded = <String, String>{};
      if (decoded['uploadedAttachmentPaths'] is Map) {
        (decoded['uploadedAttachmentPaths'] as Map).forEach((key, value) {
          if (key is String && value is String) uploaded[key] = value;
        });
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
        additionalImagePaths: attachmentPaths,
        uploadedAttachmentPaths: uploaded,
        attachmentUploadRequestIds:
            decoded['attachmentUploadRequestIds'] is List
            ? (decoded['attachmentUploadRequestIds'] as List)
                  .whereType<String>()
                  .take(7)
                  .toList()
            : const [],
        evidenceMetadata: decoded['evidenceMetadata'] is List
            ? (decoded['evidenceMetadata'] as List)
                  .whereType<Map>()
                  .map((item) => Map<String, dynamic>.from(item))
                  .take(8)
                  .toList()
            : const [],
        incidentAddress: decoded['incidentAddress'] is String
            ? decoded['incidentAddress'] as String
            : '',
        locationSource: decoded['locationSource'] is String
            ? decoded['locationSource'] as String
            : 'gps_captured',
        videoPath: videoPath,
        uploadedVideoPath: decoded['uploadedVideoPath'] is String
            ? decoded['uploadedVideoPath'] as String
            : null,
        videoUploadRequestId: decoded['videoUploadRequestId'] is String
            ? decoded['videoUploadRequestId'] as String
            : null,
        videoMetadata: decoded['videoMetadata'] is Map
            ? Map<String, dynamic>.from(decoded['videoMetadata'] as Map)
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

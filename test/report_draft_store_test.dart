import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fixmyindia_mobile/report_draft_store.dart';

void main() {
  late Directory directory;
  late File image;
  late ReportDraftStore store;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp(
      'fixmyindia-report-draft-',
    );
    image = File('${directory.path}/source.jpg');
    await image.writeAsBytes([0xff, 0xd8, 0xff, 0xd9]);
    store = ReportDraftStore(directory: Directory('${directory.path}/app'));
  });

  tearDown(() async {
    if (await directory.exists()) await directory.delete(recursive: true);
  });

  test('saves and restores report details and a private image copy', () async {
    await store.save(
      category: 'Road damage',
      description: 'Large pothole near the school gate',
      image: image,
      latitude: 20.123,
      longitude: 85.456,
      state: 'Odisha',
      district: 'Nayagarh',
      anonymous: true,
      clientRequestId: '00000000-0000-4000-8000-000000000001',
      submissionPending: true,
      voiceSubmissionId: 'voice-1',
      uploadedPublicPath: '/files/already-uploaded.jpg',
    );

    final draft = await store.load();
    expect(draft, isNotNull);
    expect(draft!.category, 'Road damage');
    expect(draft.description, 'Large pothole near the school gate');
    expect(draft.latitude, 20.123);
    expect(draft.longitude, 85.456);
    expect(draft.state, 'Odisha');
    expect(draft.district, 'Nayagarh');
    expect(draft.anonymous, isTrue);
    expect(draft.voiceSubmissionId, 'voice-1');
    expect(draft.clientRequestId, '00000000-0000-4000-8000-000000000001');
    expect(draft.submissionPending, isTrue);
    expect(draft.uploadedPublicPath, '/files/already-uploaded.jpg');
    expect(await File(draft.imagePath).exists(), isTrue);
  });

  test(
    'preserves a recorded video, ImageKit path and GPS metadata in a draft',
    () async {
      final video = File('${directory.path}/clip.mp4');
      await video.writeAsBytes(List<int>.filled(1024, 7));
      final metadata = {
        'latitude': 20.2961,
        'longitude': 85.8245,
        'gpsAddress': 'Bhubaneswar, Odisha',
        'capturedAt': '2026-12-22T10:05:00.000Z',
      };
      await store.save(
        category: 'Road damage',
        description: 'Road flooding',
        image: image,
        additionalVideo: video,
        uploadedVideoPath: '/files/ik_video.mp4',
        videoUploadRequestId: '00000000-0000-4000-8000-000000000009',
        videoMetadata: metadata,
        latitude: 20.2961,
        longitude: 85.8245,
        state: 'Odisha',
        district: 'Khordha',
        anonymous: true,
        clientRequestId: '00000000-0000-4000-8000-000000000008',
      );
      final draft = await store.load();
      expect(draft, isNotNull);
      expect(draft!.uploadedVideoPath, '/files/ik_video.mp4');
      expect(
        draft.videoUploadRequestId,
        '00000000-0000-4000-8000-000000000009',
      );
      expect(draft.videoMetadata, metadata);
      expect(draft.videoPath, endsWith('/attachments/evidence_video.mp4'));
      expect(await File(draft.videoPath!).length(), 1024);
    },
  );

  test('ordinary saved drafts are not marked for submission replay', () async {
    await store.save(
      category: 'Water',
      description: 'A saved draft only',
      image: image,
      latitude: 20,
      longitude: 85,
      state: 'Odisha',
      district: 'Puri',
      anonymous: true,
      clientRequestId: '00000000-0000-4000-8000-000000000003',
    );

    final draft = await store.load();
    expect(draft, isNotNull);
    expect(draft!.submissionPending, isFalse);
  });

  test('returns null when no draft exists', () async {
    expect(await store.load(), isNull);
  });

  test('clears draft metadata and private image', () async {
    await store.save(
      category: 'Water',
      description: 'Water leak near the bus stop',
      image: image,
      latitude: 20,
      longitude: 85,
      state: 'Odisha',
      district: 'Puri',
      anonymous: false,
      clientRequestId: '00000000-0000-4000-8000-000000000002',
    );
    await store.clear();
    expect(await store.load(), isNull);
  });
  test(
    'preserves per-photo GPS metadata and independent incident location',
    () async {
      final extra = File('${directory.path}/extra.jpg');
      await extra.writeAsBytes([0xff, 0xd8, 0xff, 0xd9]);
      final metadata = [
        {
          'latitude': 20.2961,
          'longitude': 85.8245,
          'gpsAddress': 'Bhubaneswar, Odisha',
          'capturedAt': '2026-12-21T10:00:00.000Z',
        },
        {
          'latitude': 20.3010,
          'longitude': 85.8300,
          'gpsAddress': 'Bhubaneswar, Odisha',
          'capturedAt': '2026-12-21T10:05:00.000Z',
        },
      ];

      await store.save(
        category: 'Road damage',
        description: 'Pothole near junction',
        image: image,
        additionalImages: [extra],
        latitude: 20.3100,
        longitude: 85.8400,
        state: 'Odisha',
        district: 'Khordha',
        anonymous: true,
        clientRequestId: '00000000-0000-4000-8000-000000000004',
        evidenceMetadata: metadata,
        incidentAddress: 'Near Unit 4, Bhubaneswar',
        locationSource: 'map_selected',
      );

      final draft = await store.load();
      expect(draft, isNotNull);
      expect(draft!.latitude, 20.3100);
      expect(draft.longitude, 85.8400);
      expect(draft.incidentAddress, 'Near Unit 4, Bhubaneswar');
      expect(draft.locationSource, 'map_selected');
      expect(draft.evidenceMetadata, metadata);
      expect(draft.additionalImagePaths, hasLength(1));
      expect(await File(draft.additionalImagePaths.single).exists(), isTrue);
    },
  );

  test('preserves per-photo upload identities and uploaded paths across draft copies', () async {
    final first = File('${directory.path}/first.jpg');
    final second = File('${directory.path}/second.jpg');
    await first.writeAsBytes([0xff, 0xd8, 0xff, 0xd9]);
    await second.writeAsBytes([0xff, 0xd8, 0xff, 0xd9]);

    await store.save(
      category: 'Road',
      description: 'Pothole',
      image: image,
      additionalImages: [first, second],
      latitude: 20,
      longitude: 85,
      state: 'Odisha',
      district: 'Khordha',
      anonymous: true,
      clientRequestId: '00000000-0000-4000-8000-000000000007',
      uploadedAttachmentPaths: {
        first.path: '/uploads/first.jpg',
        second.path: '/uploads/second.jpg',
      },
      attachmentUploadRequestIds: [
        'upload-stable-first',
        'upload-stable-second',
      ],
    );

    final draft = await store.load();
    expect(draft, isNotNull);
    expect(draft!.attachmentUploadRequestIds, [
      'upload-stable-first',
      'upload-stable-second',
    ]);
    expect(draft.uploadedAttachmentPaths, {
      draft.additionalImagePaths[0]: '/uploads/first.jpg',
      draft.additionalImagePaths[1]: '/uploads/second.jpg',
    });
  });

  test(
    'rejects a draft whose attachment path escapes its private folder',
    () async {
      await store.save(
        category: 'Water',
        description: 'Leak',
        image: image,
        latitude: 20,
        longitude: 85,
        state: 'Odisha',
        district: 'Puri',
        anonymous: false,
        clientRequestId: '00000000-0000-4000-8000-000000000005',
      );
      final metadataFile = File(
        '${directory.path}/app/report-drafts/current.json',
      );
      final decoded =
          jsonDecode(await metadataFile.readAsString()) as Map<String, dynamic>;
      decoded['additionalImagePaths'] = ['/tmp/outside-evidence.jpg'];
      await metadataFile.writeAsString(jsonEncode(decoded));
      expect(await store.load(), isNull);
    },
  );
  test('rejects draft metadata that does not match the photo count', () async {
    expect(
      () => store.save(
        category: 'Road',
        description: 'Pothole',
        image: image,
        latitude: 20.2,
        longitude: 85.8,
        state: 'Odisha',
        district: 'Khordha',
        anonymous: true,
        clientRequestId: '00000000-0000-4000-8000-000000000006',
        evidenceMetadata: [
          {
            'latitude': 20.2,
            'longitude': 85.8,
            'gpsAddress': 'Odisha',
            'capturedAt': '2026-12-21T10:00:00Z',
          },
          {
            'latitude': 20.3,
            'longitude': 85.9,
            'gpsAddress': 'Odisha',
            'capturedAt': '2026-12-21T10:01:00Z',
          },
        ],
      ),
      throwsA(isA<FileSystemException>()),
    );
  });
}

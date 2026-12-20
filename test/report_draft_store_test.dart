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
}

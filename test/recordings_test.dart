import 'dart:io';

import 'package:blackbox/recordings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('reserves 1 GB and estimates recording time from each profile', () {
    final e = SpaceEstimate()..freeBytes = 11000000000;
    expect(remainingText(e.remaining(Quality.hd30)), '약 5시간 33분 남음');
    expect(remainingText(e.remaining(Quality.fhd30)), '약 2시간 46분 남음');
    expect(remainingText(e.remaining(Quality.fhd60)), '약 1시간 51분 남음');
    e.freeBytes = 400000000;
    expect(e.remaining(Quality.hd30), Duration.zero);
  });

  test(
    'observations only affect the chosen profile and ignore short clips',
    () {
      final e = SpaceEstimate()..freeBytes = 1120000000;
      e.observe(Quality.fhd30, 120000000, const Duration(seconds: 60));
      e.observe(Quality.fhd30, 1000, const Duration(seconds: 1));
      expect(e.remaining(Quality.fhd30), const Duration(minutes: 1));
      expect(e.remaining(Quality.hd30), const Duration(minutes: 4));
      expect(e.remaining(Quality.fhd60), const Duration(seconds: 80));
    },
  );

  test(
    'same timestamp does not overwrite a recording; empty files are rejected',
    () async {
      final root = await Directory.systemTemp.createTemp('blackbox-test-');
      addTearDown(() => root.delete(recursive: true));
      final store = RecordingStore()..folder = root;
      final time = DateTime(2026, 12, 1, 23, 59);
      final input = File('${root.path}/capture.tmp');
      for (final b in [1, 2]) {
        await input.writeAsBytes([b]);
        await store.save(
          input.path,
          time,
          Quality.hd30,
          const Duration(seconds: 2),
        );
      }
      await input.create();
      await expectLater(
        store.save(input.path, time, Quality.hd30, Duration.zero),
        throwsA(isA<FileSystemException>()),
      );
      final clips = await store.clips();
      expect(clips, hasLength(2));
      expect(
        clips.map((c) => c.file.readAsBytesSync().first),
        unorderedEquals([1, 2]),
      );
    },
  );
}

import 'dart:async';

import 'package:blackbox/main.dart';
import 'package:blackbox/recorder.dart';
import 'package:blackbox/recordings.dart';
import 'package:camera/camera.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _Store extends RecordingStore {
  Quality saved = Quality.fhd30;
  final files = <String>[];
  Completer<void>? saving;
  @override
  Future<Quality> init() async => saved;
  @override
  Future<void> remember(Quality quality) async {
    saved = quality;
  }

  @override
  Future<void> refresh() async {
    space.freeBytes ??= 11000000000;
  }

  @override
  Future<void> save(
    String path,
    DateTime started,
    Quality q,
    Duration duration,
  ) async {
    files.add(path);
    await saving?.future;
  }
}

class _Camera extends CameraController {
  _Camera()
    : super(
        const CameraDescription(
          name: 'rear',
          lensDirection: CameraLensDirection.back,
          sensorOrientation: 90,
        ),
        ResolutionPreset.veryHigh,
      );
  int starts = 0;
  @override
  Future<void> initialize() async {
    value = value.copyWith(
      isInitialized: true,
      previewSize: const Size(1920, 1080),
    );
  }

  @override
  Widget buildPreview() => const ColoredBox(color: Color(0xff525762));
  @override
  Future<void> startVideoRecording({
    onLatestImageAvailable? onAvailable,
    bool enablePersistentRecording = true,
  }) async {
    starts++;
  }

  @override
  Future<XFile> stopVideoRecording() async => XFile('$starts.mp4');
}

class _Hardware extends RearCamera {
  bool awake = false;
  @override
  Future<List<Quality>> supported() async => Quality.values;
  @override
  CameraController create(Quality q) => _Camera();
  @override
  Future<void> keepAwake(bool on) async {
    awake = on;
  }
}

void main() {
  late _Store store;
  late _Hardware hardware;
  late Recorder cam;
  void setupRecorder() {
    store = _Store();
    hardware = _Hardware();
    cam = Recorder(store, hardware);
  }
  testWidgets(
    'quality controls update time, lock during capture, and survive resume',
    (tester) async {
      setupRecorder();
      await tester.binding.setSurfaceSize(const Size(740, 340));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(BlackBox(recorder: cam));
      await tester.pumpAndSettle();
      expect(find.text('약 2시간 46분 남음'), findsOneWidget);
      await tester.tap(find.text('FHD 30'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('FHD · 60 fps'));
      await tester.pumpAndSettle();
      expect(find.text('약 1시간 51분 남음'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('녹화 시작'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('FHD 60'));
      await tester.pump();
      expect(find.text('HD · 30 fps'), findsNothing);
      expect(hardware.awake, isTrue);
      await cam.suspend();
      await cam.resume();
      await tester.binding.setSurfaceSize(const Size(320, 620));
      await tester.pumpAndSettle();
      expect(store.files, hasLength(1));
      expect(cam.phase, Phase.ready);
      expect(cam.quality, Quality.fhd60);
      expect(hardware.awake, isFalse);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    },
  );

  testWidgets('stop requested during a split does not start another file', (
    tester,
  ) async {
    setupRecorder();
    await cam.initialize();
    await cam.start();
    store.saving = Completer<void>();
    await tester.pump(const Duration(minutes: 1));
    expect(cam.phase, Phase.saving);
    final stop = cam.stop();
    store.saving!.complete();
    await stop;
    expect(cam.phase, Phase.ready);
    expect((cam.camera as _Camera).starts, 1);
    expect(store.files, ['1.mp4']);
    expect(hardware.awake, isFalse);
    cam.dispose();
    await tester.pump();
  });

  testWidgets('low storage finalizes capture and prevents another start', (
    tester,
  ) async {
    setupRecorder();
    await cam.initialize();
    await Future.wait([cam.start(), cam.start()]);
    store.space.freeBytes = 1001000000;
    await cam.refresh();
    await cam.start();
    expect(cam.phase, Phase.ready);
    expect(store.files, ['1.mp4']);
    expect(hardware.awake, isFalse);
    cam.dispose();
    await tester.pump();
  });
}

import 'package:blackbox/main.dart';
import 'package:blackbox/recorder.dart';
import 'package:blackbox/recordings.dart';
import 'package:camera/camera.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('camera → MP4 segments → library → playback', (tester) async {
    final cam = Recorder(RecordingStore(), RearCamera());
    await tester.pumpWidget(BlackBox(recorder: cam));
    Future<void> waitFor(bool Function() condition) async {
      final deadline = DateTime.now().add(const Duration(seconds: 25));
      while (!condition()) {
        await tester.pump(const Duration(milliseconds: 200));
        if (cam.problem != null) fail(cam.problem!);
        if (DateTime.now().isAfter(deadline)) fail('Timeout: ${cam.phase}');
      }
      await tester.pump();
    }

    await waitFor(() => cam.phase == Phase.ready);
    expect(find.byType(CameraPreview), findsOneWidget);
    final before = (await cam.store.clips()).map((c) => c.file.path).toSet();
    final initial = cam.quality;
    if (cam.options.length > 1) {
      final other = cam.options.firstWhere((q) => q != initial);
      await tester.tap(find.text(initial.title));
      await tester.pump();
      await tester.tap(find.text('${other.label} · ${other.fps} fps'));
      await waitFor(() => cam.phase == Phase.ready && cam.quality == other);
      expect(cam.remaining!.inSeconds, greaterThan(5));
      await cam.select(initial);
      await tester.pump();
    }
    await tester.tap(find.bySemanticsLabel('녹화 시작'));
    await waitFor(() => cam.recording);
    const split = bool.fromEnvironment('CHECK_SPLIT');
    for (int i = 0; i < (split ? 66 : 4); i++) {
      await tester.pump(const Duration(seconds: 1));
      expect(
        cam.phase,
        anyOf(Phase.recording, Phase.saving),
        reason: cam.problem,
      );
    }
    await waitFor(() => cam.recording);
    await tester.tap(find.bySemanticsLabel('녹화 종료'));
    await waitFor(() => cam.phase == Phase.ready);
    final files = (await cam.store.clips())
        .where((c) => !before.contains(c.file.path))
        .toList();
    expect(files.length, split ? 2 : 1);
    for (final clip in files) {
      final thumb = await clip.preview();
      expect(thumb.image, isNotEmpty);
      expect(thumb.duration.inMilliseconds, greaterThan(500));
      debugPrint(
        'MP4 ${clip.quality.title} ${thumb.duration} ${await clip.file.length()} bytes',
      );
    }
    await tester.tap(find.byTooltip('영상 보관함'));
    await waitFor(() => find.text(files.first.start).evaluate().isNotEmpty);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text(files.first.start));
    await waitFor(() => find.byType(VideoPlayer).evaluate().isNotEmpty);
    final player = tester
        .widget<VideoPlayer>(find.byType(VideoPlayer))
        .controller;
    await waitFor(() => player.value.position.inMilliseconds > 0);
    debugPrint('Playback ${player.value.size}');
    await tester.pumpWidget(const SizedBox.shrink());
    for (final clip in files) {
      await clip.file.delete();
    }
  }, timeout: const Timeout(Duration(minutes: 4)));
}

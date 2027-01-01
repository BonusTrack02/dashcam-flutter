import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'recordings.dart';

enum Phase { loading, ready, starting, recording, saving, suspended, error }

class RearCamera {
  late CameraDescription _lens;

  Future<List<Quality>> supported() async {
    final back = (await availableCameras()).where(
      (c) => c.lensDirection == CameraLensDirection.back,
    );
    if (back.isEmpty) throw CameraException('NoCamera', 'No rear camera');
    _lens = back.firstWhere(
      (c) => c.lensType == CameraLensType.wide,
      orElse: () => back.first,
    );
    final names = await device.invokeListMethod<String>('profiles', _lens.name);
    final modes = Quality.values
        .where((q) => names?.contains(q.name) == true)
        .toList();
    if (modes.isEmpty) {
      throw CameraException('NoProfile', 'No compatible recording mode');
    }
    return modes;
  }

  CameraController create(Quality q) => CameraController(
    _lens,
    q == Quality.hd30 ? ResolutionPreset.high : ResolutionPreset.veryHigh,
    enableAudio: false,
    fps: q.fps,
    videoBitrate: q.bitsPerSecond,
  );

  Future<void> keepAwake(bool on) => WakelockPlus.toggle(enable: on);
}

class Recorder extends ChangeNotifier {
  Recorder(this.store, this.hardware);

  final RecordingStore store;
  final RearCamera hardware;
  final elapsed = ValueNotifier(Duration.zero);
  final _watch = Stopwatch();
  final _part = Stopwatch();
  Phase phase = Phase.loading;
  Quality quality = Quality.fhd30;
  List<Quality> options = [];
  CameraController? camera;
  String? problem;
  String? message;
  bool permissionDenied = false;
  bool libraryReady = false;
  bool _visible = true, _closed = false, _stopRequested = false;
  Timer? _split, _ticker, _spaceTimer;
  late DateTime _started;
  Future<void> _pending = Future.value();

  bool get busy =>
      phase == Phase.loading ||
      phase == Phase.starting ||
      phase == Phase.saving;
  bool get recording => phase == Phase.recording;
  Duration? get remaining => store.space.remaining(quality);
  bool get low => remaining != null && remaining!.inSeconds < 5;
  void _notify() {
    if (!_closed) notifyListeners();
  }

  void _state(Phase next) {
    phase = next;
    _notify();
  }

  void inform(String text) {
    message = text;
    _notify();
  }

  // 카메라 초기화, 파일 전환, 백그라운드 전환을 순서대로 실행한다.
  Future<void> _queue(Future<void> Function() job) {
    _pending = _pending.then((_) async {
      try {
        await job();
      } catch (e) {
        await _fail(e);
      }
    });
    return _pending;
  }

  Future<void> initialize() => _queue(() async {
    if (!_visible || _closed || camera != null) return;
    problem = null;
    permissionDenied = false;
    _state(Phase.loading);
    final preference = await store.init();
    libraryReady = true;
    await store.refresh();
    options = await hardware.supported();
    final target = options.contains(preference)
        ? preference
        : options.contains(Quality.fhd30)
        ? Quality.fhd30
        : options.first;
    await _open(target);
    if (_closed || !_visible) return;
    _spaceTimer?.cancel();
    _spaceTimer = Timer.periodic(const Duration(seconds: 5), (_) => refresh());
  });

  Future<void> _open(Quality q) async {
    await _releaseCamera();
    if (!_visible || _closed) return;
    final next = hardware.create(q);
    camera = next;
    await next.initialize();
    next.addListener(_cameraChanged);
    quality = q;
    _state(Phase.ready);
  }

  void _cameraChanged() {
    if (camera?.value.hasError == true && phase != Phase.error) {
      camera?.removeListener(_cameraChanged);
      _stopRequested = true;
      _queue(() async {
        if (camera != null) {
          throw CameraException('DeviceError', 'Capture interrupted');
        }
      });
    }
  }

  Future<void> select(Quality q) => _queue(() async {
    if (phase != Phase.ready || q == quality || !options.contains(q)) return;
    final previous = quality;
    _state(Phase.loading);
    try {
      await _open(q);
    } on CameraException {
      options = options.where((option) => option != q).toList();
      await _open(previous);
      inform('이 기기에서 ${q.title} 설정을 적용할 수 없어요.');
      return;
    }
    if (!_visible || _closed) return;
    await store.remember(q);
    await store.refresh();
    _notify();
  });

  Future<void> refresh() => _queue(() async {
    if (!_visible || _closed || !libraryReady) return;
    await store.refresh();
    if (recording && low) {
      await _finish();
      inform('저장 공간이 부족해 녹화를 종료했어요.');
    }
    _notify();
  });

  Future<void> start() => _queue(() async {
    if (phase != Phase.ready || !_visible || _closed) return;
    _stopRequested = false;
    _state(Phase.starting);
    await store.refresh();
    if (low || !_visible || _closed) {
      _state(Phase.ready);
      if (low) inform('기기에 1GB 이상의 여유 공간이 필요해요.');
      return;
    }
    await hardware.keepAwake(true);
    await _startPart();
    _watch
      ..reset()
      ..start();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!_closed) elapsed.value = _watch.elapsed;
    });
    _state(Phase.recording);
  });

  Future<void> _startPart() async {
    _started = DateTime.now();
    await camera!.startVideoRecording();
    _part
      ..reset()
      ..start();
    _split = Timer(const Duration(minutes: 1), () => _queue(_rotate));
  }

  Future<void> _savePart() async {
    _split?.cancel();
    _part.stop();
    final video = await camera!.stopVideoRecording();
    await store.save(video.path, _started, quality, _part.elapsed);
  }

  Future<void> _rotate() async {
    if (!recording || _stopRequested) return;
    _state(Phase.saving);
    await _savePart();
    await store.refresh();
    if (_stopRequested || !_visible || _closed || low) {
      await _endSession();
      _state(Phase.ready);
      if (low) inform('저장 공간이 부족해 녹화를 종료했어요.');
      return;
    }
    await _startPart();
    _state(Phase.recording);
  }

  Future<void> stop() {
    _stopRequested = true;
    return _queue(_finish);
  }

  Future<void> _finish() async {
    if (!recording) return;
    _state(Phase.saving);
    await _savePart();
    await _endSession();
    await store.refresh();
    _state(Phase.ready);
  }

  Future<void> _endSession() async {
    _split?.cancel();
    _ticker?.cancel();
    _watch.stop();
    if (!_closed) elapsed.value = Duration.zero;
    try {
      await hardware.keepAwake(false);
    } catch (e) {
      debugPrint('Wake lock: $e');
    }
  }

  Future<void> _releaseCamera() async {
    final old = camera;
    camera = null;
    old?.removeListener(_cameraChanged);
    _notify();
    await old?.dispose();
  }

  Future<void> suspend() {
    _visible = false;
    _stopRequested = true;
    final interrupted =
        recording || phase == Phase.starting || phase == Phase.saving;
    return _queue(() async {
      _spaceTimer?.cancel();
      await _finish();
      await _releaseCamera();
      if (phase != Phase.error) _state(Phase.suspended);
      if (interrupted && !_closed && problem == null) {
        inform('앱이 비활성화되어 녹화를 종료했어요.');
      }
    });
  }

  Future<void> resume() {
    _visible = true;
    return initialize();
  }

  Future<void> _fail(Object error) async {
    debugPrint('Recorder ${phase.name}: $error');
    _spaceTimer?.cancel();
    final code = error is CameraException ? error.code : '';
    permissionDenied =
        code.contains('AccessDenied') || code.contains('AccessRestricted');
    problem = permissionDenied
        ? '후면 카메라 사용 권한이 필요해요.'
        : code == 'NoCamera'
        ? '후면 카메라를 찾을 수 없어요.'
        : code == 'NoProfile'
        ? '지원되는 녹화 화질이 없어요.'
        : phase == Phase.saving
        ? '마지막 영상 저장에 실패했어요.'
        : error is FileSystemException ||
              (error is PlatformException && error.code == 'freeBytes')
        ? '저장 공간을 확인할 수 없어요.'
        : phase == Phase.starting
        ? '녹화를 시작할 수 없어요. 화질을 확인해 주세요.'
        : '카메라 연결이 끊겼어요.';
    _state(Phase.error);
    if (camera?.value.isRecordingVideo == true && _part.isRunning) {
      try {
        await _savePart();
      } catch (e) {
        problem = '마지막 영상 저장에 실패했어요.';
      }
    }
    await _endSession();
    try {
      await _releaseCamera();
    } catch (e) {
      debugPrint('Camera release: $e');
    }
    _notify();
  }

  @override
  void dispose() {
    _closed = true;
    _ticker?.cancel();
    _split?.cancel();
    _spaceTimer?.cancel();
    unawaited(suspend());
    elapsed.dispose();
    super.dispose();
  }
}

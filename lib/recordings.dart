import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const device = MethodChannel('blackbox/device');

enum Quality {
  hd30('HD', 720, 30, 4000000, '용량 절약'),
  fhd30('FHD', 1080, 30, 8000000, '기본'),
  fhd60('FHD', 1080, 60, 12000000, '부드러운 움직임');

  const Quality(
    this.label,
    this.height,
    this.fps,
    this.bitsPerSecond,
    this.hint,
  );
  final String label, hint;
  final int height, fps, bitsPerSecond;
  String get title => '$label $fps';
  String get description => '${height}p · $hint';
}

String two(int n) => n.toString().padLeft(2, '0');

String clockText(Duration d) =>
    '${two(d.inHours)}:${two(d.inMinutes % 60)}:${two(d.inSeconds % 60)}';

String remainingText(Duration? d) {
  if (d == null) return '용량 확인 중';
  if (d.inSeconds == 0) return '저장 공간 부족';
  if (d.inMinutes == 0) return '1분 미만 남음';
  final hours = d.inHours > 0 ? '${d.inHours}시간 ' : '';
  final minutes = d.inMinutes % 60 > 0 ? '${d.inMinutes % 60}분 ' : '';
  return '약 $hours$minutes남음';
}

class SpaceEstimate {
  static const reservedBytes = 1000000000;
  final Map<Quality, double> _rates = {};
  int? freeBytes;

  double rate(Quality q) => _rates[q] ?? q.bitsPerSecond / 8;
  Duration? remaining(Quality q) {
    final free = freeBytes;
    if (free == null) return null;
    return Duration(
      seconds: (math.max(0, free - reservedBytes) / rate(q)).floor(),
    );
  }

  // 짧은 녹화는 초기 키 프레임과 파일 헤더의 영향이 커서 보정에서 제외한다.
  void observe(Quality q, int bytes, Duration duration) {
    if (duration.inSeconds < 10 || bytes <= 0) return;
    final measured = bytes * 1000 / duration.inMilliseconds;
    _rates[q] = _rates[q] == null ? measured : rate(q) * .65 + measured * .35;
  }

  void restore(Quality q, double? value) {
    if (value != null && value.isFinite && value > 0) _rates[q] = value;
  }
}

typedef PreviewData = ({Uint8List image, Duration duration});

class RecordingClip {
  RecordingClip(this.file, this.time, this.quality);
  final File file;
  final DateTime time;
  final Quality quality;
  String get date => '${time.year}. ${two(time.month)}. ${two(time.day)}.';
  String get start =>
      '${two(time.hour)}:${two(time.minute)}:${two(time.second)}';
  Future<PreviewData> preview() async {
    final data = await device.invokeMapMethod<String, dynamic>(
      'thumbnail',
      file.path,
    );
    return (
      image: data!['bytes'] as Uint8List,
      duration: Duration(milliseconds: data['ms'] as int),
    );
  }
}

class RecordingStore {
  final space = SpaceEstimate();
  late final _prefs = SharedPreferencesAsync();
  late Directory folder;

  Future<Quality> init() async {
    final root = await getApplicationSupportDirectory();
    folder = await Directory('${root.path}/recordings').create(recursive: true);
    for (final q in Quality.values) {
      space.restore(q, await _prefs.getDouble('rate.${q.name}'));
    }
    final selected = await _prefs.getString('quality');
    return Quality.values.where((q) => q.name == selected).firstOrNull ??
        Quality.fhd30;
  }

  Future<void> remember(Quality quality) =>
      _prefs.setString('quality', quality.name);

  Future<void> refresh() async {
    final bytes = await device.invokeMethod<int>('freeBytes', folder.path);
    if (bytes == null || bytes < 0) {
      throw const FileSystemException('Storage unavailable');
    }
    space.freeBytes = bytes;
  }

  Future<void> save(
    String path,
    DateTime started,
    Quality q,
    Duration duration,
  ) async {
    final source = File(path);
    final size = await source.length();
    if (size == 0) throw const FileSystemException('Empty recording');
    final name = '${folder.path}/${started.microsecondsSinceEpoch}_${q.name}';
    var dest = '$name.mp4';
    var duplicate = 0;
    while (await File(dest).exists()) {
      dest = '${name}_${++duplicate}.mp4';
    }
    // 카메라 캐시와 앱 전용 저장소는 같은 볼륨에 있어 파일 전체를 복사할 필요가 없다.
    await source.rename(dest);
    space.observe(q, size, duration);
    if (duration.inSeconds >= 10) {
      try {
        await _prefs.setDouble('rate.${q.name}', space.rate(q));
      } on PlatformException {
        // 영상은 이미 저장됐다. 추정치는 이번 실행 동안 메모리에서만 유지한다.
      }
    }
  }

  Future<List<RecordingClip>> clips() async {
    final clips = <RecordingClip>[];
    await for (final file in folder.list(followLinks: false)) {
      if (file is! File || !file.path.endsWith('.mp4')) continue;
      final fields = file.uri.pathSegments.last.split('.').first.split('_');
      if (fields.length < 2) continue;
      final us = int.tryParse(fields.first);
      final q = Quality.values.where((q) => q.name == fields[1]).firstOrNull;
      if (q == null || us == null) continue;
      clips.add(
        RecordingClip(file, DateTime.fromMicrosecondsSinceEpoch(us), q),
      );
    }
    return clips..sort((a, b) => b.time.compareTo(a.time));
  }
}

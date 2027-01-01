import 'dart:ui' show ImageFilter;

import 'package:camera/camera.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'gallery.dart';
import 'recorder.dart';
import 'recordings.dart';

const _signal = Color(0xffff473e);
const _glass = Color(0xb311141a);

class Viewfinder extends StatefulWidget {
  const Viewfinder({super.key, required this.recorder});
  final Recorder recorder;

  @override
  State<Viewfinder> createState() => _ViewfinderState();
}

class _ViewfinderState extends State<Viewfinder> with WidgetsBindingObserver {
  Recorder get cam => widget.recorder;
  bool menu = false;
  bool gallery = false;
  bool inactive = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    cam.addListener(_changed);
    cam.initialize();
  }

  void _changed() {
    final text = cam.message;
    if (text == null || inactive) return;
    cam.message = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(content: Text(text), duration: const Duration(seconds: 3)),
        );
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    cam.removeListener(_changed);
    cam.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (inactive) {
        inactive = false;
        cam.resume();
      }
      return;
    }
    // 권한 요청 창이 떠 있는 동안 카메라 초기화를 중복 실행하지 않는다.
    if (inactive ||
        (state == AppLifecycleState.inactive && cam.phase == Phase.loading)) {
      return;
    }
    inactive = true;
    if (menu) setState(() => menu = false);
    cam.suspend();
  }

  Future<void> _gallery() async {
    if (gallery || !cam.libraryReady) return;
    setState(() {
      gallery = true;
      menu = false;
    });
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => Gallery(cam: cam)));
    if (!mounted) return;
    setState(() => gallery = false);
    cam.refresh();
  }

  void _record() {
    setState(() => menu = false);
    if (cam.recording) {
      cam.stop();
    } else if (cam.phase == Phase.ready) {
      cam.start();
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: cam,
    builder: (context, _) => PopScope(
      canPop: !menu && !cam.recording && !cam.busy,
      onPopInvokedWithResult: (popped, result) {
        if (popped) return;
        if (menu) {
          setState(() => menu = false);
        } else if (cam.recording) {
          cam.inform('녹화를 먼저 종료해 주세요.');
        }
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          fit: StackFit.expand,
          children: [
            if (cam.camera?.value.isInitialized == true &&
                cam.phase != Phase.error)
              _Preview(camera: cam.camera!),
            const IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Color(0x33000000),
                      Colors.transparent,
                      Colors.transparent,
                      Color(0xad060914),
                    ],
                    stops: [0, .26, .65, 1],
                  ),
                ),
              ),
            ),
            SafeArea(child: LayoutBuilder(builder: _controls)),
          ],
        ),
      ),
    ),
  );

  Widget _controls(BuildContext context, BoxConstraints limits) {
    final w = limits.maxWidth, h = limits.maxHeight;
    final portrait = h > w;
    final compact = h < 330 || w < 360;
    final gap = compact ? 14.0 : 24.0;
    final diameter = compact ? 68.0 : (portrait ? 82.0 : 84.0);
    final bottom = portrait ? gap + diameter + 18 : gap;
    final locked = cam.phase != Phase.ready;
    final picking = menu && !locked;
    final canCapture = cam.recording || cam.phase == Phase.ready;
    final railWidth = portrait ? 0.0 : diameter + gap;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (cam.phase == Phase.error)
          Positioned.fill(
            right: portrait ? 0 : railWidth,
            bottom: portrait ? 110 : 0,
            child: Center(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.videocam_off_outlined,
                      size: 36,
                      color: Colors.white70,
                    ),
                    const SizedBox(height: 12),
                    Text(cam.problem!, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    Wrap(
                      alignment: WrapAlignment.center,
                      children: [
                        if (cam.permissionDenied)
                          TextButton(
                            onPressed: () =>
                                device.invokeMethod<void>('settings'),
                            child: const Text('설정 열기'),
                          ),
                        FilledButton.tonal(
                          onPressed: cam.initialize,
                          child: const Text('다시 시도'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        if (cam.phase == Phase.loading || cam.phase == Phase.suspended)
          const Center(child: CircularProgressIndicator.adaptive()),
        if (cam.phase != Phase.error && (!picking || h > 360))
          Positioned(top: gap, left: gap, child: _Status(cam)),
        if (cam.phase != Phase.error &&
            cam.phase != Phase.loading &&
            cam.phase != Phase.suspended)
          Positioned(
            left: gap,
            bottom: bottom,
            right: gap + railWidth,
            child: Row(
              children: [
                _Glass(
                  child: TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: Colors.white,
                      minimumSize: const Size(70, 46),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                    ),
                    onPressed: cam.busy
                        ? null
                        : () {
                            if (locked) {
                              cam.inform('녹화를 멈추면 화질을 변경할 수 있어요.');
                              return;
                            }
                            if (cam.options.length == 1) {
                              cam.inform('이 기기에서 지원되는 녹화 설정이에요.');
                              return;
                            }
                            setState(() => menu = !menu);
                          },
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          cam.quality.title,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (!locked && cam.options.length > 1) ...[
                          const SizedBox(width: 5),
                          Icon(
                            picking
                                ? Icons.keyboard_arrow_down
                                : Icons.keyboard_arrow_up,
                            size: 18,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                if (w > 370)
                  const Padding(
                    padding: EdgeInsets.only(right: 7),
                    child: Icon(Icons.storage_rounded, size: 18),
                  ),
                Flexible(
                  child: Text(
                    remainingText(cam.remaining),
                    maxLines: 2,
                    style: TextStyle(
                      color: cam.low ? const Color(0xffffa29b) : Colors.white,
                      fontSize: compact ? 13 : 15,
                      fontWeight: FontWeight.w600,
                      shadows: const [
                        Shadow(blurRadius: 5, color: Colors.black),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (cam.phase != Phase.error)
          Positioned(
            right: portrait ? (w - diameter) / 2 : gap,
            bottom: portrait ? gap : (h - diameter) / 2,
            child: _RecordButton(
              diameter: diameter,
              recording: cam.recording,
              onTap: canCapture ? _record : null,
            ),
          ),
        Positioned(
          right: portrait ? gap : gap + (diameter - 54) / 2,
          bottom: portrait
              ? gap + (diameter - 54) / 2
              : (h - diameter) / 4 - 27,
          child: _Glass(
            child: IconButton(
              tooltip: '영상 보관함',
              onPressed: cam.libraryReady && !cam.busy ? _gallery : null,
              constraints: const BoxConstraints.tightFor(width: 54, height: 54),
              icon: const CustomPaint(
                size: Size.square(30),
                painter: _LibraryIcon(),
              ),
            ),
          ),
        ),
        if (picking) ...[
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() => menu = false),
            ),
          ),
          Positioned(
            left: gap,
            bottom: bottom + 54,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: (h - bottom - 60).clamp(48.0, 260.0),
                maxWidth: (w - gap * 2).clamp(0.0, 260.0),
              ),
              child: _QualityMenu(
                cam: cam,
                onSelect: (q) {
                  setState(() => menu = false);
                  cam.select(q);
                },
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _Preview extends StatelessWidget {
  const _Preview({required this.camera});
  final CameraController camera;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: camera,
    builder: (context, value, child) {
      if (value.previewSize == null) return const SizedBox.shrink();
      final orientation = value.recordingOrientation ?? value.deviceOrientation;
      final landscape =
          orientation == DeviceOrientation.landscapeLeft ||
          orientation == DeviceOrientation.landscapeRight;
      final size = value.previewSize!;
      return ClipRect(
        child: FittedBox(
          fit: BoxFit.cover,
          child: SizedBox(
            width: landscape ? size.width : size.height,
            height: landscape ? size.height : size.width,
            child: CameraPreview(camera),
          ),
        ),
      );
    },
  );
}

class _Glass extends StatelessWidget {
  const _Glass({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(80),
    child: BackdropFilter(
      filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
      child: Material(
        color: _glass,
        shape: const StadiumBorder(side: BorderSide(color: Color(0x22ffffff))),
        child: child,
      ),
    ),
  );
}

class _Status extends StatelessWidget {
  const _Status(this.cam);
  final Recorder cam;
  @override
  Widget build(BuildContext context) => _Glass(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: cam.recording ? _signal : Colors.white54,
            ),
            child: const SizedBox.square(dimension: 10),
          ),
          const SizedBox(width: 7),
          Text(
            switch (cam.phase) {
              Phase.recording => 'REC',
              Phase.saving => '저장 중',
              Phase.starting || Phase.loading => '준비 중',
              _ => '대기',
            },
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              letterSpacing: .5,
            ),
          ),
          const SizedBox(width: 10),
          ValueListenableBuilder(
            valueListenable: cam.elapsed,
            builder: (_, elapsed, _) => Text(
              clockText(elapsed),
              style: const TextStyle(
                fontFeatures: [FontFeature.tabularFigures()],
                fontSize: 19,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _RecordButton extends StatelessWidget {
  const _RecordButton({
    required this.diameter,
    required this.recording,
    required this.onTap,
  });
  final double diameter;
  final bool recording;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    enabled: onTap != null,
    label: recording ? '녹화 종료' : '녹화 시작',
    child: Material(
      shape: const CircleBorder(
        side: BorderSide(color: Colors.white, width: 4),
      ),
      color: const Color(0x7710151c),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox.square(
          dimension: diameter,
          child: Center(
            child: onTap == null
                ? const CircularProgressIndicator(
                    strokeWidth: 3,
                    color: Colors.white,
                  )
                : AnimatedContainer(
                    duration: const Duration(milliseconds: 170),
                    width: diameter * (recording ? .42 : .77),
                    height: diameter * (recording ? .42 : .77),
                    decoration: BoxDecoration(
                      color: _signal,
                      borderRadius: BorderRadius.circular(
                        recording ? 8 : diameter,
                      ),
                    ),
                  ),
          ),
        ),
      ),
    ),
  );
}

class _QualityMenu extends StatelessWidget {
  const _QualityMenu({required this.cam, required this.onSelect});
  final Recorder cam;
  final ValueChanged<Quality> onSelect;
  @override
  Widget build(BuildContext context) => Material(
    color: const Color(0xf714171d),
    borderRadius: BorderRadius.circular(19),
    clipBehavior: Clip.antiAlias,
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(5),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final q in cam.options)
            Semantics(
              selected: q == cam.quality,
              button: true,
              child: Material(
                color: q == cam.quality
                    ? Colors.white.withValues(alpha: .15)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(14),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => onSelect(q),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 13,
                      vertical: 8,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${q.label} · ${q.fps} fps',
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                q.description,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Color(0xffd1d4da),
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (q == cam.quality)
                          const Icon(Icons.check_rounded, size: 23),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

class _LibraryIcon extends CustomPainter {
  const _LibraryIcon();
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 28);
    final pen = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(
      Path()
        ..moveTo(5.5, 5.5)
        ..quadraticBezierTo(5.9, 3.2, 8.3, 3.2)
        ..lineTo(19.7, 3.2)
        ..quadraticBezierTo(22.1, 3.2, 22.5, 5.5),
      pen,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(2.5, 7.6, 23, 16.7),
        const Radius.circular(3.4),
      ),
      pen,
    );
    canvas.drawPath(
      Path()
        ..moveTo(11, 11.7)
        ..lineTo(18.6, 16)
        ..lineTo(11, 20.3)
        ..close(),
      pen..style = PaintingStyle.fill,
    );
  }

  @override
  bool shouldRepaint(_LibraryIcon oldDelegate) => false;
}

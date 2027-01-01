import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';

import 'recorder.dart';
import 'recordings.dart';

class Gallery extends StatefulWidget {
  const Gallery({super.key, required this.cam});
  final Recorder cam;
  @override
  State<Gallery> createState() => _GalleryState();
}

class _GalleryState extends State<Gallery> {
  late Future<List<RecordingClip>> _clips;
  @override
  void initState() {
    super.initState();
    _clips = widget.cam.store.clips();
  }

  void _refresh() {
    if (!mounted) return;
    setState(() => _clips = widget.cam.store.clips());
  }

  Future<void> _open(RecordingClip clip) async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => _Player(clip, widget.cam)));
    if (!mounted) return;
    _refresh();
    widget.cam.refresh();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text(
        '영상 보관함',
        style: TextStyle(fontWeight: FontWeight.bold),
      ),
      actions: [
        _RecordingFlag(widget.cam),
        IconButton(
          onPressed: _refresh,
          tooltip: '새로고침',
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: SafeArea(
      child: FutureBuilder(
        future: _clips,
        builder: (context, snap) {
          if (snap.hasError) {
            return Center(
              child: TextButton(
                onPressed: _refresh,
                child: const Text('영상을 다시 불러오기'),
              ),
            );
          }
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator.adaptive());
          }
          final clips = snap.data!;
          if (clips.isEmpty) {
            return const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.video_library_outlined,
                    size: 40,
                    color: Colors.white54,
                  ),
                  SizedBox(height: 15),
                  Text(
                    '저장된 영상이 없어요.',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
                  ),
                  SizedBox(height: 6),
                  Text(
                    '녹화를 마친 영상이 여기에 표시돼요.',
                    style: TextStyle(color: Colors.white70),
                  ),
                ],
              ),
            );
          }
          final groups = <String, List<RecordingClip>>{};
          for (final c in clips) {
            (groups[c.date] ??= []).add(c);
          }
          return CustomScrollView(
            slivers: [
              for (final group in groups.entries) ...[
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(21, 16, 20, 12),
                    child: Text(
                      group.key,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  sliver: SliverGrid.builder(
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 290,
                          mainAxisSpacing: 12,
                          crossAxisSpacing: 12,
                          childAspectRatio: 1.26,
                        ),
                    itemCount: group.value.length,
                    itemBuilder: (_, i) {
                      final clip = group.value[i];
                      return _Thumbnail(
                        clip,
                        key: ValueKey(clip.file.path),
                        onTap: () => _open(clip),
                      );
                    },
                  ),
                ),
              ],
              const SliverToBoxAdapter(child: SizedBox(height: 20)),
            ],
          );
        },
      ),
    ),
  );
}

class _RecordingFlag extends StatelessWidget {
  const _RecordingFlag(this.cam);
  final Recorder cam;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: cam,
    builder: (_, _) => cam.recording || cam.phase == Phase.saving
        ? const Padding(
            padding: EdgeInsets.only(right: 8),
            child: Text(
              '● REC',
              style: TextStyle(
                color: Color(0xffff635d),
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          )
        : const SizedBox.shrink(),
  );
}

class _Thumbnail extends StatefulWidget {
  const _Thumbnail(this.clip, {super.key, required this.onTap});
  final RecordingClip clip;
  final VoidCallback onTap;
  @override
  State<_Thumbnail> createState() => _ThumbnailState();
}

class _ThumbnailState extends State<_Thumbnail> {
  late final preview = widget.clip.preview();
  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: BorderRadius.circular(12),
    onTap: widget.onTap,
    child: Column(
      children: [
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: FutureBuilder(
              future: preview,
              builder: (context, snap) {
                final data = snap.data;
                if (data == null) {
                  return ColoredBox(
                    color: Colors.white10,
                    child: Center(
                      child: Icon(
                        snap.hasError
                            ? Icons.broken_image_outlined
                            : Icons.play_circle_outline,
                        color: Colors.white60,
                      ),
                    ),
                  );
                }
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    Image.memory(data.image, fit: BoxFit.cover),
                    Positioned(
                      right: 6,
                      bottom: 6,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: Colors.black87,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: 2,
                            horizontal: 5,
                          ),
                          child: Text(
                            clockText(data.duration).substring(3),
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: Text(
                widget.clip.start,
                style: const TextStyle(fontWeight: FontWeight.w600),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Text(
              widget.clip.quality.title,
              style: const TextStyle(fontSize: 12, color: Colors.white70),
            ),
          ],
        ),
      ],
    ),
  );
}

class _Player extends StatefulWidget {
  const _Player(this.clip, this.cam);
  final RecordingClip clip;
  final Recorder cam;
  @override
  State<_Player> createState() => _PlayerState();
}

class _PlayerState extends State<_Player> {
  late final player = VideoPlayerController.file(widget.clip.file);
  bool failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      await player.initialize();
      if (mounted) await player.play();
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  @override
  void dispose() {
    unawaited(player.dispose());
    super.dispose();
  }

  Future<void> _share(BuildContext origin) async {
    if (widget.cam.recording || widget.cam.busy) {
      widget.cam.inform('녹화를 종료한 후 공유할 수 있어요.');
      return;
    }
    final box = origin.findRenderObject()! as RenderBox;
    final area = box.localToGlobal(Offset.zero) & box.size;
    try {
      await player.pause();
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(widget.clip.file.path, mimeType: 'video/mp4')],
          sharePositionOrigin: area,
        ),
      );
    } catch (_) {
      widget.cam.inform('영상을 공유하지 못했어요.');
    }
  }

  Future<void> _delete() async {
    if (player.value.isPlaying) await player.pause();
    if (!mounted) return;
    final remove = await showAdaptiveDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog.adaptive(
        title: const Text('영상을 삭제할까요?'),
        content: Text(
          '${widget.clip.date} ${widget.clip.start} 영상을 삭제하면 복구할 수 없어요.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('취소'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('삭제', style: TextStyle(color: Colors.redAccent)),
          ),
        ],
      ),
    );
    if (remove != true || !mounted) return;
    try {
      await widget.clip.file.delete();
      if (mounted) Navigator.pop(context);
    } catch (_) {
      widget.cam.inform('영상을 삭제하지 못했어요.');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: AppBar(
      title: Text(widget.clip.start, style: const TextStyle(fontSize: 17)),
      actions: [
        _RecordingFlag(widget.cam),
        Builder(
          builder: (ctx) => IconButton(
            tooltip: '공유',
            onPressed: () => _share(ctx),
            icon: const Icon(Icons.ios_share),
          ),
        ),
        IconButton(
          tooltip: '삭제',
          onPressed: _delete,
          icon: const Icon(Icons.delete_outline),
        ),
      ],
    ),
    body: SafeArea(
      child: ValueListenableBuilder(
        valueListenable: player,
        builder: (context, v, _) {
          if (failed || v.hasError) {
            return const Center(child: Text('영상을 재생할 수 없어요.'));
          }
          if (!v.isInitialized) {
            return const Center(child: CircularProgressIndicator.adaptive());
          }
          return Column(
            children: [
              Expanded(
                child: Center(
                  child: AspectRatio(
                    aspectRatio: v.aspectRatio,
                    child: VideoPlayer(player),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 4,
                ),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: v.isPlaying ? '일시 정지' : '재생',
                      onPressed: v.isPlaying ? player.pause : player.play,
                      icon: Icon(
                        v.isPlaying
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                      ),
                    ),
                    Text(clockText(v.position).substring(3)),
                    Expanded(
                      child: Slider(
                        value: v.position.inMilliseconds
                            .clamp(0, v.duration.inMilliseconds)
                            .toDouble(),
                        max: v.duration.inMilliseconds.toDouble(),
                        onChanged: (n) =>
                            player.seekTo(Duration(milliseconds: n.round())),
                      ),
                    ),
                    Text(clockText(v.duration).substring(3)),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    ),
  );
}

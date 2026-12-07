// Flutter 3.50 Material migration; raw_lib's widgets use Flutter Material.
// ignore_for_file: deprecated_member_use, migrate_design_widgets
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sayin/features/media/domain/media.dart';
import 'package:video_player/video_player.dart';

class MediaBubble extends StatelessWidget {
  const MediaBubble({
    super.key,
    required this.media,
    required this.width,
    this.onTap,
  });

  final LocalMedia media;
  final double width;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    switch (media.kind) {
      case MediaKind.image:
        return ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            onTap:
                onTap ??
                () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (context) => ImageMessagePage(media: media),
                  ),
                ),
            child: Image.memory(
              media.bytes,
              width: width,
              fit: BoxFit.cover,
              errorBuilder: (context, error, stack) =>
                  _Unavailable(theme: theme),
            ),
          ),
        );
      case MediaKind.video:
        return _VideoPreview(media: media, width: width, onTap: onTap);
      case MediaKind.audio:
        return _AudioBubble(media: media, width: width);
    }
  }
}

class _VideoPreview extends StatefulWidget {
  const _VideoPreview({required this.media, required this.width, this.onTap});

  final LocalMedia media;
  final double width;
  final VoidCallback? onTap;

  @override
  State<_VideoPreview> createState() => _VideoPreviewState();
}

class _VideoPreviewState extends State<_VideoPreview> {
  VideoPlayerController? _controller;
  File? _file;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    unawaited(_prepare());
  }

  Future<void> _prepare() async {
    try {
      final directory = await getTemporaryDirectory();
      final file = File(
        '${directory.path}/sayin-preview-${widget.media.id}.mp4',
      );
      await file.writeAsBytes(widget.media.bytes, flush: true);
      final controller = VideoPlayerController.file(
        file,
        videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
      );
      await controller.initialize();
      await controller.setVolume(0);
      await controller.seekTo(Duration.zero);
      await controller.pause();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() {
        _file = file;
        _controller = controller;
        _loading = false;
      });
    } on Object {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    unawaited(_controller?.dispose() ?? Future<void>.value());
    final file = _file;
    if (file != null && file.existsSync()) {
      unawaited(file.delete().catchError((_) => file));
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final controller = _controller;
    return GestureDetector(
      onTap:
          widget.onTap ??
          () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (context) => VideoMessagePage(media: widget.media),
            ),
          ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: SizedBox(
          width: widget.width,
          height: 180,
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              if (controller != null && controller.value.isInitialized)
                FittedBox(
                  fit: BoxFit.cover,
                  child: SizedBox(
                    width: controller.value.size.width,
                    height: controller.value.size.height,
                    child: VideoPlayer(controller),
                  ),
                )
              else
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: <Color>[
                        theme.colorScheme.surfaceContainerHighest,
                        theme.colorScheme.secondaryContainer,
                      ],
                    ),
                  ),
                ),
              if (_loading)
                const Center(
                  child: SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              const Center(
                child: Icon(
                  Icons.play_circle_fill_rounded,
                  size: 52,
                  color: Colors.white,
                  shadows: <Shadow>[
                    Shadow(color: Colors.black45, blurRadius: 12),
                  ],
                ),
              ),
              Positioned(
                left: 10,
                bottom: 10,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    _sizeLabel(widget.media.size),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AudioBubble extends StatefulWidget {
  const _AudioBubble({required this.media, required this.width});

  final LocalMedia media;
  final double width;

  @override
  State<_AudioBubble> createState() => _AudioBubbleState();
}

class _AudioBubbleState extends State<_AudioBubble> {
  final AudioPlayer _player = AudioPlayer();
  File? _file;
  Duration? _duration;
  bool _preparing = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_prepare());
    _player.playerStateStream.listen((state) {
      if (mounted) setState(() {});
      if (state.processingState == ProcessingState.completed) {
        unawaited(_player.seek(Duration.zero));
      }
    });
    _player.durationStream.listen((value) {
      if (mounted && value != null) setState(() => _duration = value);
    });
    _player.positionStream.listen((_) {
      if (mounted && _player.playing) setState(() {});
    });
  }

  Future<void> _prepare() async {
    try {
      final directory = await getTemporaryDirectory();
      final file = File('${directory.path}/sayin-audio-${widget.media.id}.m4a');
      await file.writeAsBytes(widget.media.bytes, flush: true);
      await _player.setFilePath(file.path);
      if (!mounted) return;
      setState(() {
        _file = file;
        _duration = _player.duration;
        _preparing = false;
      });
    } on Object catch (error) {
      if (mounted) {
        setState(() {
          _error = error.toString();
          _preparing = false;
        });
      }
    }
  }

  @override
  void dispose() {
    unawaited(_player.dispose());
    final file = _file;
    if (file != null && file.existsSync()) {
      unawaited(file.delete().catchError((_) => file));
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final duration = _duration ?? Duration.zero;
    return Container(
      width: widget.width,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: <Widget>[
          IconButton.filledTonal(
            onPressed: _preparing || _error != null
                ? null
                : () {
                    if (_player.playing) {
                      unawaited(_player.pause());
                    } else {
                      unawaited(_player.play());
                    }
                  },
            icon: _preparing
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Icon(
                    _player.playing
                        ? Icons.pause_rounded
                        : Icons.play_arrow_rounded,
                  ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  _error != null ? 'Audio unavailable' : 'Voice message',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                SizedBox(
                  height: 3,
                  child: LinearProgressIndicator(
                    value: duration.inMilliseconds == 0
                        ? 0
                        : _player.position.inMilliseconds /
                              duration.inMilliseconds,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  duration == Duration.zero
                      ? _sizeLabel(widget.media.size)
                      : _durationLabel(duration),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class ImageMessagePage extends StatelessWidget {
  const ImageMessagePage({super.key, required this.media});

  final LocalMedia media;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Photo'),
      ),
      body: Center(
        child: InteractiveViewer(
          minScale: 1,
          maxScale: 5,
          child: Image.memory(media.bytes, fit: BoxFit.contain),
        ),
      ),
    );
  }
}

class _Unavailable extends StatelessWidget {
  const _Unavailable({required this.theme});

  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 220,
      height: 140,
      color: theme.colorScheme.surfaceContainerHighest,
      child: Center(
        child: Text(
          'Media unavailable',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class VideoMessagePage extends StatefulWidget {
  const VideoMessagePage({super.key, required this.media});

  final LocalMedia media;

  @override
  State<VideoMessagePage> createState() => _VideoMessagePageState();
}

class _VideoMessagePageState extends State<VideoMessagePage> {
  VideoPlayerController? _controller;
  File? _file;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_prepare());
  }

  Future<void> _prepare() async {
    try {
      final directory = await getTemporaryDirectory();
      final file = File('${directory.path}/sayin-video-${widget.media.id}');
      await file.writeAsBytes(widget.media.bytes, flush: true);
      final controller = VideoPlayerController.file(file);
      await controller.initialize();
      await controller.setLooping(false);
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() {
        _file = file;
        _controller = controller;
      });
      await controller.play();
    } on Object catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  @override
  void dispose() {
    unawaited(_controller?.dispose() ?? Future<void>.value());
    final file = _file;
    if (file != null && file.existsSync()) {
      unawaited(file.delete().catchError((_) => file));
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Video'),
      ),
      body: Center(
        child: _error != null
            ? Text(
                _error!,
                style: const TextStyle(color: Colors.white70),
                textAlign: TextAlign.center,
              )
            : controller == null || !controller.value.isInitialized
            ? const CircularProgressIndicator()
            : AspectRatio(
                aspectRatio: controller.value.aspectRatio,
                child: Stack(
                  alignment: Alignment.center,
                  children: <Widget>[
                    VideoPlayer(controller),
                    IconButton(
                      iconSize: 54,
                      color: Colors.white,
                      onPressed: () {
                        setState(() {
                          if (controller.value.isPlaying) {
                            unawaited(controller.pause());
                          } else {
                            unawaited(controller.play());
                          }
                        });
                      },
                      icon: Icon(
                        controller.value.isPlaying
                            ? Icons.pause_circle_filled_rounded
                            : Icons.play_circle_fill_rounded,
                      ),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}

String _sizeLabel(int bytes) {
  if (bytes >= 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / 1024).toStringAsFixed(0)} KB';
}

String _durationLabel(Duration value) {
  final minutes = value.inMinutes;
  final seconds = value.inSeconds.remainder(60);
  return '$minutes:${seconds.toString().padLeft(2, '0')}';
}

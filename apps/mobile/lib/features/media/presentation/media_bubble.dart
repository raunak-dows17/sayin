// Flutter 3.50 Material migration; raw_lib's widgets use Flutter Material.
// ignore_for_file: deprecated_member_use, migrate_design_widgets
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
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
    if (media.kind == MediaKind.image) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Image.memory(
          media.bytes,
          width: width,
          fit: BoxFit.cover,
          errorBuilder: (context, error, stack) => _Unavailable(theme: theme),
        ),
      );
    }
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        width: width,
        height: 160,
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Icon(
              Icons.play_circle_fill_rounded,
              size: 44,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 8),
            Text('Video', style: theme.textTheme.titleSmall),
            Text(
              _sizeLabel(media.size),
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _sizeLabel(int bytes) {
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / 1024).toStringAsFixed(0)} KB';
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

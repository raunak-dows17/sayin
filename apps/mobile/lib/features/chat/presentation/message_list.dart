// Flutter 3.50 Material migration; raw_lib's widgets use Flutter Material.
// ignore_for_file: deprecated_member_use, migrate_design_widgets
import 'package:flutter/material.dart';
import 'package:raw_lib/raw_lib.dart';

import 'package:sayin/features/chat/domain/message_repository.dart';
import 'package:sayin/features/media/domain/media.dart';
import 'package:sayin/features/media/presentation/media_bubble.dart';

/// A bottom-anchored message list.
///
/// History is kept in chronological order, so appending a message never moves
/// content that is already on screen. When the reader is at the bottom the
/// list follows new messages with a short animation; when they have scrolled
/// up to read history, new messages leave their position alone.
class ChatMessageList extends StatefulWidget {
  const ChatMessageList({
    super.key,
    required this.messages,
    required this.theme,
    this.onMessageLongPress,
    this.hasOlder = false,
    this.loadingOlder = false,
    this.onLoadOlder,
    this.mediaProgress = const <String, double>{},
    this.mediaFailed = const <String>{},
    this.mediaRevision = 0,
    this.onRetryMedia,
  });

  final List<LocalMessage> messages;
  final ThemeData theme;
  final ValueChanged<LocalMessage>? onMessageLongPress;
  final bool hasOlder;
  final bool loadingOlder;
  final VoidCallback? onLoadOlder;
  final Map<String, double> mediaProgress;
  final Set<String> mediaFailed;
  final int mediaRevision;
  final ValueChanged<String>? onRetryMedia;

  @override
  State<ChatMessageList> createState() => _ChatMessageListState();
}

class _ChatMessageListState extends State<ChatMessageList> {
  static const double _bottomThreshold = 120;

  final ScrollController _controller = ScrollController();
  final GlobalKey _latestMessageKey = GlobalKey();
  final GlobalKey _anchorKey = GlobalKey();
  String? _preserveId;
  bool _nearBottom = true;
  bool _positioned = false;
  bool _scrollScheduled = false;

  bool get _showsOlder => widget.hasOlder || widget.loadingOlder;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_updateNearBottom);
    _scheduleInitialJump();
  }

  @override
  void didUpdateWidget(covariant ChatMessageList oldWidget) {
    super.didUpdateWidget(oldWidget);
    final previousCount = oldWidget.messages.length;
    final nextCount = widget.messages.length;
    if (!_positioned) {
      _scheduleInitialJump();
      return;
    }
    if (nextCount <= previousCount) return;

    final oldFirst = oldWidget.messages.isNotEmpty
        ? oldWidget.messages.first
        : null;
    final newFirst = widget.messages.first;
    // History was prepended above the reader. Anchor the bubble that used to
    // be first so loading older pages does not make the list jump.
    if (oldFirst != null &&
        newFirst.id != oldFirst.id &&
        widget.messages.any((message) => message.id == oldFirst.id)) {
      _preserveId = oldFirst.id;
      _afterLayout(() {
        final context = _anchorKey.currentContext;
        if (context == null) return;
        Scrollable.ensureVisible(context, alignment: 0);
      });
      return;
    }

    final newest = widget.messages.last;
    final appended =
        previousCount == 0 || newest.id != oldWidget.messages.last.id;
    if (!appended) return;

    // An outgoing message is always the user's intent to stay at the bottom.
    // Incoming messages only follow when the reader is already near it.
    final shouldFollow =
        _nearBottom || newest.direction == MessageDirection.outgoing;
    if (shouldFollow) _scheduleScroll(animate: true);
  }

  @override
  void dispose() {
    _controller
      ..removeListener(_updateNearBottom)
      ..dispose();
    super.dispose();
  }

  void _updateNearBottom() {
    if (!_controller.hasClients) return;
    _nearBottom = _controller.position.extentAfter <= _bottomThreshold;
  }

  /// Runs after the list has measured its newly built children.
  void _afterLayout(void Function() action) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) action();
    });
  }

  void _scheduleInitialJump() {
    if (widget.messages.isEmpty) return;
    _afterLayout(() {
      if (_positioned || !_controller.hasClients) return;
      _positioned = true;
      _scrollToLatest(animate: false);
      _updateNearBottom();
    });
  }

  void _scheduleScroll({required bool animate}) {
    if (_scrollScheduled) return;
    _scrollScheduled = true;
    _afterLayout(() {
      _scrollScheduled = false;
      if (!_controller.hasClients) return;
      _scrollToLatest(animate: animate);
    });
  }

  /// Scrolls the actual newest bubble into view.
  ///
  /// `maxScrollExtent` is an estimate while the list is still lazily building
  /// its children, so use the bubble's rendered context when available and
  /// only fall back to the extent for a frame.
  void _scrollToLatest({required bool animate, int retries = 2}) {
    final latestContext = _latestMessageKey.currentContext;
    if (latestContext != null) {
      Scrollable.ensureVisible(
        latestContext,
        alignment: 1,
        duration: animate ? const Duration(milliseconds: 180) : Duration.zero,
        curve: Curves.easeOutCubic,
      );
      return;
    }
    if (retries <= 0) return;
    _controller.jumpTo(_controller.position.maxScrollExtent);
    _afterLayout(() => _scrollToLatest(animate: false, retries: retries - 1));
  }

  @override
  Widget build(BuildContext context) {
    final leading = _showsOlder ? 1 : 0;
    return ListView.builder(
      controller: _controller,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      itemCount: widget.messages.length + leading,
      itemBuilder: (context, index) {
        if (leading == 1 && index == 0) {
          return _OlderMessagesButton(
            loading: widget.loadingOlder,
            onPressed: widget.loadingOlder ? null : widget.onLoadOlder,
          );
        }
        final message = widget.messages[index - leading];
        final isLatest = index == widget.messages.length + leading - 1;
        final mediaId = message.mediaId;
        return _MessageBubble(
          key: message.id == _preserveId
              ? _anchorKey
              : isLatest
              ? _latestMessageKey
              : ValueKey<String>(message.id),
          message: message,
          theme: widget.theme,
          mediaProgress: mediaId == null ? null : widget.mediaProgress[mediaId],
          mediaFailed: mediaId != null && widget.mediaFailed.contains(mediaId),
          mediaRevision: widget.mediaRevision,
          onRetryMedia: mediaId == null || widget.onRetryMedia == null
              ? null
              : () => widget.onRetryMedia!(mediaId),
          onLongPress: widget.onMessageLongPress == null
              ? null
              : () => widget.onMessageLongPress!(message),
        );
      },
    );
  }
}

class _OlderMessagesButton extends StatelessWidget {
  const _OlderMessagesButton({required this.loading, this.onPressed});

  final bool loading;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Center(
        child: loading
            ? const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : TextButton.icon(
                onPressed: onPressed,
                icon: const Icon(Icons.history_rounded, size: 18),
                label: const Text('Load older messages'),
              ),
      ),
    );
  }
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({
    super.key,
    required this.message,
    required this.theme,
    this.mediaProgress,
    this.mediaFailed = false,
    this.mediaRevision = 0,
    this.onRetryMedia,
    this.onLongPress,
  });

  final LocalMessage message;
  final ThemeData theme;
  final double? mediaProgress;
  final bool mediaFailed;
  final int mediaRevision;
  final VoidCallback? onRetryMedia;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final outgoing = message.direction == MessageDirection.outgoing;
    final background = outgoing
        ? theme.colorScheme.primary
        : theme.colorScheme.surfaceContainerHighest;
    final foreground = outgoing
        ? theme.colorScheme.onPrimary
        : theme.colorScheme.onSurface;

    return GestureDetector(
      onLongPress: onLongPress,
      behavior: HitTestBehavior.opaque,
      child: Align(
        alignment: outgoing ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 320),
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(18),
              topRight: const Radius.circular(18),
              bottomLeft: Radius.circular(outgoing ? 18 : 4),
              bottomRight: Radius.circular(outgoing ? 4 : 18),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              if (message.hasMedia)
                _MessageMediaPreview(
                  mediaId: message.mediaId!,
                  foreground: foreground,
                  progress: mediaProgress,
                  failed: mediaFailed,
                  revision: mediaRevision,
                  onRetry: onRetryMedia,
                ),
              if (message.body.isNotEmpty) ...<Widget>[
                const SizedBox(height: 6),
                Text(
                  message.body,
                  style: TextStyle(color: foreground, fontSize: 15),
                ),
              ],
              const SizedBox(height: 4),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    _time(message.sentAt),
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: foreground.withValues(alpha: 0.7),
                    ),
                  ),
                  if (outgoing) ...<Widget>[
                    const SizedBox(width: 4),
                    Tooltip(
                      message: _stateLabel(message.state),
                      child: _StateIcon(
                        state: message.state,
                        color: foreground,
                        readColor: theme.brightness == Brightness.dark
                            ? Colors.white
                            : theme.colorScheme.secondary,
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _stateLabel(MessageState state) {
    switch (state) {
      case MessageState.pending:
        return 'Sending';
      case MessageState.sent:
        return 'Sent';
      case MessageState.delivered:
        return 'Delivered';
      case MessageState.read:
        return 'Read';
      case MessageState.failed:
        return 'Failed';
    }
  }

  static String _time(DateTime value) {
    final local = value.toLocal();
    return '${local.hour.toString().padLeft(2, '0')}:'
        '${local.minute.toString().padLeft(2, '0')}';
  }
}

class _StateIcon extends StatelessWidget {
  const _StateIcon({
    required this.state,
    required this.color,
    required this.readColor,
  });

  final MessageState state;
  final Color color;
  final Color readColor;

  @override
  Widget build(BuildContext context) {
    final (icon, useReadColor) = switch (state) {
      MessageState.pending => (Icons.schedule_rounded, false),
      MessageState.sent => (Icons.check_rounded, false),
      MessageState.delivered => (Icons.done_all_rounded, false),
      MessageState.read => (Icons.done_all_rounded, true),
      MessageState.failed => (Icons.error_outline_rounded, false),
    };
    return Icon(
      icon,
      size: 15,
      color: useReadColor ? readColor : color.withValues(alpha: 0.75),
    );
  }
}

/// Keeps the media lookup stable across parent rebuilds.
class _MessageMediaPreview extends StatefulWidget {
  const _MessageMediaPreview({
    required this.mediaId,
    required this.foreground,
    this.progress,
    this.failed = false,
    this.revision = 0,
    this.onRetry,
  });

  final String mediaId;
  final Color foreground;
  final double? progress;
  final bool failed;
  final int revision;
  final VoidCallback? onRetry;

  @override
  State<_MessageMediaPreview> createState() => _MessageMediaPreviewState();
}

class _MessageMediaPreviewState extends State<_MessageMediaPreview> {
  Future<LocalMedia?>? _media;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _media ??= _load();
  }

  @override
  void didUpdateWidget(covariant _MessageMediaPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mediaId != widget.mediaId ||
        oldWidget.revision != widget.revision) {
      _media = _load();
    }
  }

  Future<LocalMedia?> _load() {
    return RawScopeProvider.of(context)
        .read<MediaRepository>()
        .get(widget.mediaId);
  }

  @override
  Widget build(BuildContext context) {
    final progress = widget.progress;
    if (progress != null) {
      return _MediaStatus(
        foreground: widget.foreground,
        icon: Icons.downloading_rounded,
        label: 'Downloading… ${(progress * 100).round()}%',
        value: progress,
      );
    }
    if (widget.failed) {
      return _MediaStatus(
        foreground: widget.foreground,
        icon: Icons.refresh_rounded,
        label: 'Media unavailable — tap to retry',
        onTap: widget.onRetry,
      );
    }
    return FutureBuilder<LocalMedia?>(
      future: _media,
      builder: (context, snapshot) {
        final media = snapshot.data;
        if (media == null) {
          return _MediaStatus(
            foreground: widget.foreground,
            icon: Icons.cloud_download_outlined,
            label: widget.onRetry == null ? 'Loading media…' : 'Tap to load',
            onTap: widget.onRetry,
          );
        }
        return MediaBubble(
          media: media,
          width: 250,
          onTap: media.kind == MediaKind.video
              ? () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (context) => VideoMessagePage(media: media),
                  ),
                )
              : null,
        );
      },
    );
  }
}

class _MediaStatus extends StatelessWidget {
  const _MediaStatus({
    required this.foreground,
    required this.icon,
    required this.label,
    this.value,
    this.onTap,
  });

  final Color foreground;
  final IconData icon;
  final String label;
  final double? value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        width: 220,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: foreground.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: <Widget>[
            Icon(icon, size: 18, color: foreground),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                label,
                style: TextStyle(color: foreground, fontSize: 12),
              ),
            ),
            if (value != null)
              SizedBox(
                width: 42,
                child: LinearProgressIndicator(
                  value: value,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

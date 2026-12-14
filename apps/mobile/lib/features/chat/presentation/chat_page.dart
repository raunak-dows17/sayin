// Flutter 3.50 Material migration; raw_lib's widgets use Flutter Material.
// ignore_for_file: deprecated_member_use, migrate_design_widgets
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mime/mime.dart';
import 'package:path_provider/path_provider.dart';
import 'package:raw_lib/raw_lib.dart';
import 'package:record/record.dart';

import 'package:sayin/core/security/chat_lock_gate.dart';
import 'package:sayin/core/security/chat_lock_service.dart';
import 'package:sayin/core/ui/glass.dart';
import 'package:sayin/features/chat/domain/message_repository.dart';
import 'package:sayin/features/chat/presentation/chat_preferences_store.dart';
import 'package:sayin/features/chat/presentation/chat_settings_sheet.dart';
import 'package:sayin/features/chat/presentation/chat_store.dart';
import 'package:sayin/features/chat/presentation/message_list.dart';
import 'package:sayin/features/contacts/domain/contact_repository.dart';
import 'package:sayin/features/media/presentation/contact_avatar.dart';
import 'package:sayin/features/profile/presentation/contact_profile_sheet.dart';

class ChatPage extends StatefulWidget {
  const ChatPage({super.key});

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> with WidgetsBindingObserver {
  final _controller = TextEditingController();
  final _picker = ImagePicker();
  final _recorder = AudioRecorder();
  bool _started = false;
  bool _sending = false;
  bool _recording = false;
  bool _locked = false;
  String? _recordPath;
  ChatStore? _chats;
  Timer? _typingDebounce;
  RawSubscription? _noticeSubscription;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final chats = RawScopeProvider.of(context).read<ChatStore>();
    _chats = chats;
    _noticeSubscription ??= chats.notice.listen((message) {
      if (!mounted || message == null) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
      chats.clearNotice();
    });
    final peerId = chats.peer.value?.id;
    if (peerId != null) {
      final scope = RawScopeProvider.of(context);
      final prefs = scope.read<ChatPreferencesStore>();
      final lock = scope.read<ChatLockService>();
      _locked = prefs.forPeer(peerId).locked && !lock.isUnlocked(peerId);
    }
    unawaited(_sync(chats));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    final chats = _chats;
    if (chats != null) unawaited(_sync(chats));
  }

  Future<void> _sync(ChatStore chats) async {
    try {
      await chats.refreshAll();
    } on Object {
      // Offline is expected; the socket reconnect/resume sync retries.
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _typingDebounce?.cancel();
    _noticeSubscription?.cancel();
    _noticeSubscription = null;
    if (_recording) unawaited(_recorder.cancel());
    unawaited(_recorder.dispose());
    if (_started) {
      unawaited(_chats?.setTyping(false) ?? Future<void>.value());
    }
    _controller.dispose();
    super.dispose();
  }

  Future<void> _toggleRecording(ChatStore chats) async {
    if (_sending) return;
    if (_recording) {
      setState(() => _recording = false);
      final path = await _recorder.stop();
      final target = path ?? _recordPath;
      _recordPath = null;
      if (target == null || !mounted) return;
      try {
        final bytes = await File(target).readAsBytes();
        await File(target).delete().catchError((_) => File(target));
        if (bytes.isEmpty) return;
        await chats.sendMedia(bytes: bytes, mimeType: 'audio/mp4');
      } on Object catch (error) {
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(error.toString())));
        }
      }
      return;
    }

    try {
      if (!await _recorder.hasPermission()) {
        throw const RawLibException(
          code: 'MIC_DENIED',
          message: 'Microphone access is needed for voice messages.',
        );
      }
      final directory = await getTemporaryDirectory();
      final path =
          '${directory.path}/sayin-record-${DateTime.now().millisecondsSinceEpoch}.m4a';
      await _recorder.start(const RecordConfig(), path: path);
      if (!mounted) return;
      setState(() {
        _recording = true;
        _recordPath = path;
      });
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.toString())));
      }
    }
  }

  void _onTypingChanged(ChatStore chats) {
    unawaited(chats.setTyping(true));
    _typingDebounce?.cancel();
    _typingDebounce = Timer(const Duration(seconds: 2), () {
      unawaited(chats.setTyping(false));
    });
  }

  Future<void> _pickMedia(ChatStore chats, {required bool video}) async {
    try {
      final file = video
          ? await _picker.pickVideo(
              source: ImageSource.gallery,
              maxDuration: const Duration(minutes: 1),
            )
          : await _picker.pickImage(
              source: ImageSource.gallery,
              imageQuality: 85,
              maxWidth: 2048,
            );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      final mimeType =
          file.mimeType ??
          lookupMimeType(file.path) ??
          (video ? 'video/mp4' : 'image/jpeg');
      await chats.sendMedia(bytes: bytes, mimeType: mimeType);
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.toString())));
      }
    }
  }

  Future<void> _chooseMedia(ChatStore chats) async {
    final video = await showModalBottomSheet<bool>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ListTile(
              leading: const Icon(Icons.photo_outlined),
              title: const Text('Photo'),
              onTap: () => Navigator.of(context).pop(false),
            ),
            ListTile(
              leading: const Icon(Icons.videocam_outlined),
              title: const Text('Video'),
              onTap: () => Navigator.of(context).pop(true),
            ),
          ],
        ),
      ),
    );
    if (video == null || !mounted) return;
    await _pickMedia(chats, video: video);
  }

  Future<void> _send(ChatStore chats) async {
    final text = _controller.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    _controller.clear();
    _typingDebounce?.cancel();
    unawaited(chats.setTyping(false));
    try {
      await chats.send(text);
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.toString())));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  String _presenceLabel(ChatStore chats, Contact? peer) {
    if (peer == null) return '';
    if (peer.id == chats.auth.userId) return 'You · notes to self';
    if (chats.peerTyping.value) return 'typing…';
    if (chats.peerOnline) return 'online';
    final seen = chats.peerLastSeen;
    if (seen == null) return '@${peer.username}';
    return 'last seen ${_lastSeenLabel(seen)}';
  }

  Future<void> _showMessageActions(
    ChatStore chats,
    LocalMessage message,
  ) async {
    final theme = Theme.of(context);
    final messenger = ScaffoldMessenger.of(context);
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (message.body.isNotEmpty)
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Text(
                    message.body,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              const SizedBox(height: 8),
              if (message.body.isNotEmpty)
                ListTile(
                  leading: const Icon(Icons.copy_rounded),
                  title: const Text('Copy text'),
                  onTap: () {
                    unawaited(
                      Clipboard.setData(ClipboardData(text: message.body)),
                    );
                    Navigator.of(context).pop();
                    messenger.showSnackBar(
                      const SnackBar(content: Text('Copied to clipboard')),
                    );
                  },
                ),
              ListTile(
                leading: Icon(
                  Icons.delete_outline_rounded,
                  color: theme.colorScheme.error,
                ),
                title: Text(
                  'Delete for me',
                  style: TextStyle(color: theme.colorScheme.error),
                ),
                onTap: () async {
                  Navigator.of(context).pop();
                  await chats.deleteMessage(message);
                },
              ),
              ListTile(
                leading: const Icon(Icons.info_outline_rounded),
                title: const Text('Message info'),
                subtitle: Text(
                  '${message.direction.name} · ${message.state.name} · '
                  '${message.sentAt.toLocal()}',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final chats = RawScopeProvider.of(context).read<ChatStore>();
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 70,
        leadingWidth: 48,
        leading: BackButton(onPressed: () => RawNav.of(context).pop()),
        title: RawBuilder(
          builder: (context) {
            final peer = chats.peer.value;
            void openProfile() {
              if (peer == null) return;
              unawaited(
                showContactProfileSheet(
                  context,
                  contact: peer,
                  online: chats.peerOnline,
                  lastSeen: chats.peerLastSeen,
                  self: peer.id == chats.auth.userId,
                ),
              );
            }

            return Row(
              children: <Widget>[
                InkWell(
                  customBorder: const CircleBorder(),
                  onTap: peer == null ? null : openProfile,
                  child: ContactAvatar(
                    label: peer?.label ?? '?',
                    mediaId: peer?.avatarMediaId,
                    radius: 20,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: peer == null ? null : openProfile,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text(
                            peer?.label ?? 'Chat',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            _presenceLabel(chats, peer),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: chats.peerOnline
                                  ? theme.colorScheme.secondary
                                  : theme.colorScheme.onSurfaceVariant,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
        actions: <Widget>[
          IconButton(
            tooltip: 'Safety number',
            onPressed: () => unawaited(RawNav.of(context).push('/safety')),
            icon: const Icon(Icons.shield_outlined),
          ),
          RawBuilder(
            builder: (context) {
              final peer = chats.peer.value;
              if (peer == null) return const SizedBox.shrink();
              return IconButton(
                tooltip: 'Chat settings',
                onPressed: () => unawaited(
                  showChatSettingsSheet(
                    context,
                    peer: peer,
                    online: chats.peerOnline,
                    lastSeen: chats.peerLastSeen,
                    self: peer.id == chats.auth.userId,
                  ),
                ),
                icon: const Icon(Icons.more_vert_rounded),
              );
            },
          ),
        ],
      ),
      backgroundColor: Colors.transparent,
      body: GlassBackdrop(
        child: _locked
            ? _LockedChatBody(onUnlock: () => setState(() => _locked = false))
            : Column(
                children: <Widget>[
                  RawBuilder(
                    builder: (context) => chats.safetyChanged.value
                        ? Container(
                            width: double.infinity,
                            color: theme.colorScheme.errorContainer,
                            padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
                            child: Row(
                              children: <Widget>[
                                Icon(
                                  Icons.warning_amber_rounded,
                                  size: 18,
                                  color: theme.colorScheme.onErrorContainer,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    "This contact's device key changed.",
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: theme.colorScheme.onErrorContainer,
                                    ),
                                  ),
                                ),
                                TextButton(
                                  onPressed: () => unawaited(
                                    RawNav.of(context).push('/safety'),
                                  ),
                                  child: const Text('Review'),
                                ),
                              ],
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                  Expanded(
                    child: RawBuilder(
                      builder: (context) {
                        final messages = chats.messages.value;
                        if (messages.isEmpty) {
                          return Center(
                            child: Text(
                              'No messages yet.\nSay hello end-to-end.',
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          );
                        }
                        return ChatMessageList(
                          messages: messages,
                          theme: theme,
                          hasOlder: chats.hasOlder.value,
                          loadingOlder: chats.loadingOlder.value,
                          onLoadOlder: () => unawaited(chats.loadOlder()),
                          mediaProgress: chats.mediaProgress.value,
                          mediaFailed: chats.mediaFailed.value,
                          mediaRevision: chats.mediaRevision.value,
                          onRetryMedia: (mediaId) =>
                              unawaited(chats.retryMedia(mediaId)),
                          onMessageLongPress: (message) =>
                              unawaited(_showMessageActions(chats, message)),
                        );
                      },
                    ),
                  ),
                  RawBuilder(
                    builder: (context) {
                      final progress = chats.uploadProgress.value;
                      if (progress == null) return const SizedBox.shrink();
                      return Padding(
                        padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
                        child: Row(
                          children: <Widget>[
                            Expanded(
                              child: LinearProgressIndicator(
                                value: progress > 0 ? progress : null,
                                borderRadius: BorderRadius.circular(999),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Text(
                              'Uploading…',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                  SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
                      child: GlassPanel(
                        padding: const EdgeInsets.fromLTRB(4, 4, 6, 4),
                        borderRadius: 26,
                        blur: 18,
                        child: Row(
                          children: <Widget>[
                            IconButton(
                              tooltip: 'Photo or video',
                              onPressed: _sending
                                  ? null
                                  : () => unawaited(_chooseMedia(chats)),
                              icon: const Icon(
                                Icons.add_photo_alternate_outlined,
                              ),
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: TextField(
                                controller: _controller,
                                textInputAction: TextInputAction.send,
                                onSubmitted: (_) => unawaited(_send(chats)),
                                onChanged: (_) => _onTypingChanged(chats),
                                minLines: 1,
                                maxLines: 5,
                                decoration: const InputDecoration(
                                  hintText: 'Message',
                                  border: OutlineInputBorder(),
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: _recording
                                  ? 'Stop recording'
                                  : 'Voice message',
                              onPressed: _sending
                                  ? null
                                  : () => unawaited(_toggleRecording(chats)),
                              icon: Icon(
                                _recording
                                    ? Icons.stop_circle_rounded
                                    : Icons.mic_none_rounded,
                                color: _recording
                                    ? theme.colorScheme.error
                                    : null,
                              ),
                            ),
                            const SizedBox(width: 4),
                            IconButton.filled(
                              onPressed: _sending || _recording
                                  ? null
                                  : () => unawaited(_send(chats)),
                              icon: _sending
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(Icons.arrow_upward_rounded),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

class _LockedChatBody extends StatelessWidget {
  const _LockedChatBody({required this.onUnlock});

  final VoidCallback onUnlock;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scope = RawScopeProvider.of(context);
    final chats = scope.read<ChatStore>();
    final lock = scope.read<ChatLockService>();
    final peerId = chats.peer.value?.id;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              Icons.lock_outline_rounded,
              size: 46,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 14),
            Text(
              'This chat is locked',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Unlock to read and send messages.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: () async {
                final ok = await ensureChatUnlocked(
                  context,
                  lock,
                  peerUserId: peerId,
                );
                if (ok) onUnlock();
              },
              icon: const Icon(Icons.lock_open_rounded),
              label: const Text('Unlock chat'),
            ),
          ],
        ),
      ),
    );
  }
}

String _lastSeenLabel(DateTime at) {
  final local = at.toLocal();
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(local.year, local.month, local.day);
  final time =
      '${local.hour.toString().padLeft(2, '0')}:'
      '${local.minute.toString().padLeft(2, '0')}';
  if (day == today) return 'today at $time';
  if (day == today.subtract(const Duration(days: 1))) {
    return 'yesterday at $time';
  }
  return '${local.day}/${local.month}/${local.year} at $time';
}

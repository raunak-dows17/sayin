// Flutter 3.50 Material migration; raw_lib's widgets use Flutter Material.
// ignore_for_file: deprecated_member_use, migrate_design_widgets
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:raw_lib/raw_lib.dart';

import 'package:sayin/features/chat/domain/message_repository.dart';
import 'package:sayin/features/chat/presentation/chat_store.dart';

class ChatPage extends StatefulWidget {
  const ChatPage({super.key});

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final _controller = TextEditingController();
  bool _started = false;
  bool _sending = false;
  Timer? _syncTimer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final chats = RawScopeProvider.of(context).read<ChatStore>();
    unawaited(_sync(chats));
    _syncTimer = Timer.periodic(
      const Duration(seconds: 5),
      (_) => unawaited(_sync(chats)),
    );
  }

  Future<void> _sync(ChatStore chats) async {
    try {
      await chats.flushOutbox();
      await chats.syncIncoming();
    } on Object {
      // Offline is expected; the next interval retries.
    }
  }

  @override
  void dispose() {
    _syncTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _send(ChatStore chats) async {
    final text = _controller.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    _controller.clear();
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

  @override
  Widget build(BuildContext context) {
    final chats = RawScopeProvider.of(context).read<ChatStore>();
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: RawBuilder(
          builder: (context) => Text(chats.peer.value?.label ?? 'Chat'),
        ),
      ),
      body: Column(
        children: <Widget>[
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
                return ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                  itemCount: messages.length,
                  itemBuilder: (context, index) =>
                      _Bubble(message: messages[index], theme: theme),
                );
              },
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => unawaited(_send(chats)),
                      minLines: 1,
                      maxLines: 5,
                      decoration: const InputDecoration(
                        hintText: 'Message',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  IconButton.filled(
                    onPressed: _sending ? null : () => unawaited(_send(chats)),
                    icon: _sending
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.arrow_upward_rounded),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.message, required this.theme});

  final LocalMessage message;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    final outgoing = message.direction == MessageDirection.outgoing;
    final background = outgoing
        ? theme.colorScheme.primary
        : theme.colorScheme.surfaceContainerHighest;
    final foreground = outgoing
        ? theme.colorScheme.onPrimary
        : theme.colorScheme.onSurface;

    return Align(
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
            Text(
              message.body,
              style: TextStyle(color: foreground, fontSize: 15),
            ),
            const SizedBox(height: 4),
            Text(
              outgoing ? _stateLabel(message.state) : _time(message.sentAt),
              style: theme.textTheme.labelSmall?.copyWith(
                color: foreground.withValues(alpha: 0.7),
              ),
            ),
          ],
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

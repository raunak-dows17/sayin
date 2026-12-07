// Flutter 3.50 Material migration; raw_lib's widgets use Flutter Material.
// ignore_for_file: deprecated_member_use, migrate_design_widgets
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:raw_lib/raw_lib.dart';

import 'package:sayin/core/security/chat_lock_service.dart';
import 'package:sayin/core/ui/glass.dart';
import 'package:sayin/features/chat/presentation/chat_preferences_store.dart';
import 'package:sayin/features/contacts/domain/contact_repository.dart';
import 'package:sayin/features/media/presentation/contact_avatar.dart';

Future<void> showChatSettingsSheet(
  BuildContext context, {
  required Contact peer,
  required bool online,
  DateTime? lastSeen,
  bool self = false,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (context) => _ChatSettingsSheet(
      peer: peer,
      online: online,
      lastSeen: lastSeen,
      self: self,
    ),
  );
}

class _ChatSettingsSheet extends StatefulWidget {
  const _ChatSettingsSheet({
    required this.peer,
    required this.online,
    required this.lastSeen,
    required this.self,
  });

  final Contact peer;
  final bool online;
  final DateTime? lastSeen;
  final bool self;

  @override
  State<_ChatSettingsSheet> createState() => _ChatSettingsSheetState();
}

class _ChatSettingsSheetState extends State<_ChatSettingsSheet> {
  bool _busy = false;

  Future<void> _setLocked(
    ChatPreferencesStore prefs,
    ChatLockService lock,
    bool enabled,
  ) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (enabled) {
        if (!await lock.hasPin) {
          if (!mounted) return;
          final pin = await _askForPin(
            context,
            title: 'Create a chat PIN',
            confirm: true,
          );
          if (pin == null || !mounted) return;
          await lock.setPin(pin);
        }
      } else {
        final ok = await _verifyPin(
          context,
          lock,
          title: 'Enter your chat PIN',
        );
        if (!ok || !mounted) return;
      }
      await prefs.setLocked(widget.peer.id, enabled);
      if (mounted) setState(() {});
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scope = RawScopeProvider.of(context);
    final prefs = scope.read<ChatPreferencesStore>();
    final lock = scope.read<ChatLockService>();
    final value = prefs.forPeer(widget.peer.id);

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: GlassPanel(
          borderRadius: 30,
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 42,
                height: 4,
                decoration: BoxDecoration(
                  color: theme.colorScheme.onSurfaceVariant.withValues(
                    alpha: 0.25,
                  ),
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: <Widget>[
                  ContactAvatar(
                    label: widget.peer.label,
                    mediaId: widget.peer.avatarMediaId,
                    radius: 26,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          widget.peer.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          selfStatus(
                            self: widget.self,
                            online: widget.online,
                            lastSeen: widget.lastSeen,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              SwitchListTile.adaptive(
                value: value.locked,
                onChanged: _busy
                    ? null
                    : (next) => unawaited(_setLocked(prefs, lock, next)),
                secondary: const Icon(Icons.lock_outline_rounded),
                title: const Text('Lock chat'),
                subtitle: const Text(
                  'Require your chat PIN before opening this conversation.',
                ),
              ),
              SwitchListTile.adaptive(
                value: value.muted,
                onChanged: _busy
                    ? null
                    : (next) => unawaited(prefs.setMuted(widget.peer.id, next)),
                secondary: const Icon(Icons.notifications_off_outlined),
                title: const Text('Mute notifications'),
                subtitle: const Text('Keep this chat quiet on this device.'),
              ),
              const Divider(height: 22),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.shield_outlined),
                title: const Text('Safety number'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () {
                  Navigator.of(context).pop();
                  unawaited(RawNav.of(context).push('/safety'));
                },
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.alternate_email_rounded),
                title: Text('@${widget.peer.username}'),
                trailing: IconButton(
                  tooltip: 'Copy username',
                  onPressed: () {
                    unawaited(
                      Clipboard.setData(
                        ClipboardData(text: '@${widget.peer.username}'),
                      ),
                    );
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Username copied')),
                    );
                  },
                  icon: const Icon(Icons.copy_rounded),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String selfStatus({
  required bool self,
  required bool online,
  DateTime? lastSeen,
}) {
  if (self) return 'Notes to self';
  if (online) return 'online';
  if (lastSeen == null) return 'offline';
  return 'last seen ${lastSeenLabel(lastSeen)}';
}

String lastSeenLabel(DateTime at) {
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

Future<bool> ensureChatUnlocked(
  BuildContext context,
  ChatLockService lock,
) async {
  if (!await lock.hasPin) return true;
  if (!context.mounted) return false;
  return await _verifyPin(context, lock, title: 'Unlock chat');
}

Future<bool> _verifyPin(
  BuildContext context,
  ChatLockService lock, {
  required String title,
}) async {
  for (var attempt = 0; attempt < 3; attempt++) {
    final pin = await _askForPin(context, title: title, confirm: false);
    if (pin == null) return false;
    if (await lock.verify(pin)) return true;
    if (!context.mounted) return false;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Wrong PIN')));
  }
  return false;
}

Future<String?> _askForPin(
  BuildContext context, {
  required String title,
  required bool confirm,
}) {
  final first = TextEditingController();
  final second = TextEditingController();
  String? error;
  return showDialog<String>(
    context: context,
    builder: (context) {
      return StatefulBuilder(
        builder: (context, setState) {
          return AlertDialog(
            title: Text(title),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                TextField(
                  controller: first,
                  autofocus: true,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  maxLength: 6,
                  inputFormatters: <TextInputFormatter>[
                    FilteringTextInputFormatter.digitsOnly,
                  ],
                  decoration: InputDecoration(
                    labelText: '4–6 digit PIN',
                    errorText: error,
                  ),
                ),
                if (confirm)
                  TextField(
                    controller: second,
                    obscureText: true,
                    keyboardType: TextInputType.number,
                    maxLength: 6,
                    inputFormatters: <TextInputFormatter>[
                      FilteringTextInputFormatter.digitsOnly,
                    ],
                    decoration: const InputDecoration(labelText: 'Confirm PIN'),
                  ),
              ],
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () {
                  final value = first.text.trim();
                  if (value.length < 4) {
                    setState(() => error = 'Use at least 4 digits');
                    return;
                  }
                  if (confirm && value != second.text.trim()) {
                    setState(() => error = 'PINs do not match');
                    return;
                  }
                  Navigator.of(context).pop(value);
                },
                child: Text(confirm ? 'Set PIN' : 'Unlock'),
              ),
            ],
          );
        },
      );
    },
  ).whenComplete(() {
    first.dispose();
    second.dispose();
  });
}

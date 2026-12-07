// Flutter 3.50 Material migration; raw_lib's widgets use Flutter Material.
// ignore_for_file: deprecated_member_use, migrate_design_widgets
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:raw_lib/raw_lib.dart';

import 'package:sayin/core/ui/glass.dart';
import 'package:sayin/features/contacts/domain/contact_repository.dart';
import 'package:sayin/features/media/presentation/contact_avatar.dart';

Future<void> showContactProfileSheet(
  BuildContext context, {
  required Contact contact,
  required bool online,
  DateTime? lastSeen,
  bool self = false,
}) {
  final theme = Theme.of(context);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (context) {
      return SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: GlassPanel(
            borderRadius: 30,
            padding: const EdgeInsets.fromLTRB(22, 18, 22, 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Center(
                  child: Container(
                    width: 42,
                    height: 4,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.onSurfaceVariant.withValues(
                        alpha: 0.25,
                      ),
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                const SizedBox(height: 22),
                Row(
                  children: <Widget>[
                    ContactAvatar(
                      label: contact.label,
                      mediaId: contact.avatarMediaId,
                      radius: 34,
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            contact.label,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.headlineSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '@${contact.username}',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 6),
                          _PresenceLine(
                            online: online,
                            lastSeen: lastSeen,
                            self: self,
                            theme: theme,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 22),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest.withValues(
                      alpha: 0.55,
                    ),
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Row(
                    children: <Widget>[
                      Icon(
                        Icons.enhanced_encryption_rounded,
                        color: theme.colorScheme.primary,
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Messages and media in this chat are '
                          'end-to-end encrypted.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () {
                          Navigator.of(context).pop();
                          unawaited(RawNav.of(context).push('/safety'));
                        },
                        icon: const Icon(Icons.shield_outlined),
                        label: const Text('Safety number'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.chat_bubble_outline_rounded),
                        label: Text(self ? 'Notes' : 'Message'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class _PresenceLine extends StatelessWidget {
  const _PresenceLine({
    required this.online,
    required this.lastSeen,
    required this.self,
    required this.theme,
  });

  final bool online;
  final DateTime? lastSeen;
  final bool self;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    final text = self
        ? 'You'
        : online
        ? 'online'
        : lastSeen == null
        ? 'offline'
        : 'last seen ${_lastSeenLabel(lastSeen!)}';
    return Text(
      text,
      style: theme.textTheme.labelMedium?.copyWith(
        color: self || online
            ? theme.colorScheme.secondary
            : theme.colorScheme.onSurfaceVariant,
        fontWeight: FontWeight.w600,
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

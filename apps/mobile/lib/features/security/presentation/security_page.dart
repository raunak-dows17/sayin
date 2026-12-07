// Flutter 3.50 Material migration; raw_lib's widgets use Flutter Material.
// ignore_for_file: deprecated_member_use, migrate_design_widgets
import 'package:flutter/material.dart';

/// Plain-language explanation of Sayin's privacy model.
class SecurityPage extends StatelessWidget {
  const SecurityPage({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Privacy & security')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
        children: <Widget>[
          Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              color: theme.colorScheme.primaryContainer,
              borderRadius: BorderRadius.circular(24),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Icon(
                  Icons.lock_rounded,
                  color: theme.colorScheme.onPrimaryContainer,
                  size: 32,
                ),
                const SizedBox(height: 14),
                Text(
                  'Only you and the person you message can read your chats.',
                  style: theme.textTheme.titleLarge?.copyWith(
                    color: theme.colorScheme.onPrimaryContainer,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Messages are locked on your device before they leave it. '
                  "Sayin's server passes them along without the keys to open "
                  'them.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onPrimaryContainer,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 26),
          const _Point(
            icon: Icons.enhanced_encryption_rounded,
            title: 'End-to-end encrypted messages',
            body:
                'Every message gets its own encryption key. The key is locked '
                "separately for each of the recipient's devices, so the "
                'server never sees your words or photos in the clear.',
          ),
          const _Point(
            icon: Icons.autorenew_rounded,
            title: 'Fresh keys as you talk',
            body:
                'Every message advances a ratchet and derives a fresh key. '
                'Old message keys are discarded, so a future key cannot open '
                'past messages.',
          ),
          const _Point(
            icon: Icons.photo_library_outlined,
            title: 'Private photos and videos',
            body:
                'Media you send in a chat is encrypted on your device before '
                'upload. The decryption key travels inside the encrypted '
                'message, not alongside the file.',
          ),
          const _Point(
            icon: Icons.phone_iphone_rounded,
            title: 'Your history stays with you',
            body:
                'Chats, media, and your contact trust list live in this '
                "device's encrypted storage. A new device restores your "
                'identity but starts with an empty history.',
          ),
          const _Point(
            icon: Icons.verified_user_outlined,
            title: 'You can verify a contact',
            body:
                'Open a chat and tap the shield to compare a safety number. '
                'If the number changes, Sayin warns you and pauses sending '
                'until you verify the new device.',
          ),
          const _Point(
            icon: Icons.visibility_off_outlined,
            title: 'What the server can see',
            body:
                'The server needs your username, accepted contacts, device '
                'keys, delivery timing, and encrypted file sizes to route '
                'messages. It cannot read message text, chat media, or your '
                'local history.',
          ),
          const _Point(
            icon: Icons.badge_outlined,
            title: 'Profile photos work differently',
            body:
                'A profile photo is shown to you and your accepted contacts. '
                'Unlike chat media, profile photos are not end-to-end '
                'encrypted in this version.',
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Icon(
                    Icons.lightbulb_outline_rounded,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'For the strongest protection, verify safety numbers '
                      'in person. Anyone who controls both devices can still '
                      'read the conversation.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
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

class _Point extends StatelessWidget {
  const _Point({required this.icon, required this.title, required this.body});

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: theme.colorScheme.secondaryContainer,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              icon,
              size: 21,
              color: theme.colorScheme.onSecondaryContainer,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(title, style: theme.textTheme.titleMedium),
                const SizedBox(height: 4),
                Text(
                  body,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    height: 1.45,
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

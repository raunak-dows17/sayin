// Flutter 3.50 Material migration; raw_lib's widgets use Flutter Material.
// ignore_for_file: deprecated_member_use, migrate_design_widgets
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:raw_lib/raw_lib.dart';

import 'package:sayin/app/theme.dart';
import 'package:sayin/features/chat/presentation/chat_store.dart';

class SafetyPage extends StatefulWidget {
  const SafetyPage({super.key});

  @override
  State<SafetyPage> createState() => _SafetyPageState();
}

class _SafetyPageState extends State<SafetyPage> {
  bool _started = false;
  bool _verifying = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    unawaited(
      RawScopeProvider.of(context)
          .read<ChatStore>()
          .refreshTrust()
          .catchError((Object _) {}),
    );
  }

  Future<void> _verify(ChatStore chats) async {
    setState(() => _verifying = true);
    try {
      await chats.verifySafety();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Safety number marked as verified.')),
        );
      }
    } finally {
      if (mounted) setState(() => _verifying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final chats = RawScopeProvider.of(context).read<ChatStore>();
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Safety number')),
      body: RawBuilder(
        builder: (context) {
          final peer = chats.peer.value;
          final trust = chats.trust.value;
          final number =
              chats.observedSafetyNumber.value ?? trust?.safetyNumber ?? '—';
          final changed = chats.safetyChanged.value;
          final verified = trust?.verified ?? false;
          return ListView(
            padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
            children: <Widget>[
              Icon(
                verified && !changed
                    ? Icons.verified_user_rounded
                    : Icons.shield_outlined,
                size: 44,
                color: changed
                    ? theme.colorScheme.error
                    : verified
                    ? SayinTheme.mint
                    : theme.colorScheme.primary,
              ),
              const SizedBox(height: 14),
              Text(
                peer?.label ?? 'Contact',
                style: theme.textTheme.headlineSmall,
              ),
              const SizedBox(height: 8),
              Text(
                'Compare this number with ${peer?.label ?? 'your contact'} in '
                'person or over another trusted channel. If it matches, mark '
                'the contact as verified.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              if (changed) ...<Widget>[
                const SizedBox(height: 20),
                _Warning(
                  title: 'Device key changed',
                  body:
                      'The keys for this contact are different from the ones '
                      'you saw before. Verify the new number before sending.',
                  theme: theme,
                ),
              ],
              const SizedBox(height: 26),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 20,
                ),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: theme.colorScheme.outlineVariant),
                ),
                child: SelectableText(
                  number,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontFamily: 'monospace',
                    height: 1.7,
                    letterSpacing: 0.6,
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Row(
                children: <Widget>[
                  Icon(
                    verified && !changed
                        ? Icons.check_circle_rounded
                        : Icons.info_outline_rounded,
                    size: 18,
                    color: verified && !changed
                        ? SayinTheme.mint
                        : theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      verified && !changed
                          ? 'Marked as verified'
                          : 'Not verified on this device',
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                ],
              ),
              if (trust?.verifiedAt case final at?) ...<Widget>[
                const SizedBox(height: 4),
                Text(
                  'Last verified ${at.toLocal()}',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
              const SizedBox(height: 28),
              FilledButton.icon(
                onPressed: _verifying || (verified && !changed)
                    ? null
                    : () => unawaited(_verify(chats)),
                icon: _verifying
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.verified_user_outlined),
                label: Text(
                  verified && !changed ? 'Verified' : 'Mark as verified',
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Warning extends StatelessWidget {
  const _Warning({
    required this.title,
    required this.body,
    required this.theme,
  });

  final String title;
  final String body;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            title,
            style: theme.textTheme.titleSmall?.copyWith(
              color: theme.colorScheme.onErrorContainer,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            body,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onErrorContainer,
            ),
          ),
        ],
      ),
    );
  }
}

import 'dart:async';

// Flutter 3.50 moves Material to package:material_ui, but raw_lib's RawApp
// still accepts Flutter's ThemeData. Keep the compatible import for now.
// ignore_for_file: deprecated_member_use, migrate_design_widgets
import 'package:flutter/material.dart';
import 'package:raw_lib/raw_lib.dart';

import 'package:sayin/app/theme.dart';
import 'package:sayin/features/auth/presentation/auth_store.dart';
import 'package:sayin/features/chat/presentation/chat_store.dart';
import 'package:sayin/features/contacts/domain/contact_repository.dart';
import 'package:sayin/features/contacts/presentation/contacts_store.dart';
import 'package:sayin/features/health/presentation/home_store.dart';
import 'package:sayin/features/media/presentation/contact_avatar.dart';

/// Home for normal users: privacy, conversations, and contacts.
class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = RawScopeProvider.of(context);
    final store = scope.read<HomeStore>();
    final auth = scope.contains<AuthStore>() ? scope.read<AuthStore>() : null;
    final theme = Theme.of(context);

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
          children: <Widget>[
            _Header(theme: theme, auth: auth),
            const SizedBox(height: 36),
            Text('Private by design.', style: theme.textTheme.displaySmall),
            const SizedBox(height: 12),
            Text(
              'End-to-end encrypted conversations, photos, and videos, with '
              'history that stays on your device.',
              style: theme.textTheme.bodyLarge?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 22),
            FilledButton.icon(
              onPressed: () => unawaited(RawNav.of(context).push('/security')),
              icon: const Icon(Icons.shield_outlined),
              label: const Text('How your privacy works'),
            ),
            const SizedBox(height: 26),
            _RecentChats(auth: auth, theme: theme),
            const SizedBox(height: 18),
            _ConnectionCard(store: store, theme: theme),
            const SizedBox(height: 18),
            const _FeatureCard(
              icon: Icons.lock_outline_rounded,
              title: 'Only the two of you can read it',
              body:
                  'Messages are locked on your device before they are sent. '
                  'Sayin cannot open them.',
            ),
            const SizedBox(height: 12),
            const _FeatureCard(
              icon: Icons.photo_library_outlined,
              title: 'Private photos and videos',
              body:
                  'Chat media is encrypted before upload and saved in this '
                  "device's protected storage.",
            ),
            const SizedBox(height: 12),
            const _FeatureCard(
              icon: Icons.smartphone_rounded,
              title: 'Your history stays here',
              body:
                  'Chats and media live on this phone. A new device starts '
                  'with a clean history.',
            ),
            const SizedBox(height: 12),
            const _FeatureCard(
              icon: Icons.verified_user_outlined,
              title: 'Verify the person you talk to',
              body:
                  'Compare a safety number from the chat. Sayin warns you if '
                  'their device key changes.',
            ),
            const SizedBox(height: 28),
            Center(
              child: Text(
                'Sayin · Private conversations, by default',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.theme, this.auth});

  final ThemeData theme;
  final AuthStore? auth;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: theme.colorScheme.primary,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Icon(
            Icons.forum_rounded,
            color: theme.colorScheme.onPrimary,
            size: 22,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                'SAYIN',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  letterSpacing: 3,
                ),
              ),
              Text(
                'Private conversations',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  letterSpacing: 0.8,
                ),
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: 'Contacts',
          onPressed: () => unawaited(RawNav.of(context).push('/contacts')),
          icon: const Icon(Icons.people_outline_rounded),
        ),
        if (auth?.account.value != null)
          PopupMenuButton<String>(
            tooltip: auth!.account.value!.label,
            onSelected: (value) {
              if (value == 'profile') {
                unawaited(RawNav.of(context).push('/profile'));
              } else if (value == 'security') {
                unawaited(RawNav.of(context).push('/security'));
              } else if (value == 'signout') {
                unawaited(auth!.signOut());
                unawaited(RawNav.of(context).go('/login'));
              }
            },
            itemBuilder: (context) => const <PopupMenuEntry<String>>[
              PopupMenuItem(
                value: 'security',
                child: Text('Privacy & security'),
              ),
              PopupMenuItem(value: 'signout', child: Text('Sign out')),
            ],
            child: CircleAvatar(
              radius: 18,
              backgroundColor: theme.colorScheme.secondaryContainer,
              foregroundColor: theme.colorScheme.onSecondaryContainer,
              child: Text(
                auth!.account.value!.label.characters.first.toUpperCase(),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ),
      ],
    );
  }
}

class _RecentChats extends StatefulWidget {
  const _RecentChats({required this.auth, required this.theme});

  final AuthStore? auth;
  final ThemeData theme;

  @override
  State<_RecentChats> createState() => _RecentChatsState();
}

class _RecentChatsState extends State<_RecentChats> {
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final scope = RawScopeProvider.of(context);
    if (!scope.contains<ChatStore>() || !scope.contains<ContactsStore>()) {
      return;
    }
    final chats = scope.read<ChatStore>();
    final contacts = scope.read<ContactsStore>();
    unawaited(() async {
      try {
        await contacts.refreshContacts();
        await chats.flushOutbox();
        await chats.syncIncoming();
      } on Object {
        // The home screen still works offline.
      }
      await chats.refreshChats();
    }());
  }

  Future<void> _open(ChatStore chats, Contact contact) async {
    await chats.open(contact);
    if (mounted) await RawNav.of(context).push('/chat');
  }

  @override
  Widget build(BuildContext context) {
    final scope = RawScopeProvider.of(context);
    if (!scope.contains<ChatStore>() || !scope.contains<ContactsStore>()) {
      return const SizedBox.shrink();
    }
    final chats = scope.read<ChatStore>();
    final contacts = scope.read<ContactsStore>();
    final account = widget.auth?.account.value;
    final self = account == null
        ? null
        : selfContact(userId: account.id, username: account.username);
    final theme = widget.theme;

    return RawBuilder(
      builder: (context) {
        final known = <String, Contact>{
          for (final contact in contacts.contacts.value.accepted)
            contact.id: contact,
        };
        if (self != null) {
          known[self.id] = self;
        }
        final summaries = chats.chats.value
            .where((summary) => summary.peerUserId != self?.id)
            .take(4)
            .toList();

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    'Recent chats',
                    style: theme.textTheme.titleLarge,
                  ),
                ),
                TextButton(
                  onPressed: () => unawaited(RawNav.of(context).push('/chats')),
                  child: const Text('See all'),
                ),
              ],
            ),
            const SizedBox(height: 6),
            if (self != null)
              Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: const ContactAvatar(label: 'N'),
                  title: Text(self.label),
                  subtitle: const Text('Notes, links, and files for yourself'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => unawaited(_open(chats, self)),
                ),
              ),
            for (final summary in summaries)
              Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: ContactAvatar(
                    label: known[summary.peerUserId]?.label ?? '?',
                    mediaId: known[summary.peerUserId]?.avatarMediaId,
                  ),
                  title: Text(
                    known[summary.peerUserId]?.label ?? 'Conversation',
                  ),
                  subtitle: Text(
                    summary.lastBody,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => unawaited(
                    _open(
                      chats,
                      known[summary.peerUserId] ??
                          Contact(id: summary.peerUserId, username: 'unknown'),
                    ),
                  ),
                ),
              ),
            if (summaries.isEmpty)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.forum_outlined),
                  title: const Text('Start a conversation'),
                  subtitle: const Text('Find someone in Contacts.'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => unawaited(RawNav.of(context).push('/contacts')),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _ConnectionCard extends StatelessWidget {
  const _ConnectionCard({required this.store, required this.theme});

  final HomeStore store;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    return RawBuilder(
      builder: (context) {
        final state = store.check.state.value;
        final isLoading = state.isLoading;
        final connected = state.dataOrNull != null;
        final failed = state.errorOrNull != null;
        final label = isLoading
            ? 'Checking your connection…'
            : connected
            ? 'You are connected'
            : failed
            ? 'Sayin is unreachable'
            : 'Not checked yet';
        final detail = connected
            ? 'New messages can arrive in real time.'
            : failed
            ? 'Check your internet connection and try again.'
            : 'Sayin will check again when you send or refresh.';
        final color = connected
            ? SayinTheme.mint
            : failed
            ? theme.colorScheme.error
            : theme.colorScheme.onSurfaceVariant;

        return Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Row(
              children: <Widget>[
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(label, style: theme.textTheme.titleMedium),
                      const SizedBox(height: 3),
                      Text(
                        detail,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Check connection',
                  onPressed: isLoading
                      ? null
                      : () => unawaited(store.checkBackend()),
                  icon: isLoading
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh_rounded),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _FeatureCard extends StatelessWidget {
  const _FeatureCard({
    required this.icon,
    required this.title,
    required this.body,
  });

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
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
                color: theme.colorScheme.onSecondaryContainer,
                size: 21,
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
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

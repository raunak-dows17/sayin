import 'dart:async';

// Flutter 3.50 moves Material to package:material_ui, but raw_lib's RawApp
// still accepts Flutter's ThemeData. Keep the compatible import for now.
// ignore_for_file: deprecated_member_use, migrate_design_widgets
import 'package:flutter/material.dart';
import 'package:raw_lib/raw_lib.dart';

import 'package:sayin/features/auth/presentation/auth_store.dart';
import 'package:sayin/features/chat/domain/message_repository.dart';
import 'package:sayin/features/chat/presentation/chat_store.dart';
import 'package:sayin/features/contacts/domain/contact_repository.dart';
import 'package:sayin/features/contacts/presentation/contacts_store.dart';
import 'package:sayin/features/media/presentation/contact_avatar.dart';

/// Home for normal users: privacy, conversations, and contacts.
class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = RawScopeProvider.of(context);
    final auth = scope.contains<AuthStore>() ? scope.read<AuthStore>() : null;
    final theme = Theme.of(context);

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
          children: <Widget>[
            _Header(theme: theme, auth: auth),
            const SizedBox(height: 30),
            Text('Your chats', style: theme.textTheme.displaySmall),
            const SizedBox(height: 16),
            _RecentChats(auth: auth, theme: theme),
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
        if (auth?.account.value case final account?)
          PopupMenuButton<String>(
            tooltip: account.label,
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
                value: 'profile',
                child: Text('Profile & settings'),
              ),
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
                account.label.characters.first.toUpperCase(),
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
        ChatSummary? selfSummary;
        for (final summary in chats.chats.value) {
          if (summary.peerUserId == self?.id) {
            selfSummary = summary;
            break;
          }
        }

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
                  subtitle: Text(
                    selfSummary?.lastBody ?? '@${self.username}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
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

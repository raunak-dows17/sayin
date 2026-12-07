// Flutter 3.50 Material migration; raw_lib's widgets use Flutter Material.
// ignore_for_file: deprecated_member_use, migrate_design_widgets
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:raw_lib/raw_lib.dart';

import 'package:sayin/core/security/chat_lock_service.dart';
import 'package:sayin/features/auth/presentation/auth_store.dart';
import 'package:sayin/features/chat/domain/message_repository.dart';
import 'package:sayin/features/chat/presentation/chat_preferences_store.dart';
import 'package:sayin/features/chat/presentation/chat_settings_sheet.dart';
import 'package:sayin/features/chat/presentation/chat_store.dart';
import 'package:sayin/features/contacts/domain/contact_repository.dart';
import 'package:sayin/features/contacts/presentation/contacts_store.dart';
import 'package:sayin/features/media/presentation/contact_avatar.dart';

class ChatsPage extends StatefulWidget {
  const ChatsPage({super.key});

  @override
  State<ChatsPage> createState() => _ChatsPageState();
}

class _ChatsPageState extends State<ChatsPage> with WidgetsBindingObserver {
  bool _loaded = false;
  ChatStore? _chats;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    final scope = RawScopeProvider.of(context);
    final chats = scope.read<ChatStore>();
    final contacts = scope.read<ContactsStore>();
    _chats = chats;
    unawaited(() async {
      await contacts.refreshContacts();
      await chats.flushOutbox();
      await _sync(chats);
    }());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    final chats = _chats;
    if (chats != null) unawaited(_sync(chats));
  }

  Future<void> _sync(ChatStore chats) async {
    try {
      await chats.syncIncoming();
    } on Object {
      // The live socket retries automatically; the page stays usable offline.
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _open(ChatStore chats, Contact contact) async {
    final scope = RawScopeProvider.of(context);
    final prefs = scope.read<ChatPreferencesStore>();
    if (prefs.forPeer(contact.id).locked) {
      final ok = await ensureChatUnlocked(
        context,
        scope.read<ChatLockService>(),
      );
      if (!ok || !mounted) return;
    }
    await chats.open(contact);
    if (mounted) await RawNav.of(context).push('/chat');
  }

  @override
  Widget build(BuildContext context) {
    final scope = RawScopeProvider.of(context);
    final chats = scope.read<ChatStore>();
    final contacts = scope.read<ContactsStore>();
    final auth = scope.contains<AuthStore>() ? scope.read<AuthStore>() : null;
    final account = auth?.account.value;
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Chats'),
        actions: <Widget>[
          IconButton(
            tooltip: 'Contacts',
            onPressed: () => unawaited(RawNav.of(context).push('/contacts')),
            icon: const Icon(Icons.people_outline_rounded),
          ),
        ],
      ),
      body: RawBuilder(
        builder: (context) {
          final self = account == null
              ? null
              : selfContact(
                  userId: account.id,
                  username: account.username,
                  displayName: account.displayName,
                  avatarMediaId: account.avatarMediaId,
                );
          final summaries = chats.chats.value
              .where((summary) => summary.peerUserId != self?.id)
              .toList();
          ChatSummary? selfSummary;
          for (final summary in chats.chats.value) {
            if (summary.peerUserId == self?.id) {
              selfSummary = summary;
              break;
            }
          }
          if (chats.loading.value && summaries.isEmpty && self == null) {
            return const Center(child: CircularProgressIndicator());
          }
          if (summaries.isEmpty && self == null) {
            return _EmptyChats(theme: theme);
          }
          final known = <String, Contact>{
            for (final contact in <Contact>[
              ...contacts.contacts.value.accepted,
              ...contacts.contacts.value.outgoing,
              ...contacts.contacts.value.incoming,
            ])
              contact.id: contact,
          };
          if (self != null) known[self.id] = self;
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
            children: <Widget>[
              if (self != null)
                Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    leading: ContactAvatar(
                      label: self.label,
                      mediaId: self.avatarMediaId,
                    ),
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
                      label:
                          (known[summary.peerUserId] ??
                                  self ??
                                  Contact(
                                    id: summary.peerUserId,
                                    username: 'unknown',
                                  ))
                              .label,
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
                    trailing: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: <Widget>[
                        Text(
                          _time(summary.lastAt),
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        if (summary.unreadCount > 0) ...<Widget>[
                          const SizedBox(height: 4),
                          Badge.count(count: summary.unreadCount),
                        ],
                      ],
                    ),
                    onTap: () => unawaited(
                      _open(
                        chats,
                        known[summary.peerUserId] ??
                            Contact(
                              id: summary.peerUserId,
                              username: 'unknown',
                            ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  static String _time(DateTime value) {
    final local = value.toLocal();
    final now = DateTime.now();
    if (local.year == now.year &&
        local.month == now.month &&
        local.day == now.day) {
      return '${local.hour.toString().padLeft(2, '0')}:'
          '${local.minute.toString().padLeft(2, '0')}';
    }
    return '${local.month}/${local.day}';
  }
}

class _EmptyChats extends StatelessWidget {
  const _EmptyChats({required this.theme});

  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: theme.colorScheme.secondaryContainer,
                borderRadius: BorderRadius.circular(24),
              ),
              child: Icon(
                Icons.forum_outlined,
                color: theme.colorScheme.onSecondaryContainer,
                size: 32,
              ),
            ),
            const SizedBox(height: 18),
            Text('No conversations yet', style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(
              'Open a contact to send the first end-to-end encrypted message.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 22),
            FilledButton.icon(
              onPressed: () => unawaited(RawNav.of(context).push('/contacts')),
              icon: const Icon(Icons.people_outline_rounded),
              label: const Text('Open contacts'),
            ),
          ],
        ),
      ),
    );
  }
}

import 'dart:async';

// Flutter 3.50 moves Material to package:material_ui, but raw_lib's RawApp
// still accepts Flutter's ThemeData. Keep the compatible import for now.
// ignore_for_file: deprecated_member_use, migrate_design_widgets
import 'package:flutter/material.dart';
import 'package:raw_lib/raw_lib.dart';

import 'package:sayin/core/live/live_gateway.dart';
import 'package:sayin/core/ui/glass.dart';
import 'package:sayin/features/auth/presentation/auth_store.dart';
import 'package:sayin/features/chat/domain/message_repository.dart';
import 'package:sayin/features/chat/presentation/chat_preferences_store.dart';
import 'package:sayin/features/chat/presentation/chat_settings_sheet.dart';
import 'package:sayin/features/chat/presentation/chat_store.dart';
import 'package:sayin/features/chat/presentation/open_chat.dart';
import 'package:sayin/features/contacts/domain/contact_repository.dart';
import 'package:sayin/features/contacts/presentation/contacts_store.dart';
import 'package:sayin/features/media/presentation/contact_avatar.dart';

/// The chats tab: every conversation, newest first.
class HomePage extends StatelessWidget {
  const HomePage({super.key, this.onOpenContacts});

  /// Switches the shell to the Contacts tab from the empty state.
  final VoidCallback? onOpenContacts;

  @override
  Widget build(BuildContext context) {
    final scope = RawScopeProvider.of(context);
    final auth = scope.contains<AuthStore>() ? scope.read<AuthStore>() : null;
    final chats = scope.contains<ChatStore>() ? scope.read<ChatStore>() : null;
    final theme = Theme.of(context);

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: GlassBackdrop(
        child: SafeArea(
          child: RefreshIndicator(
            onRefresh: () async {
              if (chats == null) return;
              try {
                await chats.refreshAll();
              } on Object {
                // The swipe still ends; reconnect and resume retry.
              }
            },
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 120),
              children: <Widget>[
                _Header(theme: theme, auth: auth),
                const SizedBox(height: 26),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text('Chats', style: theme.textTheme.displaySmall),
                    ),
                    const _LivePill(),
                  ],
                ),
                const SizedBox(height: 14),
                _ChatList(
                  auth: auth,
                  theme: theme,
                  onOpenContacts: onOpenContacts,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LivePill extends StatelessWidget {
  const _LivePill();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scope = RawScopeProvider.of(context);
    if (!scope.contains<LiveGateway>()) return const SizedBox.shrink();
    final live = scope.read<LiveGateway>();
    return RawBuilder(
      builder: (context) => AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: live.connected.value
              ? theme.colorScheme.secondaryContainer
              : theme.colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              live.connected.value
                  ? Icons.bolt_rounded
                  : Icons.cloud_off_rounded,
              size: 14,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 5),
            Text(
              live.connected.value ? 'Live' : 'Offline',
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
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
            gradient: LinearGradient(
              colors: <Color>[
                theme.colorScheme.primary,
                theme.colorScheme.secondary,
              ],
            ),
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
                'End-to-end encrypted',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  letterSpacing: 0.6,
                ),
              ),
            ],
          ),
        ),
        if (auth?.account.value case final account?)
          PopupMenuButton<String>(
            tooltip: account.label,
            onSelected: (value) {
              if (value == 'profile') {
                unawaited(RawNav.of(context).push('/profile'));
              } else if (value == 'security') {
                unawaited(RawNav.of(context).push('/security'));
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
            ],
            child: ContactAvatar(
              label: account.label,
              mediaId: account.avatarMediaId,
              radius: 20,
            ),
          ),
      ],
    );
  }
}

class _ChatList extends StatefulWidget {
  const _ChatList({
    required this.auth,
    required this.theme,
    this.onOpenContacts,
  });

  final AuthStore? auth;
  final ThemeData theme;
  final VoidCallback? onOpenContacts;

  @override
  State<_ChatList> createState() => _ChatListState();
}

class _ChatListState extends State<_ChatList> with WidgetsBindingObserver {
  bool _started = false;
  ChatStore? _chats;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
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
      // Offline is expected; reconnect and resume retry.
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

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
    _chats = chats;
    unawaited(() async {
      try {
        await contacts.refreshContacts();
      } on Object {
        // Contacts are not required to read local chats.
      }
      await _sync(chats);
    }());
  }

  Future<void> _open(Contact contact) => openChat(context, contact);

  @override
  Widget build(BuildContext context) {
    final scope = RawScopeProvider.of(context);
    if (!scope.contains<ChatStore>() || !scope.contains<ContactsStore>()) {
      return const SizedBox.shrink();
    }
    final chats = scope.read<ChatStore>();
    final contacts = scope.read<ContactsStore>();
    final prefs = scope.read<ChatPreferencesStore>();
    final account = widget.auth?.account.value;
    final self = account == null
        ? null
        : selfContact(
            userId: account.id,
            username: account.username,
            displayName: account.displayName,
            avatarMediaId: account.avatarMediaId,
          );
    return RawBuilder(
      builder: (context) {
        final known = <String, Contact>{
          for (final contact in contacts.contacts.value.accepted)
            contact.id: contact,
        };
        if (self != null) known[self.id] = self;

        ChatSummary? selfSummary;
        final summaries = <ChatSummary>[];
        for (final summary in chats.chats.value) {
          if (summary.peerUserId == self?.id) {
            selfSummary = summary;
          } else {
            summaries.add(summary);
          }
        }

        if (summaries.isEmpty && self == null) {
          return const _EmptyChats();
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (self != null)
              _ChatTile(
                contact: self,
                subtitle: prefs.forPeer(self.id).locked
                    ? 'Locked chat'
                    : selfSummary?.lastBody ?? '@${self.username}',
                at: selfSummary?.lastAt,
                unread: selfSummary?.unreadCount ?? 0,
                locked: prefs.forPeer(self.id).locked,
                muted: prefs.forPeer(self.id).muted,
                onTap: () => unawaited(_open(self)),
                onLongPress: () => unawaited(
                  showChatSettingsSheet(
                    context,
                    peer: self,
                    online: false,
                    self: true,
                  ),
                ),
              ),
            for (final summary in summaries)
              _ChatTile(
                contact:
                    known[summary.peerUserId] ??
                    Contact(id: summary.peerUserId, username: 'unknown'),
                subtitle: prefs.forPeer(summary.peerUserId).locked
                    ? 'Locked chat'
                    : summary.lastBody,
                at: summary.lastAt,
                unread: summary.unreadCount,
                locked: prefs.forPeer(summary.peerUserId).locked,
                muted: prefs.forPeer(summary.peerUserId).muted,
                onTap: () => unawaited(
                  _open(
                    known[summary.peerUserId] ??
                        Contact(id: summary.peerUserId, username: 'unknown'),
                  ),
                ),
                onLongPress: () => unawaited(
                  showChatSettingsSheet(
                    context,
                    peer:
                        known[summary.peerUserId] ??
                        Contact(id: summary.peerUserId, username: 'unknown'),
                    online: scope.read<LiveGateway>().online.value.contains(
                      summary.peerUserId,
                    ),
                    lastSeen: scope
                        .read<LiveGateway>()
                        .lastSeen
                        .value[summary.peerUserId],
                  ),
                ),
              ),
            if (summaries.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: GlassPanel(
                  child: ListTile(
                    leading: const Icon(Icons.forum_outlined),
                    title: const Text('Start a conversation'),
                    subtitle: const Text('Find someone in the Contacts tab.'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: widget.onOpenContacts,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _ChatTile extends StatelessWidget {
  const _ChatTile({
    required this.contact,
    required this.subtitle,
    required this.onTap,
    this.onLongPress,
    this.at,
    this.unread = 0,
    this.locked = false,
    this.muted = false,
  });

  final Contact contact;
  final String subtitle;
  final DateTime? at;
  final int unread;
  final bool locked;
  final bool muted;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: GlassPanel(
        padding: EdgeInsets.zero,
        borderRadius: 22,
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 4,
          ),
          leading: ContactAvatar(
            label: contact.label,
            mediaId: contact.avatarMediaId,
            radius: 24,
          ),
          title: Text(
            contact.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          subtitle: Text(
            subtitle.isEmpty ? 'Say hello' : subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (locked)
                    Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: Icon(
                        Icons.lock_rounded,
                        size: 13,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  if (muted)
                    Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: Icon(
                        Icons.notifications_off_outlined,
                        size: 13,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  if (at != null)
                    Text(
                      _timeLabel(at!),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
              if (unread > 0) ...<Widget>[
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.secondary,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    unread > 99 ? '99+' : '$unread',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSecondary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ],
          ),
          onTap: onTap,
          onLongPress: onLongPress,
        ),
      ),
    );
  }

  static String _timeLabel(DateTime value) {
    final local = value.toLocal();
    final now = DateTime.now();
    if (local.year == now.year &&
        local.month == now.month &&
        local.day == now.day) {
      return '${local.hour.toString().padLeft(2, '0')}:'
          '${local.minute.toString().padLeft(2, '0')}';
    }
    return '${local.day}/${local.month}';
  }
}

class _EmptyChats extends StatelessWidget {
  const _EmptyChats();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return GlassPanel(
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(
            Icons.lock_person_outlined,
            size: 32,
            color: theme.colorScheme.primary,
          ),
          const SizedBox(height: 14),
          Text('No chats yet', style: theme.textTheme.titleLarge),
          const SizedBox(height: 6),
          Text(
            'Add a contact and start a private conversation.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

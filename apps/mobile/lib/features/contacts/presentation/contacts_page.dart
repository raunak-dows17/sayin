import 'dart:async';

// Flutter 3.50 Material migration; raw_lib's widgets use Flutter Material.
// ignore_for_file: deprecated_member_use, migrate_design_widgets
import 'package:flutter/material.dart';
import 'package:raw_lib/raw_lib.dart';

import 'package:sayin/app/theme.dart';
import 'package:sayin/core/ui/glass.dart';
import 'package:sayin/features/auth/presentation/auth_store.dart';
import 'package:sayin/features/chat/presentation/chat_store.dart';
import 'package:sayin/features/contacts/domain/contact_repository.dart';
import 'package:sayin/features/contacts/presentation/contacts_store.dart';
import 'package:sayin/features/media/presentation/contact_avatar.dart';

class ContactsPage extends StatefulWidget {
  const ContactsPage({super.key});

  @override
  State<ContactsPage> createState() => _ContactsPageState();
}

class _ContactsPageState extends State<ContactsPage> {
  bool _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    final store = RawScopeProvider.of(context).read<ContactsStore>();
    unawaited(store.refreshContacts());
  }

  Future<void> _openChat(Contact contact) async {
    final chats = RawScopeProvider.of(context).read<ChatStore>();
    try {
      await chats.open(contact);
      if (mounted) await RawNav.of(context).push('/chat');
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.toString())));
      }
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    try {
      await action();
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.toString())));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scope = RawScopeProvider.of(context);
    final store = scope.read<ContactsStore>();
    final auth = scope.contains<AuthStore>() ? scope.read<AuthStore>() : null;
    final account = auth?.account.value;
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Contacts'),
        actions: <Widget>[
          IconButton(
            tooltip: 'Add contact',
            onPressed: () =>
                unawaited(RawNav.of(context).push('/contacts/add')),
            icon: const Icon(Icons.person_add_alt_1_rounded),
          ),
        ],
      ),
      backgroundColor: Colors.transparent,
      body: GlassBackdrop(
        child: RawBuilder(
          builder: (context) {
            final snapshot = store.contacts.value;
            final loading = store.refresh.state.value.isLoading;
            if (loading && snapshot.isEmpty) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.isEmpty) {
              return _EmptyContacts(theme: theme);
            }
            return RefreshIndicator(
              onRefresh: store.refreshContacts,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 120),
                children: <Widget>[
                  if (snapshot.incoming.isNotEmpty) ...<Widget>[
                    _SectionTitle('Requests', theme: theme),
                    for (final contact in snapshot.incoming)
                      _ContactTile(
                        contact: contact,
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            IconButton(
                              tooltip: 'Accept',
                              onPressed: () =>
                                  _run(() => store.accept(contact.id)),
                              icon: const Icon(Icons.check_rounded),
                            ),
                            IconButton(
                              tooltip: 'Decline',
                              onPressed: () =>
                                  _run(() => store.decline(contact.id)),
                              icon: const Icon(Icons.close_rounded),
                            ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 18),
                  ],
                  if (account != null) ...<Widget>[
                    _SectionTitle('You', theme: theme),
                    _ContactTile(
                      contact: selfContact(
                        userId: account.id,
                        username: account.username,
                        displayName: account.displayName,
                        avatarMediaId: account.avatarMediaId,
                      ),
                      subtitle: '@${account.username}',
                      onTap: () => unawaited(
                        _openChat(
                          selfContact(
                            userId: account.id,
                            username: account.username,
                            displayName: account.displayName,
                            avatarMediaId: account.avatarMediaId,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                  ],
                  _SectionTitle('People', theme: theme),
                  if (snapshot.accepted.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        'No accepted contacts yet.',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  for (final contact in snapshot.accepted)
                    _ContactTile(
                      contact: contact,
                      online: store.isOnline(contact.id),
                      onTap: () => unawaited(_openChat(contact)),
                      trailing: PopupMenuButton<String>(
                        onSelected: (value) {
                          if (value == 'remove') {
                            unawaited(_run(() => store.remove(contact.id)));
                          } else {
                            unawaited(_run(() => store.block(contact.id)));
                          }
                        },
                        itemBuilder: (context) =>
                            const <PopupMenuEntry<String>>[
                              PopupMenuItem(
                                value: 'remove',
                                child: Text('Remove'),
                              ),
                              PopupMenuItem(
                                value: 'block',
                                child: Text('Block'),
                              ),
                            ],
                      ),
                    ),
                  if (snapshot.outgoing.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 18),
                    _SectionTitle('Pending', theme: theme),
                    for (final contact in snapshot.outgoing)
                      _ContactTile(
                        contact: contact,
                        subtitle: 'Request sent',
                        trailing: IconButton(
                          tooltip: 'Cancel',
                          onPressed: () =>
                              _run(() => store.decline(contact.id)),
                          icon: const Icon(Icons.close_rounded),
                        ),
                      ),
                  ],
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _EmptyContacts extends StatelessWidget {
  const _EmptyContacts({required this.theme});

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
                Icons.people_outline_rounded,
                color: theme.colorScheme.onSecondaryContainer,
                size: 32,
              ),
            ),
            const SizedBox(height: 18),
            Text('No contacts yet', style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(
              'Find someone by username or email to start a conversation.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 22),
            FilledButton.icon(
              onPressed: () =>
                  unawaited(RawNav.of(context).push('/contacts/add')),
              icon: const Icon(Icons.person_add_alt_1_rounded),
              label: const Text('Find someone'),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text, {required this.theme});

  final String text;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text.toUpperCase(),
        style: theme.textTheme.labelSmall?.copyWith(
          letterSpacing: 1.4,
          fontWeight: FontWeight.w700,
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _ContactTile extends StatelessWidget {
  const _ContactTile({
    required this.contact,
    this.trailing,
    this.onTap,
    this.online = false,
    this.subtitle,
  });

  final Contact contact;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool online;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: Stack(
          clipBehavior: Clip.none,
          children: <Widget>[
            ContactAvatar(label: contact.label, mediaId: contact.avatarMediaId),
            if (online)
              Positioned(
                right: -1,
                bottom: -1,
                child: Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(
                    color: SayinTheme.mint,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: theme.colorScheme.surface,
                      width: 2,
                    ),
                  ),
                ),
              ),
          ],
        ),
        title: Text(contact.label),
        subtitle: Text(subtitle ?? '@${contact.username}'),
        trailing: trailing,
        onTap: onTap,
      ),
    );
  }
}

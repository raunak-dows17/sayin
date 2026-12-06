import 'dart:async';

// Flutter 3.50 moves Material to package:material_ui, but raw_lib's RawApp
// still accepts Flutter's ThemeData. Keep the compatible import for now.
// ignore_for_file: deprecated_member_use, migrate_design_widgets
import 'package:flutter/material.dart';
import 'package:raw_lib/raw_lib.dart';

import 'package:sayin/app/theme.dart';
import 'package:sayin/core/config/app_config.dart';
import 'package:sayin/features/auth/presentation/auth_store.dart';
import 'package:sayin/features/health/presentation/home_store.dart';

/// The foundation screen: proves the app shell, DI, state, and Rawly wiring.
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
            const SizedBox(height: 40),
            Text('Private by design.', style: theme.textTheme.displaySmall),
            const SizedBox(height: 12),
            Text(
              'End-to-end encrypted conversations, with history that stays '
              'on your device.',
              style: theme.textTheme.bodyLarge?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 28),
            _BackendCard(store: store, theme: theme),
            const SizedBox(height: 20),
            const _FeatureCard(
              icon: Icons.lock_outline_rounded,
              title: 'End-to-end encrypted',
              body: 'The server relays ciphertext and stores no messages.',
            ),
            const SizedBox(height: 12),
            const _FeatureCard(
              icon: Icons.smartphone_rounded,
              title: 'Local-first history',
              body: 'Chats live in encrypted SQLite on your phone.',
            ),
            const SizedBox(height: 12),
            const _FeatureCard(
              icon: Icons.hub_outlined,
              title: 'One protocol, every transport',
              body: 'Rawly carries HTTP, WebSocket, SSE, and raw TCP.',
            ),
            const SizedBox(height: 28),
            Center(
              child: Text(
                'Built with raw_lib · Flutter + Node',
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
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              'SAYIN',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
                letterSpacing: 3,
              ),
            ),
            Text(
              'ENCrypted conversations',
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                letterSpacing: 1.4,
              ),
            ),
          ],
        ),
        const Spacer(),
        IconButton(
          tooltip: 'Chats',
          onPressed: () => unawaited(RawNav.of(context).push('/chats')),
          icon: const Icon(Icons.forum_outlined),
        ),
        IconButton(
          tooltip: 'Contacts',
          onPressed: () => unawaited(RawNav.of(context).push('/contacts')),
          icon: const Icon(Icons.people_outline_rounded),
        ),
        if (auth?.account.value != null) ...<Widget>[
          Text(auth!.account.value!.label, style: theme.textTheme.labelLarge),
          IconButton(
            tooltip: 'Sign out',
            onPressed: () {
              unawaited(auth!.signOut());
              unawaited(RawNav.of(context).go('/login'));
            },
            icon: const Icon(Icons.logout_rounded),
          ),
        ] else
          Chip(
            label: const Text('M1'),
            visualDensity: VisualDensity.compact,
            side: BorderSide(color: theme.colorScheme.outlineVariant),
            backgroundColor: theme.colorScheme.surfaceContainerLow,
          ),
      ],
    );
  }
}

class _BackendCard extends StatelessWidget {
  const _BackendCard({required this.store, required this.theme});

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
            ? 'Checking the relay…'
            : connected
            ? 'Relay is online'
            : failed
            ? 'Relay is unreachable'
            : 'Not checked yet';
        final detail = connected
            ? '${state.dataOrNull!.service} · '
                  '${store.latency.value?.inMilliseconds ?? 0} ms'
            : failed
            ? 'Start the Node server, then try again.'
            : 'Run a live Rawly intent against the server.';
        final color = connected
            ? SayinTheme.mint
            : failed
            ? theme.colorScheme.error
            : theme.colorScheme.onSurfaceVariant;

        return Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      'SYSTEM STATUS',
                      style: theme.textTheme.labelSmall?.copyWith(
                        letterSpacing: 1.2,
                        fontWeight: FontWeight.w700,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const Spacer(),
                    if (isLoading)
                      const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                Text(label, style: theme.textTheme.titleLarge),
                const SizedBox(height: 6),
                Text(
                  detail,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  '${AppConfig.apiBaseUrl}${AppConfig.rawlyPath}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontFamily: 'monospace',
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 18),
                FilledButton.icon(
                  onPressed: isLoading
                      ? null
                      : () => unawaited(store.checkBackend()),
                  icon: const Icon(Icons.bolt_rounded),
                  label: Text(isLoading ? 'Checking…' : 'Check backend'),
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

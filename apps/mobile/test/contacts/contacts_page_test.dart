// Flutter 3.50 Material migration in tests.
// ignore_for_file: deprecated_member_use, migrate_design_widgets
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:raw_lib/raw_lib.dart';

import 'package:sayin/core/security/chat_lock_service.dart';
import 'package:sayin/features/chat/domain/chat_preferences.dart';
import 'package:sayin/features/chat/presentation/chat_preferences_store.dart';
import 'package:sayin/features/contacts/domain/contact_repository.dart';
import 'package:sayin/features/contacts/presentation/contacts_page.dart';
import 'package:sayin/features/contacts/presentation/contacts_store.dart';

class FakePreferencesRepository implements ChatPreferencesRepository {
  @override
  Future<List<ChatPreferences>> list() async => const <ChatPreferences>[
    ChatPreferences(peerUserId: 'bob', locked: true),
  ];

  @override
  Future<ChatPreferences?> get(String peerUserId) async => null;

  @override
  Future<void> save(ChatPreferences preferences) async {}
}

class FakeContactRepository implements ContactRepository {
  @override
  Future<ContactSnapshot> list() async => const ContactSnapshot(
    accepted: <Contact>[
      Contact(id: 'bob', username: 'bob', displayName: 'Bobby Tables'),
      Contact(id: 'empty', username: '', displayName: ''),
    ],
  );
  @override
  Future<void> accept(String userId) async {}
  @override
  Future<void> block(String userId) async {}
  @override
  Future<void> decline(String userId) async {}
  @override
  Future<void> remove(String userId) async {}
  @override
  Future<void> request({
    String? userId,
    String? username,
    String? email,
  }) async {}
  @override
  Future<List<Contact>> search(String query) async => const <Contact>[];
  @override
  Future<void> unblock(String userId) async {}
}

void main() {
  testWidgets('renders accepted contacts and safe fallback names', (
    tester,
  ) async {
    final store = ContactsStore(repository: FakeContactRepository());
    final scope = RawScope.test(setup: (scope) => scope.put(store));

    await tester.pumpWidget(
      RawScopeProvider.value(
        scope: scope,
        child: const MaterialApp(home: ContactsPage()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Bobby Tables'), findsOneWidget);
    expect(find.text('Unknown'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a locked contact asks for the PIN before opening', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
    final lock = ChatLockService();
    // PBKDF2 pauses on real timers, so run key stretching outside the widget
    // test's fake-async zone.
    await tester.runAsync(() => lock.setPin('1234'));

    final store = ContactsStore(repository: FakeContactRepository());
    final prefs = ChatPreferencesStore(repository: FakePreferencesRepository());
    final scope = RawScope.test(
      setup: (scope) {
        scope
          ..put(store)
          ..put(prefs)
          ..put(lock);
      },
    );

    await tester.pumpWidget(
      RawScopeProvider.value(
        scope: scope,
        child: const MaterialApp(home: ContactsPage()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Bobby Tables'));
    await tester.pumpAndSettle();

    expect(find.text('Unlock chat'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
  });
}

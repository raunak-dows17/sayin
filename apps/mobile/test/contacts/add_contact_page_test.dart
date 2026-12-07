// Flutter 3.50 Material migration in tests.
// ignore_for_file: deprecated_member_use, migrate_design_widgets
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:raw_lib/raw_lib.dart';

import 'package:sayin/features/contacts/domain/contact_repository.dart';
import 'package:sayin/features/contacts/presentation/add_contact_page.dart';
import 'package:sayin/features/contacts/presentation/contacts_store.dart';

class FakeContactRepository implements ContactRepository {
  @override
  Future<void> accept(String userId) async {}

  @override
  Future<void> block(String userId) async {}

  @override
  Future<void> decline(String userId) async {}

  @override
  Future<ContactSnapshot> list() async => const ContactSnapshot();

  @override
  Future<void> remove(String userId) async {}

  @override
  Future<void> request({
    String? userId,
    String? username,
    String? email,
  }) async {}

  @override
  Future<List<Contact>> search(String query) async => const <Contact>[
    Contact(id: 'bob', username: 'bob', displayName: 'Bobby Tables'),
  ];

  @override
  Future<void> unblock(String userId) async {}
}

void main() {
  testWidgets('renders search results without layout errors', (tester) async {
    final store = ContactsStore(repository: FakeContactRepository());
    final scope = RawScope.test(setup: (scope) => scope.put(store));

    await tester.pumpWidget(
      RawScopeProvider.value(
        scope: scope,
        child: const MaterialApp(home: AddContactPage()),
      ),
    );
    await tester.enterText(find.byType(TextField), 'bobby');
    await tester.tap(find.byIcon(Icons.arrow_forward_rounded));
    await tester.pumpAndSettle();

    expect(find.text('Bobby Tables'), findsOneWidget);
    expect(find.text('@bob'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:raw_lib/raw_lib.dart';
import 'package:sayin/features/contacts/domain/contact_repository.dart';
import 'package:sayin/features/contacts/presentation/contacts_store.dart';

class FakeContactRepository implements ContactRepository {
  ContactSnapshot snapshot = const ContactSnapshot(
    accepted: <Contact>[Contact(id: 'bob', username: 'bob')],
  );
  final List<String> requested = <String>[];
  final List<String> accepted = <String>[];

  @override
  Future<ContactSnapshot> list() async => snapshot;

  @override
  Future<List<Contact>> search(String query) async {
    return <Contact>[const Contact(id: 'cy', username: 'cy')];
  }

  @override
  Future<void> request({
    String? userId,
    String? username,
    String? email,
  }) async {
    requested.add(userId ?? username ?? email ?? '');
  }

  @override
  Future<void> accept(String userId) async {
    accepted.add(userId);
    snapshot = const ContactSnapshot();
  }

  @override
  Future<void> block(String userId) async {}

  @override
  Future<void> decline(String userId) async {}

  @override
  Future<void> remove(String userId) async {}

  @override
  Future<void> unblock(String userId) async {}
}

ContactsStore buildStore(FakeContactRepository repository) {
  final store = ContactsStore(repository: repository);
  final scope = RawScope.test(
    setup: (scope) => scope.put<ContactsStore>(store),
  );
  expect(scope.read<ContactsStore>(), same(store));
  return store;
}

void main() {
  test('loads contacts, searches, requests, and accepts', () async {
    final repository = FakeContactRepository();
    final store = buildStore(repository);

    await store.refreshContacts();
    expect(store.contacts.value.accepted.single.username, 'bob');

    final results = await store.searchUsers('cy');
    expect(results.single.username, 'cy');

    await store.sendRequest(userId: 'cy');
    expect(repository.requested, <String>['cy']);

    await store.accept('bob');
    expect(repository.accepted, <String>['bob']);
  });
}

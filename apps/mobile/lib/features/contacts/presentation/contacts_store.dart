import 'dart:async';

import 'package:raw_lib/raw_lib.dart';

import 'package:sayin/core/live/live_gateway.dart';
import 'package:sayin/features/auth/presentation/auth_store.dart';
import 'package:sayin/features/contacts/domain/contact_repository.dart';

/// Reactive contact list, search, and presence.
class ContactsStore extends RawStore {
  ContactsStore({required this.repository, this.live, this.auth});

  final ContactRepository repository;
  final LiveGateway? live;
  final AuthStore? auth;
  RawSubscription? _dataEpochSubscription;

  final RawValue<ContactSnapshot> contacts = RawValue<ContactSnapshot>(
    const ContactSnapshot(),
    debugName: 'contacts',
  );

  late final RawCommand<ContactSnapshot> refresh =
      RawCommand<ContactSnapshot>.fixed(
        (_) => repository.list(),
        debugName: 'contactsRefresh',
      );

  late final RawCommand<List<Contact>> search = RawCommand<List<Contact>>(
    debugName: 'contactsSearch',
  );

  Readable<Set<String>> get online =>
      live?.online ?? RawValue<Set<String>>(const <String>{});

  bool isOnline(String userId) => online.value.contains(userId);

  Future<void> refreshContacts() async {
    final result = await refresh.run();
    final data = result.dataOrNull;
    if (data != null) contacts.value = data;
  }

  Future<List<Contact>> searchUsers(String query) async {
    final result = await search.runWith((_) => repository.search(query));
    if (result.hasError) {
      final error = result.errorOrNull;
      if (error is Exception) throw error;
      throw StateError('Search failed');
    }
    return result.dataOrNull ?? const <Contact>[];
  }

  Future<void> sendRequest({
    String? userId,
    String? username,
    String? email,
  }) async {
    await repository.request(userId: userId, username: username, email: email);
    await refreshContacts();
  }

  Future<void> accept(String userId) async {
    await repository.accept(userId);
    await refreshContacts();
  }

  Future<void> decline(String userId) async {
    await repository.decline(userId);
    await refreshContacts();
  }

  Future<void> remove(String userId) async {
    await repository.remove(userId);
    await refreshContacts();
  }

  Future<void> block(String userId) async {
    await repository.block(userId);
    await refreshContacts();
  }

  Future<void> unblock(String userId) async {
    await repository.unblock(userId);
    await refreshContacts();
  }

  @override
  void onInit() {
    own(contacts);
    own(refresh);
    own(search);
    _dataEpochSubscription = auth?.localDataEpoch.listen((_) {
      contacts.value = const ContactSnapshot();
      unawaited(refreshContacts());
    });
  }

  @override
  Future<void> onDispose() async {
    _dataEpochSubscription?.cancel();
    _dataEpochSubscription = null;
  }
}

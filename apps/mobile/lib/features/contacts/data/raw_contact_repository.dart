// Optional request fields are intentionally omitted from the map.
// ignore_for_file: use_null_aware_elements

import 'package:raw_lib/raw_lib.dart';

import 'package:sayin/core/rawly/rawly_gateway.dart';

import 'package:sayin/features/contacts/domain/contact_repository.dart';

/// Rawly-backed contacts gateway.
class RawContactRepository implements ContactRepository {
  RawContactRepository({required this.rawly});

  final RawlyGateway rawly;

  Future<Object?> _call(
    String target, {
    IntentKind kind = IntentKind.read,
    Object? input,
  }) async {
    final result = await rawly.callTarget(target, kind: kind, input: input);
    return result.unwrap();
  }

  @override
  Future<ContactSnapshot> list() async {
    final data = asJson(await _call('Contact:list'));
    if (data == null) return const ContactSnapshot();
    return ContactSnapshot(
      accepted: _contacts(data['accepted']),
      incoming: _contacts(data['incoming']),
      outgoing: _contacts(data['outgoing']),
      blocked: _contacts(data['blocked']),
    );
  }

  @override
  Future<List<Contact>> search(String query) async {
    final data = await _call(
      'User:search',
      input: <String, dynamic>{'query': query},
    );
    return _contacts(data);
  }

  @override
  Future<void> request({
    String? userId,
    String? username,
    String? email,
  }) async {
    await _call(
      'Contact:request',
      kind: IntentKind.action,
      input: <String, dynamic>{
        if (userId != null) 'userId': userId,
        if (username != null) 'username': username,
        if (email != null) 'email': email,
      },
    );
  }

  @override
  Future<void> accept(String userId) => _action('Contact:accept', userId);

  @override
  Future<void> decline(String userId) => _action('Contact:decline', userId);

  @override
  Future<void> remove(String userId) => _action('Contact:remove', userId);

  @override
  Future<void> block(String userId) => _action('Block:add', userId);

  @override
  Future<void> unblock(String userId) => _action('Block:remove', userId);

  Future<void> _action(String target, String userId) async {
    await _call(
      target,
      kind: IntentKind.action,
      input: <String, dynamic>{'userId': userId},
    );
  }

  List<Contact> _contacts(Object? value) {
    if (value is! List) return const <Contact>[];
    return <Contact>[
      for (final item in value)
        if (asJson(item) case final json?)
          Contact(
            id: json['id']?.toString() ?? '',
            username: json['username']?.toString() ?? '',
            displayName: json['displayName']?.toString(),
            avatarMediaId: json['avatarMediaId']?.toString(),
          ),
    ];
  }
}

/// A user visible in the contact list.
class Contact {
  const Contact({
    required this.id,
    required this.username,
    this.displayName,
    this.avatarMediaId,
  });

  final String id;
  final String username;
  final String? displayName;
  final String? avatarMediaId;

  String get label {
    final name = displayName?.trim();
    if (name != null && name.isNotEmpty) return name;
    final handle = username.trim();
    return handle.isNotEmpty ? handle : 'Unknown';
  }
}

/// A local-only "message yourself" contact, like WhatsApp's notes chat.
Contact selfContact({
  required String userId,
  required String username,
  String? displayName,
  String? avatarMediaId,
}) {
  final name = (displayName?.trim().isNotEmpty ?? false)
      ? displayName!.trim()
      : username;
  return Contact(
    id: userId,
    username: username,
    displayName: '$name (You)',
    avatarMediaId: avatarMediaId,
  );
}

/// Accepted, pending, and blocked contact groups.
class ContactSnapshot {
  const ContactSnapshot({
    this.accepted = const <Contact>[],
    this.incoming = const <Contact>[],
    this.outgoing = const <Contact>[],
    this.blocked = const <Contact>[],
  });

  final List<Contact> accepted;
  final List<Contact> incoming;
  final List<Contact> outgoing;
  final List<Contact> blocked;

  bool get isEmpty =>
      accepted.isEmpty &&
      incoming.isEmpty &&
      outgoing.isEmpty &&
      blocked.isEmpty;
}

/// Domain port for contacts.
abstract interface class ContactRepository {
  Future<ContactSnapshot> list();

  Future<List<Contact>> search(String query);

  Future<void> request({String? userId, String? username, String? email});

  Future<void> accept(String userId);

  Future<void> decline(String userId);

  Future<void> remove(String userId);

  Future<void> block(String userId);

  Future<void> unblock(String userId);
}

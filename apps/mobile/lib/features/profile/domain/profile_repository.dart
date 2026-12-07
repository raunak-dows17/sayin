/// Server-visible public profile fields.
class UserProfile {
  const UserProfile({this.displayName, this.avatarMediaId});

  final String? displayName;
  final String? avatarMediaId;
}

/// Reads and updates the signed-in user's public profile.
abstract interface class ProfileRepository {
  Future<UserProfile> fetch();

  Future<UserProfile> update({String? displayName, String? avatarMediaId});
}

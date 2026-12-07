import 'package:raw_lib/raw_lib.dart';

import 'package:sayin/core/rawly/rawly_gateway.dart';

import 'package:sayin/features/profile/domain/profile_repository.dart';

/// Rawly-backed public profile gateway.
class RawProfileRepository implements ProfileRepository {
  RawProfileRepository({required this.rawly});

  final RawlyGateway rawly;

  @override
  Future<UserProfile> fetch() async {
    final result = await rawly.callTarget('User:me');
    final data = asJson(result.unwrap());
    return _profile(asJson(data?['profile']));
  }

  @override
  Future<UserProfile> update({
    String? displayName,
    String? avatarMediaId,
  }) async {
    final result = await rawly.callTarget(
      'Profile:update',
      kind: IntentKind.action,
      input: <String, dynamic>{
        'displayName': ?displayName,
        'avatarMediaId': ?avatarMediaId,
      },
    );
    return _profile(asJson(result.unwrap()));
  }

  UserProfile _profile(Map<String, dynamic>? json) {
    if (json == null) return const UserProfile();
    return UserProfile(
      displayName: json['displayName']?.toString(),
      avatarMediaId: json['avatarMediaId']?.toString(),
    );
  }
}

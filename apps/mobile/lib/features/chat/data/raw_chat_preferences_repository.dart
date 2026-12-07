import 'package:raw_lib/raw_lib.dart';
import 'package:raw_lib/storage.dart';

import 'package:sayin/core/storage/local_database.dart';
import 'package:sayin/features/chat/domain/chat_preferences.dart';

/// SQLCipher-backed local chat settings.
class RawChatPreferencesRepository implements ChatPreferencesRepository {
  RawChatPreferencesRepository({required this.database});

  static const RawCodec<ChatPreferences> _codec = RawCodec<ChatPreferences>(
    encode: _encode,
    decode: ChatPreferences.fromJson,
  );

  final LocalDatabase database;

  Future<RawCollection<ChatPreferences>> get _collection async =>
      (await database.open()).collection<ChatPreferences>(
        'chat_preferences',
        codec: _codec,
      );

  @override
  Future<List<ChatPreferences>> list() async {
    final result = await (await _collection).query(const RawQuery(limit: 1000));
    return result.map((document) => document.value).toList();
  }

  @override
  Future<ChatPreferences?> get(String peerUserId) async {
    return (await (await _collection).get(peerUserId))?.value;
  }

  @override
  Future<void> save(ChatPreferences preferences) async {
    await (await _collection).put(preferences.peerUserId, preferences);
  }
}

Object? _encode(ChatPreferences preferences) => preferences.toJson();

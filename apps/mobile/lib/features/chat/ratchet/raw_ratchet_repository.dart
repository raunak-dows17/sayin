import 'package:raw_lib/raw_lib.dart';
import 'package:raw_lib/storage.dart';

import 'package:sayin/core/storage/local_database.dart';
import 'package:sayin/features/chat/ratchet/ratchet_session.dart';

/// SQLCipher-backed double-ratchet sessions.
class RawRatchetRepository implements RatchetRepository {
  RawRatchetRepository({required this.database});

  static const RawCodec<RatchetSession> _codec = RawCodec<RatchetSession>(
    encode: _encode,
    decode: RatchetSession.fromJson,
  );

  final LocalDatabase database;

  Future<RawCollection<RatchetSession>> get _sessions async =>
      (await database.open()).collection<RatchetSession>(
        'ratchet_sessions',
        codec: _codec,
      );

  @override
  Future<RatchetSession?> get(String id) async {
    return (await (await _sessions).get(id))?.value;
  }

  @override
  Future<void> save(RatchetSession session) async {
    await (await _sessions).put(session.id, session);
  }
}

Object? _encode(RatchetSession session) => session.toJson();

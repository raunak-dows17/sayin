import 'package:raw_lib/raw_lib.dart';
import 'package:raw_lib/storage.dart';

import 'package:sayin/core/storage/local_database.dart';
import 'package:sayin/features/chat/domain/peer_trust.dart';

/// SQLCipher-backed contact trust records.
class RawPeerTrustRepository implements PeerTrustRepository {
  RawPeerTrustRepository({required this.database});

  static const RawCodec<PeerTrust> _codec = RawCodec<PeerTrust>(
    encode: _encode,
    decode: PeerTrust.fromJson,
  );

  final LocalDatabase database;

  Future<RawCollection<PeerTrust>> get _trust async =>
      (await database.open()).collection<PeerTrust>('trust', codec: _codec);

  @override
  Future<PeerTrust?> get(String peerUserId) async {
    final document = await (await _trust).get(peerUserId);
    return document?.value;
  }

  @override
  Future<void> save(PeerTrust trust) async {
    await (await _trust).put(trust.peerUserId, trust);
  }
}

Object? _encode(PeerTrust trust) => trust.toJson();

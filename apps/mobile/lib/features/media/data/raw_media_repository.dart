import 'package:raw_lib/raw_lib.dart';
import 'package:raw_lib/storage.dart';

import 'package:sayin/core/storage/local_database.dart';
import 'package:sayin/features/media/domain/media.dart';

/// SQLCipher-backed media cache for sent and received chat attachments.
class RawMediaRepository implements MediaRepository {
  RawMediaRepository({required this.database});

  static const RawCodec<LocalMedia> _codec = RawCodec<LocalMedia>(
    encode: _encode,
    decode: LocalMedia.fromJson,
  );

  final LocalDatabase database;

  Future<RawCollection<LocalMedia>> get _media async =>
      (await database.open()).collection<LocalMedia>('media', codec: _codec);

  @override
  Future<void> save(LocalMedia media) async {
    await (await _media).put(media.id, media);
  }

  @override
  Future<LocalMedia?> get(String id) async {
    return (await (await _media).get(id))?.value;
  }

  @override
  Future<void> delete(String id) async {
    await (await _media).delete(id);
  }
}

Object? _encode(LocalMedia media) => media.toJson();

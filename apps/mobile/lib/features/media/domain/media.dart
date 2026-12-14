// Factories stay beside the serialization members they mirror.
// ignore_for_file: sort_constructors_first

import 'dart:convert';
import 'dart:typed_data';

import 'package:raw_lib/raw_lib.dart';

/// Media type as shown in a chat bubble.
enum MediaKind {
  image,
  video,
  audio;

  static MediaKind parse(Object? value) {
    return switch (value) {
      'video' => video,
      'audio' => audio,
      _ => image,
    };
  }
}

/// Encryption metadata carried inside the encrypted message payload.
class MediaAttachment {
  const MediaAttachment({
    required this.id,
    required this.kind,
    required this.mimeType,
    required this.size,
    required this.key,
    required this.nonce,
    required this.mac,
  });

  final String id;
  final MediaKind kind;
  final String mimeType;
  final int size;
  final String key;
  final String nonce;
  final String mac;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'kind': kind.name,
    'mimeType': mimeType,
    'size': size,
    'key': key,
    'nonce': nonce,
    'mac': mac,
  };

  factory MediaAttachment.fromJson(Map<String, dynamic> json) =>
      MediaAttachment(
        id: json['id'] as String,
        kind: MediaKind.parse(json['kind']),
        mimeType: json['mimeType'] as String,
        size: (json['size'] as num?)?.toInt() ?? 0,
        key: json['key'] as String,
        nonce: json['nonce'] as String,
        mac: json['mac'] as String,
      );
}

/// A local, decrypted media object. Bytes are base64 inside SQLCipher.
class LocalMedia {
  const LocalMedia({
    required this.id,
    required this.kind,
    required this.mimeType,
    required this.size,
    required this.data,
    required this.createdAt,
  });

  final String id;
  final MediaKind kind;
  final String mimeType;
  final int size;
  final String data;
  final DateTime createdAt;

  Uint8List get bytes => base64Decode(data);

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'kind': kind.name,
    'mimeType': mimeType,
    'size': size,
    'data': data,
    'createdAt': createdAt.toUtc().toIso8601String(),
  };

  factory LocalMedia.fromJson(Object? json) {
    final data = asJson(json);
    if (data == null) throw const FormatException('Media is not an object');
    return LocalMedia(
      id: data['id'] as String,
      kind: MediaKind.parse(data['kind']),
      mimeType: data['mimeType'] as String,
      size: (data['size'] as num?)?.toInt() ?? 0,
      data: data['data'] as String,
      createdAt:
          DateTime.tryParse(data['createdAt']?.toString() ?? '')?.toUtc() ??
          DateTime.now().toUtc(),
    );
  }
}

/// Encrypted media bytes before upload.
class EncryptedMedia {
  const EncryptedMedia({
    required this.ciphertext,
    required this.key,
    required this.nonce,
    required this.mac,
  });

  final Uint8List ciphertext;
  final String key;
  final String nonce;
  final String mac;
}

/// Authenticated media upload/download port.
abstract interface class MediaGateway {
  Future<String> uploadChatMedia({
    required Uint8List ciphertext,
    required String mimeType,
    required String recipientUserId,
    void Function(double? fraction)? onProgress,
  });

  Future<String> uploadAvatar({
    required Uint8List bytes,
    required String mimeType,
  });

  Future<Uint8List> download(
    String mediaId, {
    void Function(double? fraction)? onProgress,
  });
}

/// Local SQLCipher media port.
abstract interface class MediaRepository {
  Future<void> save(LocalMedia media);

  Future<LocalMedia?> get(String id);

  Future<void> delete(String id);
}

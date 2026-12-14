import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:raw_lib/raw_lib.dart';

import 'package:sayin/features/media/domain/media.dart';

/// Authenticated media upload/download over the server's media endpoints.
class MediaApi implements MediaGateway {
  MediaApi({required this.client});

  final RawLibClient client;

  @override
  Future<String> uploadChatMedia({
    required Uint8List ciphertext,
    required String mimeType,
    required String recipientUserId,
    void Function(double? fraction)? onProgress,
  }) {
    return _upload(
      ciphertext,
      kind: 'chat',
      mimeType: mimeType,
      recipientUserId: recipientUserId,
      onProgress: onProgress,
    );
  }

  @override
  Future<String> uploadAvatar({
    required Uint8List bytes,
    required String mimeType,
  }) {
    return _upload(bytes, kind: 'avatar', mimeType: mimeType);
  }

  Future<String> _upload(
    Uint8List bytes, {
    required String kind,
    required String mimeType,
    String? recipientUserId,
    void Function(double? fraction)? onProgress,
  }) async {
    final json = await client.files.uploadJson(
      path: '/api/media',
      bytes: bytes,
      filename: 'media.bin',
      contentType: 'application/octet-stream',
      fields: <String, String>{
        'kind': kind,
        'mimeType': mimeType,
        'recipientUserId': ?recipientUserId,
      },
      onProgress: onProgress == null
          ? null
          : (progress) => onProgress(progress.fraction),
      timeout: const Duration(minutes: 2),
    );
    final id = json['id']?.toString();
    if (id == null || id.isEmpty) {
      throw const RawLibException(
        code: 'MEDIA_UPLOAD_FAILED',
        message: 'The server did not return a media id',
      );
    }
    return id;
  }

  @override
  Future<Uint8List> download(
    String mediaId, {
    void Function(double? fraction)? onProgress,
  }) async {
    var token = await client.http.session?.accessToken();
    for (var attempt = 0; attempt < 2; attempt++) {
      if (token == null || token.isEmpty) {
        throw const RawLibException(
          code: 'UNAUTHORIZED',
          message: 'Sign in to download media',
        );
      }
      try {
        final response = await client.http.dio.get<List<int>>(
          '/api/media/$mediaId',
          options: Options(
            responseType: ResponseType.bytes,
            headers: <String, dynamic>{'authorization': 'Bearer $token'},
            receiveTimeout: const Duration(minutes: 2),
          ),
          onReceiveProgress: onProgress == null
              ? null
              : (received, total) => onProgress(
                  total <= 0 ? null : (received / total).clamp(0.0, 1.0),
                ),
        );
        return Uint8List.fromList(response.data ?? const <int>[]);
      } on DioException catch (error) {
        final session = client.http.session;
        if (attempt == 0 &&
            error.response?.statusCode == 401 &&
            session != null &&
            await session.refresh()) {
          token = await session.accessToken();
          continue;
        }
        throw RawLibException(
          code: 'MEDIA_DOWNLOAD_FAILED',
          message: 'Could not download media',
          statusCode: error.response?.statusCode,
        );
      }
    }
    throw const RawLibException(
      code: 'MEDIA_DOWNLOAD_FAILED',
      message: 'Could not download media',
    );
  }
}

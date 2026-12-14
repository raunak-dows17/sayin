// Flutter 3.50 Material migration in tests.
// ignore_for_file: deprecated_member_use, migrate_design_widgets
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:raw_lib/raw_lib.dart';

import 'package:sayin/features/media/domain/media.dart';
import 'package:sayin/features/media/presentation/contact_avatar.dart';

final Uint8List _pixel = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk'
  '+A8AAQUBAScY42YAAAAASUVORK5CYII=',
);

class FakeMediaGateway implements MediaGateway {
  final List<String> downloads = <String>[];

  @override
  Future<Uint8List> download(
    String mediaId, {
    void Function(double? fraction)? onProgress,
  }) async {
    downloads.add(mediaId);
    return _pixel;
  }

  @override
  Future<String> uploadAvatar({
    required Uint8List bytes,
    required String mimeType,
  }) async => 'avatar';

  @override
  Future<String> uploadChatMedia({
    required Uint8List ciphertext,
    required String mimeType,
    required String recipientUserId,
    void Function(double? fraction)? onProgress,
  }) async => 'media';
}

void main() {
  testWidgets('loads a new photo when the media id changes', (tester) async {
    final gateway = FakeMediaGateway();
    final scope = RawScope.test(
      setup: (scope) => scope.put<MediaGateway>(gateway),
    );

    Widget build(String mediaId) {
      return RawScopeProvider.value(
        scope: scope,
        child: MaterialApp(
          home: Scaffold(
            body: Center(
              child: ContactAvatar(label: 'Ada', mediaId: mediaId),
            ),
          ),
        ),
      );
    }

    await tester.pumpWidget(build('one'));
    await tester.pumpAndSettle();
    expect(gateway.downloads, <String>['one']);

    await tester.pumpWidget(build('two'));
    await tester.pumpAndSettle();
    expect(gateway.downloads, <String>['one', 'two']);

    // Rebuilding with the same id must not fetch the photo again.
    await tester.pumpWidget(build('two'));
    await tester.pumpAndSettle();
    expect(gateway.downloads, <String>['one', 'two']);
  });
}

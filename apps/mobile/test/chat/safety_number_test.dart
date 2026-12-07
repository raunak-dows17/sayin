import 'package:flutter_test/flutter_test.dart';

import 'package:sayin/features/chat/crypto/safety_number.dart';
import 'package:sayin/features/chat/domain/device_directory.dart';

PublicDevice device(String fingerprint) => PublicDevice(
  deviceId: fingerprint,
  signingPublicKey: fingerprint,
  agreementPublicKey: fingerprint,
  keyFingerprint: fingerprint,
);

void main() {
  test('is symmetric and changes with either side key', () async {
    final service = SafetyNumberService();
    final alice = device('alice-key');
    final bob = device('bob-key');

    final aliceView = await service.compute(
      selfUserId: 'alice',
      selfFingerprint: alice.keyFingerprint,
      peerUserId: 'bob',
      peerDevices: <PublicDevice>[bob],
    );
    final bobView = await service.compute(
      selfUserId: 'bob',
      selfFingerprint: bob.keyFingerprint,
      peerUserId: 'alice',
      peerDevices: <PublicDevice>[alice],
    );
    expect(aliceView, bobView);
    expect(aliceView.split(' '), hasLength(12));

    final rotated = await service.compute(
      selfUserId: 'alice',
      selfFingerprint: alice.keyFingerprint,
      peerUserId: 'bob',
      peerDevices: <PublicDevice>[device('bob-key-2')],
    );
    expect(rotated, isNot(aliceView));
  });
}

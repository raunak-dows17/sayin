/// Public key material for one recipient device.
class PublicDevice {
  const PublicDevice({
    required this.deviceId,
    required this.signingPublicKey,
    required this.agreementPublicKey,
    required this.keyFingerprint,
  });

  final String deviceId;
  final String signingPublicKey;
  final String agreementPublicKey;
  final String keyFingerprint;
}

/// Resolves the active devices of an accepted contact.
abstract interface class DeviceDirectory {
  Future<List<PublicDevice>> devicesFor(String userId);
}

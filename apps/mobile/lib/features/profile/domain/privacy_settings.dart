import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Local privacy choices that affect what this device shares.
class PrivacySettings {
  const PrivacySettings({this.readReceipts = true, this.shareLastSeen = true});

  factory PrivacySettings.fromJson(Object? json) {
    if (json is! Map) return const PrivacySettings();
    return PrivacySettings(
      readReceipts: json['readReceipts'] != false,
      shareLastSeen: json['shareLastSeen'] != false,
    );
  }

  final bool readReceipts;
  final bool shareLastSeen;

  PrivacySettings copyWith({bool? readReceipts, bool? shareLastSeen}) {
    return PrivacySettings(
      readReceipts: readReceipts ?? this.readReceipts,
      shareLastSeen: shareLastSeen ?? this.shareLastSeen,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'readReceipts': readReceipts,
    'shareLastSeen': shareLastSeen,
  };
}

/// Persists privacy choices in Keychain/Keystore.
class PrivacySettingsService {
  PrivacySettingsService({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  static const String _key = 'sayin.privacy.v1';

  final FlutterSecureStorage _storage;

  Future<PrivacySettings> load() async {
    final value = await _storage.read(key: _key);
    if (value == null || value.isEmpty) return const PrivacySettings();
    try {
      return PrivacySettings.fromJson(jsonDecode(value));
    } on Object {
      return const PrivacySettings();
    }
  }

  Future<void> save(PrivacySettings settings) {
    return _storage.write(key: _key, value: jsonEncode(settings.toJson()));
  }
}

import 'dart:async';

import 'package:raw_lib/raw_lib.dart';

import 'package:sayin/features/profile/domain/privacy_settings.dart';

/// Reactive privacy choices shared by presence and chat receipts.
class PrivacySettingsStore extends RawStore {
  PrivacySettingsStore({required this.service});

  final PrivacySettingsService service;

  final RawValue<PrivacySettings> settings = RawValue<PrivacySettings>(
    const PrivacySettings(),
    debugName: 'privacySettings',
  );

  @override
  void onInit() {
    unawaited(load());
  }

  Future<void> load() async {
    try {
      settings.value = await service.load();
    } on Object {
      // Defaults keep the app usable.
    }
  }

  Future<void> setReadReceipts(bool value) async {
    final next = settings.value.copyWith(readReceipts: value);
    settings.value = next;
    await service.save(next);
  }

  Future<void> setShareLastSeen(bool value) async {
    final next = settings.value.copyWith(shareLastSeen: value);
    settings.value = next;
    await service.save(next);
  }
}

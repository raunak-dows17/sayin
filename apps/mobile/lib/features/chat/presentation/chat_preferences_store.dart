import 'dart:async';

import 'package:raw_lib/raw_lib.dart';

import 'package:sayin/features/auth/presentation/auth_store.dart';
import 'package:sayin/features/chat/domain/chat_preferences.dart';

/// Reactive local chat settings shared by the list and conversation screens.
class ChatPreferencesStore extends RawStore {
  ChatPreferencesStore({required this.repository, this.auth});

  final ChatPreferencesRepository repository;
  final AuthStore? auth;
  RawSubscription? _authSubscription;
  RawSubscription? _dataEpochSubscription;

  final RawValue<Map<String, ChatPreferences>> byPeer =
      RawValue<Map<String, ChatPreferences>>(
        const <String, ChatPreferences>{},
        debugName: 'chatPreferences',
      );

  bool _loaded = false;

  ChatPreferences forPeer(String peerUserId) {
    return byPeer.value[peerUserId] ?? ChatPreferences(peerUserId: peerUserId);
  }

  Future<void> load() async {
    if (_loaded) return;
    try {
      final values = await repository.list();
      byPeer.value = <String, ChatPreferences>{
        for (final value in values) value.peerUserId: value,
      };
      _loaded = true;
    } on Object {
      // Settings are local; the chat list still works without them.
    }
  }

  Future<void> setLocked(String peerUserId, bool locked) async {
    final next = forPeer(peerUserId)
        .copyWith(locked: locked, updatedAt: DateTime.now().toUtc());
    byPeer.value = <String, ChatPreferences>{...byPeer.value, peerUserId: next};
    await repository.save(next);
  }

  Future<void> setMuted(String peerUserId, bool muted) async {
    final next = forPeer(peerUserId)
        .copyWith(muted: muted, updatedAt: DateTime.now().toUtc());
    byPeer.value = <String, ChatPreferences>{...byPeer.value, peerUserId: next};
    await repository.save(next);
  }

  @override
  void onInit() {
    unawaited(load());
    _authSubscription = auth?.status.listen((status) {
      if (status != AuthStatus.signedOut) return;
      _loaded = false;
      byPeer.value = const <String, ChatPreferences>{};
    });
    _dataEpochSubscription = auth?.localDataEpoch.listen((_) {
      _loaded = false;
      byPeer.value = const <String, ChatPreferences>{};
      unawaited(load());
    });
  }

  @override
  Future<void> onDispose() async {
    _authSubscription?.cancel();
    _authSubscription = null;
    _dataEpochSubscription?.cancel();
    _dataEpochSubscription = null;
  }
}

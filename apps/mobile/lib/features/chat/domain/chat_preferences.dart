// Factories stay beside the serialization members they mirror.
// ignore_for_file: sort_constructors_first

import 'package:raw_lib/raw_lib.dart';

/// Local-only settings for one conversation.
class ChatPreferences {
  const ChatPreferences({
    required this.peerUserId,
    this.locked = false,
    this.muted = false,
    this.updatedAt,
  });

  final String peerUserId;
  final bool locked;
  final bool muted;
  final DateTime? updatedAt;

  ChatPreferences copyWith({bool? locked, bool? muted, DateTime? updatedAt}) {
    return ChatPreferences(
      peerUserId: peerUserId,
      locked: locked ?? this.locked,
      muted: muted ?? this.muted,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'peerUserId': peerUserId,
    'locked': locked,
    'muted': muted,
    'updatedAt': updatedAt?.toUtc().toIso8601String(),
  };

  factory ChatPreferences.fromJson(Object? json) {
    final data = asJson(json);
    if (data == null) {
      throw const FormatException('Chat preferences are not an object');
    }
    return ChatPreferences(
      peerUserId: data['peerUserId'] as String,
      locked: data['locked'] == true,
      muted: data['muted'] == true,
      updatedAt: DateTime.tryParse(data['updatedAt']?.toString() ?? '')
          ?.toUtc(),
    );
  }
}

/// Stores local chat settings.
abstract interface class ChatPreferencesRepository {
  Future<List<ChatPreferences>> list();

  Future<ChatPreferences?> get(String peerUserId);

  Future<void> save(ChatPreferences preferences);
}

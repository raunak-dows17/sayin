// Factories stay beside the serialization members they mirror.
// ignore_for_file: sort_constructors_first

import 'dart:convert';

import 'package:raw_lib/raw_lib.dart';

/// Direction relative to the local device.
enum MessageDirection {
  incoming,
  outgoing;

  static MessageDirection parse(Object? value) =>
      value == 'outgoing' ? outgoing : incoming;
}

/// Delivery state of a local message.
enum MessageState {
  pending,
  sent,
  delivered,
  read,
  failed;

  static MessageState parse(Object? value) {
    for (final state in values) {
      if (state.name == value) return state;
    }
    return pending;
  }
}

/// A message stored only on this device.
class LocalMessage {
  const LocalMessage({
    required this.id,
    required this.chatId,
    required this.peerUserId,
    required this.senderUserId,
    required this.body,
    required this.sentAt,
    required this.direction,
    required this.state,
    this.mediaId,
    this.mediaMime,
    this.mediaKind,
    this.mediaSize,
    this.mediaKey,
    this.mediaNonce,
    this.mediaMac,
  });

  final String id;
  final String chatId;
  final String peerUserId;
  final String senderUserId;
  final String body;
  final DateTime sentAt;
  final MessageDirection direction;
  final MessageState state;
  final String? mediaId;
  final String? mediaMime;
  final String? mediaKind;
  final int? mediaSize;

  /// Content key material for an incoming attachment. Kept in SQLCipher so a
  /// failed download can be retried after a restart.
  final String? mediaKey;
  final String? mediaNonce;
  final String? mediaMac;

  bool get hasMedia => mediaId != null;

  LocalMessage copyWith({MessageState? state}) => LocalMessage(
    id: id,
    chatId: chatId,
    peerUserId: peerUserId,
    senderUserId: senderUserId,
    body: body,
    sentAt: sentAt,
    direction: direction,
    state: state ?? this.state,
    mediaId: mediaId,
    mediaMime: mediaMime,
    mediaKind: mediaKind,
    mediaSize: mediaSize,
    mediaKey: mediaKey,
    mediaNonce: mediaNonce,
    mediaMac: mediaMac,
  );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'chatId': chatId,
    'peerUserId': peerUserId,
    'senderUserId': senderUserId,
    'body': body,
    'sentAt': sentAt.toUtc().toIso8601String(),
    'direction': direction.name,
    'state': state.name,
    'mediaId': mediaId,
    'mediaMime': mediaMime,
    'mediaKind': mediaKind,
    'mediaSize': mediaSize,
    'mediaKey': mediaKey,
    'mediaNonce': mediaNonce,
    'mediaMac': mediaMac,
  };

  factory LocalMessage.fromJson(Object? json) {
    final data = asJson(json);
    if (data == null) {
      throw const FormatException('Message is not a JSON object');
    }
    return LocalMessage(
      id: data['id'] as String,
      chatId: data['chatId'] as String,
      peerUserId: data['peerUserId'] as String,
      senderUserId: data['senderUserId'] as String,
      body: data['body'] as String,
      sentAt:
          DateTime.tryParse(data['sentAt']?.toString() ?? '')?.toUtc() ??
          DateTime.now().toUtc(),
      direction: MessageDirection.parse(data['direction']),
      state: MessageState.parse(data['state']),
      mediaId: data['mediaId']?.toString(),
      mediaMime: data['mediaMime']?.toString(),
      mediaKind: data['mediaKind']?.toString(),
      mediaSize: (data['mediaSize'] as num?)?.toInt(),
      mediaKey: data['mediaKey']?.toString(),
      mediaNonce: data['mediaNonce']?.toString(),
      mediaMac: data['mediaMac']?.toString(),
    );
  }
}

/// Sidebar entry for one conversation.
class ChatSummary {
  const ChatSummary({
    required this.chatId,
    required this.peerUserId,
    required this.lastBody,
    required this.lastAt,
    this.unreadCount = 0,
  });

  final String chatId;
  final String peerUserId;
  final String lastBody;
  final DateTime lastAt;
  final int unreadCount;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'chatId': chatId,
    'peerUserId': peerUserId,
    'lastBody': lastBody,
    'lastAt': lastAt.toUtc().toIso8601String(),
    'unreadCount': unreadCount,
  };

  factory ChatSummary.fromJson(Object? json) {
    final data = asJson(json);
    if (data == null) {
      throw const FormatException('Chat summary is not a JSON object');
    }
    return ChatSummary(
      chatId: data['chatId'] as String,
      peerUserId: data['peerUserId'] as String,
      lastBody: data['lastBody'] as String? ?? '',
      lastAt:
          DateTime.tryParse(data['lastAt']?.toString() ?? '')?.toUtc() ??
          DateTime.now().toUtc(),
      unreadCount: (data['unreadCount'] as num?)?.toInt() ?? 0,
    );
  }
}

/// An envelope waiting for connectivity.
class PendingEnvelope {
  const PendingEnvelope({
    required this.id,
    required this.toUserId,
    required this.envelope,
    required this.createdAt,
    this.attempts = 0,
  });

  final String id;
  final String toUserId;
  final Map<String, dynamic> envelope;
  final DateTime createdAt;
  final int attempts;

  PendingEnvelope incrementAttempt() => PendingEnvelope(
    id: id,
    toUserId: toUserId,
    envelope: envelope,
    createdAt: createdAt,
    attempts: attempts + 1,
  );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'toUserId': toUserId,
    'envelope': envelope,
    'createdAt': createdAt.toUtc().toIso8601String(),
    'attempts': attempts,
  };

  factory PendingEnvelope.fromJson(Object? json) {
    final data = asJson(json);
    if (data == null) {
      throw const FormatException('Outbox entry is not a JSON object');
    }
    final envelope = asJson(data['envelope']);
    if (envelope == null) {
      throw const FormatException('Outbox envelope is not a JSON object');
    }
    return PendingEnvelope(
      id: data['id'] as String,
      toUserId: data['toUserId'] as String,
      envelope: envelope,
      createdAt:
          DateTime.tryParse(data['createdAt']?.toString() ?? '')?.toUtc() ??
          DateTime.now().toUtc(),
      attempts: (data['attempts'] as num?)?.toInt() ?? 0,
    );
  }

  String get encodedEnvelope => jsonEncode(envelope);
}

/// Local-only persistence port for messages and the outbox.
abstract interface class MessageRepository {
  Future<void> saveMessage(LocalMessage message);

  /// Returns a chronological page of messages.
  ///
  /// With [before] unset this is the newest [limit] messages. With [before]
  /// set it is the newest page strictly older than that timestamp, which lets
  /// the chat load history without silently dropping it.
  Future<List<LocalMessage>> messagesFor(
    String chatId, {
    int limit,
    DateTime? before,
  });

  Future<List<ChatSummary>> chats();

  Future<void> markChatRead(String chatId);

  Future<void> saveOutbox(PendingEnvelope envelope);

  Future<List<PendingEnvelope>> outbox();

  Future<void> removeOutbox(String id);

  Future<void> markState(String id, MessageState state);

  Future<void> deleteMessage(String id);
}

import 'package:raw_lib/raw_lib.dart';
import 'package:raw_lib/storage.dart';

import 'package:sayin/core/storage/local_database.dart';
import 'package:sayin/features/chat/domain/message_repository.dart';

/// SQLCipher-backed message history and outbox.
class RawMessageRepository implements MessageRepository {
  RawMessageRepository({required this.database});

  static const RawCodec<LocalMessage> _messageCodec = RawCodec<LocalMessage>(
    encode: _encodeMessage,
    decode: LocalMessage.fromJson,
  );
  static const RawCodec<ChatSummary> _chatCodec = RawCodec<ChatSummary>(
    encode: _encodeChat,
    decode: ChatSummary.fromJson,
  );
  static const RawCodec<PendingEnvelope> _outboxCodec =
      RawCodec<PendingEnvelope>(
        encode: _encodeOutbox,
        decode: PendingEnvelope.fromJson,
      );

  final LocalDatabase database;

  Future<RawCollection<LocalMessage>> get _messages async =>
      (await database.open()).collection<LocalMessage>(
        'messages',
        codec: _messageCodec,
        indexes: <RawIndex>[
          RawIndex(<String>['chatId']),
          RawIndex(<String>['sentAt']),
        ],
      );

  Future<RawCollection<ChatSummary>> get _chats async =>
      (await database.open()).collection<ChatSummary>(
        'chats',
        codec: _chatCodec,
        indexes: <RawIndex>[
          RawIndex(<String>['lastAt']),
        ],
      );

  Future<RawCollection<PendingEnvelope>> get _outbox async =>
      (await database.open()).collection<PendingEnvelope>(
        'outbox',
        codec: _outboxCodec,
        indexes: <RawIndex>[
          RawIndex(<String>['createdAt']),
        ],
      );

  @override
  Future<void> saveMessage(LocalMessage message) async {
    final messages = await _messages;
    final chats = await _chats;
    final existing = await messages.get(message.id);
    await messages.put(message.id, message);

    final chat = await chats.get(message.chatId);
    final previous = chat?.value;
    final isNewIncoming =
        existing == null && message.direction == MessageDirection.incoming;
    final ChatSummary next;
    if (previous == null) {
      next = ChatSummary(
        chatId: message.chatId,
        peerUserId: message.peerUserId,
        lastBody: message.body,
        lastAt: message.sentAt,
        unreadCount: isNewIncoming ? 1 : 0,
      );
    } else {
      final isLatest = !message.sentAt.isBefore(previous.lastAt);
      next = ChatSummary(
        chatId: message.chatId,
        peerUserId: message.peerUserId,
        lastBody: isLatest ? message.body : previous.lastBody,
        lastAt: isLatest ? message.sentAt : previous.lastAt,
        unreadCount: previous.unreadCount + (isNewIncoming ? 1 : 0),
      );
    }
    await chats.put(next.chatId, next);
  }

  @override
  Future<List<LocalMessage>> messagesFor(
    String chatId, {
    int limit = 1000,
    DateTime? before,
  }) async {
    final messages = await _messages;
    final where = before == null
        ? RawWhere.eq('chatId', chatId)
        : RawWhere.eq('chatId', chatId) &
              RawWhere.lt('sentAt', before.toUtc().toIso8601String());
    // Newest-first makes paging cheap; reverse back to chronological order for
    // the bubble list.
    final documents = await messages.query(
      RawQuery(
        where: where,
        orderBy: <RawOrder>[RawOrder.desc('sentAt')],
        limit: limit,
      ),
    );
    return documents.reversed.map((document) => document.value).toList();
  }

  @override
  Future<List<ChatSummary>> chats() async {
    final chats = await _chats;
    final documents = await chats.query(
      RawQuery(orderBy: <RawOrder>[RawOrder.desc('lastAt')], limit: 1000),
    );
    return documents.map((document) => document.value).toList();
  }

  @override
  Future<void> markChatRead(String chatId) async {
    final chats = await _chats;
    final chat = await chats.get(chatId);
    if (chat == null || chat.value.unreadCount == 0) return;
    await chats.put(
      chatId,
      ChatSummary(
        chatId: chat.value.chatId,
        peerUserId: chat.value.peerUserId,
        lastBody: chat.value.lastBody,
        lastAt: chat.value.lastAt,
      ),
    );
  }

  @override
  Future<void> saveOutbox(PendingEnvelope envelope) async {
    final outbox = await _outbox;
    await outbox.put(envelope.id, envelope);
  }

  @override
  Future<List<PendingEnvelope>> outbox() async {
    final outbox = await _outbox;
    final documents = await outbox.query(
      RawQuery(orderBy: <RawOrder>[RawOrder.asc('createdAt')], limit: 1000),
    );
    return documents.map((document) => document.value).toList();
  }

  @override
  Future<void> removeOutbox(String id) async {
    final outbox = await _outbox;
    await outbox.delete(id);
  }

  @override
  Future<void> deleteMessage(String id) async {
    final messages = await _messages;
    final chats = await _chats;
    final existing = await messages.get(id);
    if (existing == null) return;
    final chatId = existing.value.chatId;
    await messages.delete(id);
    final remaining = await messages.query(
      RawQuery(
        where: RawWhere.eq('chatId', chatId),
        orderBy: <RawOrder>[RawOrder.desc('sentAt')],
        limit: 1,
      ),
    );
    final chat = await chats.get(chatId);
    if (remaining.isEmpty) {
      await chats.delete(chatId);
      return;
    }
    if (chat == null) return;
    final latest = remaining.first.value;
    await chats.put(
      chatId,
      ChatSummary(
        chatId: chatId,
        peerUserId: chat.value.peerUserId,
        lastBody: latest.body,
        lastAt: latest.sentAt,
        unreadCount: chat.value.unreadCount,
      ),
    );
  }

  @override
  Future<void> markState(String id, MessageState state) async {
    final messages = await _messages;
    final message = await messages.get(id);
    if (message == null) return;
    final current = message.value.state;
    if (state == current) return;
    if (state == MessageState.failed) {
      // A failed retry must not erase proof that the peer already received it.
      if (current == MessageState.delivered || current == MessageState.read) {
        return;
      }
    } else if (_stateRank(state) < _stateRank(current)) {
      return;
    }
    await messages.put(id, message.value.copyWith(state: state));
  }

  static int _stateRank(MessageState state) => switch (state) {
    MessageState.pending => 0,
    MessageState.failed => 0,
    MessageState.sent => 1,
    MessageState.delivered => 2,
    MessageState.read => 3,
  };
}

Object? _encodeMessage(LocalMessage value) => value.toJson();

Object? _encodeChat(ChatSummary value) => value.toJson();

Object? _encodeOutbox(PendingEnvelope value) => value.toJson();

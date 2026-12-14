import 'package:flutter_test/flutter_test.dart';
import 'package:raw_lib/storage.dart';

import 'package:sayin/core/storage/local_database.dart';
import 'package:sayin/features/chat/data/raw_message_repository.dart';
import 'package:sayin/features/chat/domain/message_repository.dart';

class MemoryLocalDatabase implements LocalDatabase {
  MemoryDocumentStore? _store;

  @override
  Future<RawDocumentStore> open() async {
    return _store ??= await MemoryDocumentStore.open(name: 'messages-test');
  }

  @override
  Future<void> close() async {}

  @override
  Future<void> wipe() async {}
}

LocalMessage message({
  required String id,
  required String body,
  required DateTime sentAt,
  MessageDirection direction = MessageDirection.outgoing,
}) {
  return LocalMessage(
    id: id,
    chatId: 'chat-a',
    peerUserId: 'bob',
    senderUserId: direction == MessageDirection.outgoing ? 'alice' : 'bob',
    body: body,
    sentAt: sentAt,
    direction: direction,
    state: MessageState.sent,
  );
}

void main() {
  late RawMessageRepository repository;

  setUp(() {
    repository = RawMessageRepository(database: MemoryLocalDatabase());
  });

  test('stores ordered history and updates summaries', () async {
    final base = DateTime.utc(2026, 1, 1, 12);
    await repository.saveMessage(
      message(
        id: 'm2',
        body: 'second',
        sentAt: base.add(const Duration(minutes: 2)),
      ),
    );
    await repository.saveMessage(
      message(
        id: 'm1',
        body: 'first',
        sentAt: base.add(const Duration(minutes: 1)),
      ),
    );

    final history = await repository.messagesFor('chat-a');
    expect(history.map((item) => item.body), <String>['first', 'second']);

    final chats = await repository.chats();
    expect(chats.single.chatId, 'chat-a');
    expect(chats.single.lastBody, 'second');
    expect(chats.single.unreadCount, 0);

    await repository.saveMessage(
      message(
        id: 'm3',
        body: 'incoming',
        sentAt: base.add(const Duration(minutes: 3)),
        direction: MessageDirection.incoming,
      ),
    );
    expect((await repository.chats()).single.unreadCount, 1);

    await repository.markChatRead('chat-a');
    expect((await repository.chats()).single.unreadCount, 0);
  });

  test('updates delivery state and outbox entries', () async {
    final base = DateTime.utc(2026, 1, 1, 12);
    await repository.saveMessage(
      message(id: 'm1', body: 'pending', sentAt: base),
    );

    final pending = PendingEnvelope(
      id: 'm1',
      toUserId: 'bob',
      envelope: <String, dynamic>{'id': 'm1'},
      createdAt: base,
    );
    await repository.saveOutbox(pending);
    expect((await repository.outbox()).single.id, 'm1');

    await repository.markState('m1', MessageState.sent);
    expect(
      (await repository.messagesFor('chat-a')).single.state,
      MessageState.sent,
    );

    await repository.removeOutbox('m1');
    expect(await repository.outbox(), isEmpty);
  });

  test('keeps the newest window of a long conversation', () async {
    final base = DateTime.utc(2026, 1, 1, 12);
    for (var index = 0; index < 1001; index++) {
      await repository.saveMessage(
        message(
          id: 'm$index',
          body: 'body $index',
          sentAt: base.add(Duration(seconds: index)),
        ),
      );
    }

    final history = await repository.messagesFor('chat-a');
    expect(history, hasLength(1000));
    expect(history.first.id, 'm1');
    expect(history.last.id, 'm1000');
    expect(history.first.sentAt.isBefore(history.last.sentAt), isTrue);
  });

  test('loads older pages before the oldest loaded message', () async {
    final base = DateTime.utc(2026, 1, 1, 12);
    for (var index = 0; index < 1201; index++) {
      await repository.saveMessage(
        message(
          id: 'm$index',
          body: 'body $index',
          sentAt: base.add(Duration(seconds: index)),
        ),
      );
    }

    final newest = await repository.messagesFor('chat-a');
    expect(newest, hasLength(1000));
    expect(newest.first.id, 'm201');

    final older = await repository.messagesFor(
      'chat-a',
      before: newest.first.sentAt,
    );
    expect(older, hasLength(201));
    expect(older.first.id, 'm0');
    expect(older.last.id, 'm200');
  });

  test('never downgrades a delivery state', () async {
    final base = DateTime.utc(2026, 1, 1, 12);
    await repository.saveMessage(message(id: 'm1', body: 'hi', sentAt: base));

    await repository.markState('m1', MessageState.read);
    await repository.markState('m1', MessageState.sent);
    await repository.markState('m1', MessageState.delivered);
    await repository.markState('m1', MessageState.failed);
    expect(
      (await repository.messagesFor('chat-a')).single.state,
      MessageState.read,
    );

    await repository.saveMessage(
      message(
        id: 'm2',
        body: 'pending',
        sentAt: base.add(const Duration(minutes: 1)),
      ).copyWith(state: MessageState.pending),
    );
    await repository.markState('m2', MessageState.failed);
    expect(
      (await repository.messagesFor('chat-a')).last.state,
      MessageState.failed,
    );
    await repository.markState('m2', MessageState.sent);
    expect(
      (await repository.messagesFor('chat-a')).last.state,
      MessageState.sent,
    );
  });

  test('deletes a message and recomputes the chat summary', () async {
    final base = DateTime.utc(2026, 1, 1, 12);
    await repository.saveMessage(
      message(id: 'm1', body: 'first', sentAt: base),
    );
    await repository.saveMessage(
      message(
        id: 'm2',
        body: 'second',
        sentAt: base.add(const Duration(minutes: 1)),
      ),
    );

    await repository.deleteMessage('m2');
    expect(
      (await repository.messagesFor('chat-a')).map((item) => item.id),
      <String>['m1'],
    );
    expect((await repository.chats()).single.lastBody, 'first');

    await repository.deleteMessage('m1');
    expect(await repository.messagesFor('chat-a'), isEmpty);
    expect(await repository.chats(), isEmpty);
  });
}

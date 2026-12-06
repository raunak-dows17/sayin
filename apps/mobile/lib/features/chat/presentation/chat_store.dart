import 'package:raw_lib/raw_lib.dart';

import 'package:sayin/core/security/identity_service.dart';
import 'package:sayin/features/auth/presentation/auth_store.dart';
import 'package:sayin/features/chat/crypto/envelope_service.dart';
import 'package:sayin/features/chat/domain/device_directory.dart';
import 'package:sayin/features/chat/domain/message_repository.dart';
import 'package:sayin/features/chat/domain/relay_repository.dart';
import 'package:sayin/features/contacts/domain/contact_repository.dart';

/// Owns the local chat list, the open conversation, and the outbox.
class ChatStore extends RawStore {
  ChatStore({
    required this.repository,
    required this.directory,
    required this.relay,
    required this.identityService,
    required this.envelopes,
    required this.auth,
  });

  final MessageRepository repository;
  final DeviceDirectory directory;
  final RelayRepository relay;
  final IdentityService identityService;
  final EnvelopeService envelopes;
  final AuthStore auth;

  final RawValue<List<ChatSummary>> chats = RawValue<List<ChatSummary>>(
    const <ChatSummary>[],
    debugName: 'chatSummaries',
  );
  final RawValue<Contact?> peer = RawValue<Contact?>(
    null,
    debugName: 'chatPeer',
  );
  final RawValue<List<LocalMessage>> messages = RawValue<List<LocalMessage>>(
    const <LocalMessage>[],
    debugName: 'chatMessages',
  );
  final RawValue<bool> loading = RawValue<bool>(
    false,
    debugName: 'chatLoading',
  );
  final RawValue<String?> error = RawValue<String?>(
    null,
    debugName: 'chatError',
  );

  String? _chatId;
  bool _syncing = false;

  String? get chatId => _chatId;

  Future<void> refreshChats() async {
    loading.value = true;
    try {
      chats.value = await repository.chats();
      error.value = null;
    } on Object catch (next) {
      error.value = next.toString();
    } finally {
      loading.value = false;
    }
  }

  Future<void> open(Contact contact) async {
    final userId = auth.userId;
    if (userId == null) {
      throw const RawLibException(
        code: 'UNAUTHORIZED',
        message: 'Sign in to open a conversation',
      );
    }
    peer.value = contact;
    _chatId = await envelopes.chatIdFor(userId, contact.id);
    loading.value = true;
    try {
      messages.value = await repository.messagesFor(_chatId!);
      await repository.markChatRead(_chatId!);
      await refreshChats();
      error.value = null;
    } on Object catch (next) {
      error.value = next.toString();
      rethrow;
    } finally {
      loading.value = false;
    }
  }

  Future<void> reloadMessages() async {
    final chat = _chatId;
    if (chat == null) return;
    messages.value = await repository.messagesFor(chat);
  }

  /// Encrypts and stores an outgoing message, then attempts delivery.
  Future<void> send(String text) async {
    final body = text.trim();
    final contact = peer.value;
    final userId = auth.userId;
    if (body.isEmpty || contact == null || userId == null) return;
    final identity = await identityService.load();
    if (identity == null) {
      throw const RawLibException(
        code: 'UNAUTHORIZED',
        message: 'Device identity is unavailable',
      );
    }
    final devices = await directory.devicesFor(contact.id);
    if (devices.isEmpty) {
      throw const RawLibException(
        code: 'NOT_FOUND',
        message: 'This contact has no active device',
      );
    }
    final chat = await envelopes.chatIdFor(userId, contact.id);
    final envelope = await envelopes.seal(
      sender: identity,
      senderUserId: userId,
      recipients: <RecipientDevice>[
        for (final device in devices)
          RecipientDevice(
            userId: contact.id,
            deviceId: device.deviceId,
            agreementPublicKey: device.agreementPublicKey,
          ),
      ],
      plaintext: body,
    );
    final message = LocalMessage(
      id: envelope.id,
      chatId: chat,
      peerUserId: contact.id,
      senderUserId: userId,
      body: body,
      sentAt: DateTime.parse(envelope.sentAt).toUtc(),
      direction: MessageDirection.outgoing,
      state: MessageState.pending,
    );
    await repository.saveMessage(message);
    await repository.saveOutbox(
      PendingEnvelope(
        id: envelope.id,
        toUserId: contact.id,
        envelope: envelope.toJson(),
        createdAt: DateTime.now().toUtc(),
      ),
    );
    await reloadMessages();
    await refreshChats();

    try {
      await relay.send(toUserId: contact.id, envelope: envelope.toJson());
      await repository.markState(envelope.id, MessageState.sent);
      await repository.removeOutbox(envelope.id);
      await reloadMessages();
      error.value = null;
    } on Object catch (next) {
      error.value = next.toString();
      rethrow;
    }
  }

  /// Fetches, opens, stores, and acknowledges queued envelopes.
  Future<void> syncIncoming() async {
    if (_syncing) return;
    final userId = auth.userId;
    if (userId == null) return;
    _syncing = true;
    try {
      final payloads = await relay.pending();
      final acknowledged = <String>[];
      for (final payload in payloads) {
        try {
          final envelope = MessageEnvelope.fromJson(payload);
          if (envelope.sender.userId == userId) {
            acknowledged.add(envelope.id);
            continue;
          }
          final devices = await directory.devicesFor(envelope.sender.userId);
          PublicDevice? senderDevice;
          for (final device in devices) {
            if (device.deviceId == envelope.sender.deviceId) {
              senderDevice = device;
              break;
            }
          }
          if (senderDevice == null ||
              senderDevice.keyFingerprint != envelope.sender.keyFingerprint) {
            continue;
          }
          final identity = await identityService.load();
          if (identity == null) return;
          final opened = await envelopes.open(
            envelope: envelope,
            recipientUserId: userId,
            recipient: identity,
            senderSigningPublicKey: senderDevice.signingPublicKey,
          );
          await repository.saveMessage(
            LocalMessage(
              id: opened.id,
              chatId: opened.chatId,
              peerUserId: opened.senderUserId,
              senderUserId: opened.senderUserId,
              body: opened.body,
              sentAt:
                  DateTime.tryParse(opened.sentAt)?.toUtc() ??
                  DateTime.now().toUtc(),
              direction: MessageDirection.incoming,
              state: MessageState.delivered,
            ),
          );
          acknowledged.add(envelope.id);
        } on Object {
          // Leave malformed or undecryptable envelopes queued for inspection.
        }
      }
      if (acknowledged.isNotEmpty) await relay.ack(acknowledged);
      if (_chatId != null) await repository.markChatRead(_chatId!);
      await reloadMessages();
      await refreshChats();
    } finally {
      _syncing = false;
    }
  }

  /// Retries envelopes left in the outbox by an offline send.
  Future<void> flushOutbox() async {
    final pending = await repository.outbox();
    for (final entry in pending) {
      try {
        await relay.send(toUserId: entry.toUserId, envelope: entry.envelope);
        await repository.removeOutbox(entry.id);
        await repository.markState(entry.id, MessageState.sent);
      } on Object {
        await repository.saveOutbox(entry.incrementAttempt());
      }
    }
    await reloadMessages();
    await refreshChats();
  }

  @override
  void onInit() {
    own(chats);
    own(peer);
    own(messages);
    own(loading);
    own(error);
  }
}

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:raw_lib/raw_lib.dart';

import 'package:sayin/core/live/live_gateway.dart';
import 'package:sayin/core/security/identity_service.dart';
import 'package:sayin/features/auth/presentation/auth_store.dart';
import 'package:sayin/features/chat/crypto/envelope_service.dart';
import 'package:sayin/features/chat/crypto/safety_number.dart';
import 'package:sayin/features/chat/domain/device_directory.dart';
import 'package:sayin/features/chat/domain/message_repository.dart';
import 'package:sayin/features/chat/domain/peer_trust.dart';
import 'package:sayin/features/chat/domain/relay_repository.dart';
import 'package:sayin/features/contacts/domain/contact_repository.dart';
import 'package:sayin/features/media/data/media_crypto.dart';
import 'package:sayin/features/media/domain/media.dart';
import 'package:sayin/features/profile/presentation/privacy_settings_store.dart';

bool _sameMessages(List<LocalMessage> left, List<LocalMessage> right) {
  if (identical(left, right)) return true;
  if (left.length != right.length) return false;
  for (var index = 0; index < left.length; index++) {
    final a = left[index];
    final b = right[index];
    if (a.id != b.id ||
        a.chatId != b.chatId ||
        a.peerUserId != b.peerUserId ||
        a.senderUserId != b.senderUserId ||
        a.body != b.body ||
        a.sentAt != b.sentAt ||
        a.direction != b.direction ||
        a.state != b.state ||
        a.mediaId != b.mediaId ||
        a.mediaMime != b.mediaMime ||
        a.mediaKind != b.mediaKind ||
        a.mediaSize != b.mediaSize ||
        a.mediaKey != b.mediaKey ||
        a.mediaNonce != b.mediaNonce ||
        a.mediaMac != b.mediaMac) {
      return false;
    }
  }
  return true;
}

bool _sameChats(List<ChatSummary> left, List<ChatSummary> right) {
  if (identical(left, right)) return true;
  if (left.length != right.length) return false;
  for (var index = 0; index < left.length; index++) {
    final a = left[index];
    final b = right[index];
    if (a.chatId != b.chatId ||
        a.peerUserId != b.peerUserId ||
        a.lastBody != b.lastBody ||
        a.lastAt != b.lastAt ||
        a.unreadCount != b.unreadCount) {
      return false;
    }
  }
  return true;
}

/// Owns the local chat list, the open conversation, and the outbox.
class ChatStore extends RawStore {
  ChatStore({
    required this.repository,
    required this.directory,
    required this.relay,
    required this.identityService,
    required this.envelopes,
    required this.safetyNumbers,
    required this.trustRepository,
    required this.mediaRepository,
    required this.mediaApi,
    required this.mediaCrypto,
    required this.auth,
    this.live,
    this.privacy,
  });

  final MessageRepository repository;
  final DeviceDirectory directory;
  final RelayRepository relay;
  final IdentityService identityService;
  final EnvelopeService envelopes;
  final SafetyNumberService safetyNumbers;
  final PeerTrustRepository trustRepository;
  final MediaRepository mediaRepository;
  final MediaGateway mediaApi;
  final MediaCryptoService mediaCrypto;
  final AuthStore auth;
  final LiveGateway? live;
  final PrivacySettingsStore? privacy;

  final RawValue<List<ChatSummary>> chats = RawValue<List<ChatSummary>>(
    const <ChatSummary>[],
    debugName: 'chatSummaries',
    equals: _sameChats,
  );
  final RawValue<Contact?> peer = RawValue<Contact?>(
    null,
    debugName: 'chatPeer',
  );
  final RawValue<List<LocalMessage>> messages = RawValue<List<LocalMessage>>(
    const <LocalMessage>[],
    debugName: 'chatMessages',
    equals: _sameMessages,
  );
  final RawValue<bool> loading = RawValue<bool>(
    false,
    debugName: 'chatLoading',
  );
  final RawValue<String?> error = RawValue<String?>(
    null,
    debugName: 'chatError',
  );
  final RawValue<bool> peerTyping = RawValue<bool>(
    false,
    debugName: 'chatPeerTyping',
  );
  final RawValue<PeerTrust?> trust = RawValue<PeerTrust?>(
    null,
    debugName: 'chatTrust',
  );
  final RawValue<String?> observedSafetyNumber = RawValue<String?>(
    null,
    debugName: 'chatObservedSafetyNumber',
  );
  final RawValue<bool> safetyChanged = RawValue<bool>(
    false,
    debugName: 'chatSafetyChanged',
  );
  final RawValue<bool> hasOlder = RawValue<bool>(
    false,
    debugName: 'chatHasOlder',
  );
  final RawValue<bool> loadingOlder = RawValue<bool>(
    false,
    debugName: 'chatLoadingOlder',
  );
  final RawValue<double?> uploadProgress = RawValue<double?>(
    null,
    debugName: 'chatUploadProgress',
  );
  final RawValue<Map<String, double>> mediaProgress =
      RawValue<Map<String, double>>(
        const <String, double>{},
        debugName: 'chatMediaProgress',
      );
  final RawValue<Set<String>> mediaFailed = RawValue<Set<String>>(
    const <String>{},
    debugName: 'chatMediaFailed',
  );
  final RawValue<int> mediaRevision = RawValue<int>(
    0,
    debugName: 'chatMediaRevision',
  );
  final RawValue<String?> notice = RawValue<String?>(
    null,
    debugName: 'chatNotice',
  );

  /// Newest-window page size. Older history is fetched on demand.
  static const int pageSize = 1000;

  /// After this many relay failures the message is marked failed and dropped
  /// from the outbox instead of retrying forever.
  static const int maxOutboxAttempts = 8;

  String? _chatId;
  String? _observedFingerprint;
  bool _syncing = false;
  bool _loadingOlder = false;
  final Map<String, Future<void>> _mediaDownloads = <String, Future<void>>{};
  StreamSubscription<String>? _liveSubscription;
  RawSubscription? _liveConnectionSubscription;
  RawSubscription? _authSubscription;
  RawSubscription? _dataEpochSubscription;

  String? get chatId => _chatId;

  bool get peerOnline {
    final contact = peer.value;
    return contact != null &&
        (live?.online.value.contains(contact.id) ?? false);
  }

  DateTime? get peerLastSeen {
    final contact = peer.value;
    if (contact == null) return null;
    return live?.lastSeen.value[contact.id];
  }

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

  /// Flushes queued sends and pulls new envelopes before refreshing the list.
  Future<void> refreshAll() async {
    await flushOutbox();
    await syncIncoming();
    await refreshChats();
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
      final history = await repository.messagesFor(_chatId!, limit: pageSize);
      messages.value = history;
      hasOlder.value = history.length >= pageSize;
      mediaFailed.value = const <String>{};
      await repository.markChatRead(_chatId!);
      await _sendReadReceipts(messages.value);
      try {
        await refreshTrust();
      } on Object {
        // Trust is a safety warning, not a prerequisite for reading history.
      }
      await refreshTyping();
      await refreshChats();
      error.value = null;
      unawaited(_resumeMediaDownloads());
    } on Object catch (next) {
      error.value = next.toString();
      rethrow;
    } finally {
      loading.value = false;
    }
  }

  /// Loads the next page of history above the oldest loaded message.
  Future<void> loadOlder() async {
    final chat = _chatId;
    final current = messages.value;
    if (chat == null || _loadingOlder || !hasOlder.value || current.isEmpty) {
      return;
    }
    _loadingOlder = true;
    loadingOlder.value = true;
    try {
      final older = await repository.messagesFor(
        chat,
        limit: pageSize,
        before: current.first.sentAt,
      );
      if (older.isEmpty) {
        hasOlder.value = false;
        return;
      }
      final known = current.map((message) => message.id).toSet();
      final merged = <LocalMessage>[
        for (final message in older)
          if (known.add(message.id)) message,
        ...current,
      ];
      messages.value = merged;
      hasOlder.value = older.length >= pageSize;
    } finally {
      _loadingOlder = false;
      loadingOlder.value = false;
    }
  }

  /// Retries an attachment that failed to download.
  Future<void> retryMedia(String mediaId) async {
    final message = _messageWithMedia(mediaId);
    if (message == null) return;
    final attachment = _attachmentFor(message);
    if (attachment == null) return;
    final next = Set<String>.of(mediaFailed.value)..remove(mediaId);
    mediaFailed.value = next;
    final existing = _mediaDownloads[mediaId];
    if (existing != null) {
      await existing;
      return;
    }
    await _downloadMedia(attachment);
  }

  void clearNotice() {
    if (notice.value == null) return;
    notice.value = null;
  }

  Future<void> refreshTrust() async {
    final contact = peer.value;
    final userId = auth.userId;
    if (contact == null || userId == null) return;
    final identity = await identityService.load();
    if (identity == null) return;
    final devices = await directory.devicesFor(contact.id);
    await _observeTrust(contact.id, userId, identity, devices);
  }

  Future<void> _observeTrust(
    String peerUserId,
    String selfUserId,
    DeviceIdentity identity,
    List<PublicDevice> devices,
  ) async {
    final fingerprint = safetyNumbers.fingerprintFor(devices);
    final number = await safetyNumbers.compute(
      selfUserId: selfUserId,
      selfFingerprint: identity.keyFingerprint,
      peerUserId: peerUserId,
      peerDevices: devices,
    );
    _observedFingerprint = fingerprint;
    observedSafetyNumber.value = number;

    var stored = await trustRepository.get(peerUserId);
    if (stored == null) {
      stored = PeerTrust(
        peerUserId: peerUserId,
        fingerprint: fingerprint,
        safetyNumber: number,
      );
      await trustRepository.save(stored);
    }
    trust.value = stored;
    safetyChanged.value = stored.fingerprint != fingerprint;
  }

  Future<void> verifySafety() async {
    final contact = peer.value;
    final fingerprint = _observedFingerprint;
    final number = observedSafetyNumber.value;
    if (contact == null || fingerprint == null || number == null) {
      await refreshTrust();
    }
    final peerUserId = contact?.id;
    final observed = _observedFingerprint;
    final observedNumber = observedSafetyNumber.value;
    if (peerUserId == null || observed == null || observedNumber == null) {
      return;
    }
    final verified = PeerTrust(
      peerUserId: peerUserId,
      fingerprint: observed,
      safetyNumber: observedNumber,
      verifiedAt: DateTime.now().toUtc(),
    );
    await trustRepository.save(verified);
    trust.value = verified;
    safetyChanged.value = false;
  }

  Future<void> refreshTyping() async {
    final contact = peer.value;
    if (contact == null) {
      peerTyping.value = false;
      return;
    }
    try {
      peerTyping.value = await relay.typingStatus(contact.id);
    } on Object {
      peerTyping.value = false;
    }
  }

  Future<void> setTyping(bool typing) async {
    final contact = peer.value;
    if (contact == null) return;
    try {
      await relay.setTyping(toUserId: contact.id, typing: typing);
    } on Object {
      // Typing is best-effort and expires server-side.
    }
  }

  Future<void> _sendReadReceipts(List<LocalMessage> history) async {
    if (privacy != null && !privacy!.settings.value.readReceipts) return;
    var changed = false;
    for (final message in history) {
      if (message.direction != MessageDirection.incoming ||
          message.state != MessageState.delivered) {
        continue;
      }
      try {
        await relay.sendReceipt(
          toUserId: message.senderUserId,
          envelopeId: message.id,
          chatId: message.chatId,
          type: ReceiptType.read,
        );
        await repository.markState(message.id, MessageState.read);
        changed = true;
      } on Object {
        // Retry on the next open; the local state stays delivered.
      }
    }
    if (changed) {
      messages.value = await repository.messagesFor(_chatId!);
    }
  }

  Future<void> syncReceipts() async {
    final receipts = await relay.pendingReceipts();
    if (receipts.isEmpty) return;
    final showReads = privacy?.settings.value.readReceipts ?? true;
    for (final receipt in receipts) {
      await repository.markState(
        receipt.envelopeId,
        receipt.type == ReceiptType.read && showReads
            ? MessageState.read
            : MessageState.delivered,
      );
    }
    await relay.ackReceipts(receipts.map((receipt) => receipt.id).toList());
    await reloadMessages();
    await refreshChats();
  }

  Future<void> reloadMessages() async {
    final chat = _chatId;
    if (chat == null) return;
    // Keep every page the reader has already loaded, but refresh their state
    // (receipts, outbox progress) after a sync.
    final target = messages.value.length < pageSize
        ? pageSize
        : messages.value.length;
    final fresh = await repository.messagesFor(chat, limit: pageSize);
    if (fresh.length < pageSize) {
      messages.value = fresh;
      hasOlder.value = false;
      return;
    }
    var loaded = fresh;
    var exhausted = false;
    while (loaded.length < target) {
      final older = await repository.messagesFor(
        chat,
        limit: pageSize,
        before: loaded.first.sentAt,
      );
      if (older.isEmpty) {
        exhausted = true;
        break;
      }
      final previousLength = loaded.length;
      final known = loaded.map((message) => message.id).toSet();
      loaded = <LocalMessage>[
        for (final message in older)
          if (known.add(message.id)) message,
        ...loaded,
      ];
      if (loaded.length == previousLength) {
        exhausted = true;
        break;
      }
    }
    messages.value = loaded;
    hasOlder.value = !exhausted;
    unawaited(_resumeMediaDownloads());
  }

  Future<void> deleteMessage(LocalMessage message) async {
    await repository.deleteMessage(message.id);
    await reloadMessages();
    await refreshChats();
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
    await _observeTrust(contact.id, userId, identity, devices);
    if (safetyChanged.value) {
      throw const RawLibException(
        code: 'CONFLICT',
        message: 'Safety number changed. Verify this contact before sending.',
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
            keyFingerprint: device.keyFingerprint,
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
    await _storeAndSend(contact: contact, envelope: envelope, message: message);
  }

  /// Encrypts and uploads a photo/video, then sends its key in the envelope.
  Future<void> sendMedia({
    required Uint8List bytes,
    required String mimeType,
    String caption = '',
  }) async {
    final contact = peer.value;
    final userId = auth.userId;
    if (contact == null || userId == null || bytes.isEmpty) return;
    if (bytes.length > 12 * 1024 * 1024) {
      throw const RawLibException(
        code: 'VALIDATION_FAILED',
        message: 'Choose a photo or video smaller than 12 MB',
      );
    }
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
    await _observeTrust(contact.id, userId, identity, devices);
    if (safetyChanged.value) {
      throw const RawLibException(
        code: 'CONFLICT',
        message: 'Safety number changed. Verify this contact before sending.',
      );
    }

    final kind = mimeType.startsWith('video/')
        ? MediaKind.video
        : mimeType.startsWith('audio/')
        ? MediaKind.audio
        : MediaKind.image;
    final encrypted = await mediaCrypto.encrypt(bytes);
    final isSelf = contact.id == userId;
    final String mediaId;
    if (isSelf) {
      mediaId = generateUuidV4();
    } else {
      uploadProgress.value = 0;
      try {
        mediaId = await mediaApi.uploadChatMedia(
          ciphertext: encrypted.ciphertext,
          mimeType: mimeType,
          recipientUserId: contact.id,
          onProgress: (fraction) => uploadProgress.value = fraction ?? 0,
        );
      } finally {
        uploadProgress.value = null;
      }
    }
    final attachment = MediaAttachment(
      id: mediaId,
      kind: kind,
      mimeType: mimeType,
      size: bytes.length,
      key: encrypted.key,
      nonce: encrypted.nonce,
      mac: encrypted.mac,
    );
    final chat = await envelopes.chatIdFor(userId, contact.id);
    final envelope = await envelopes.sealPayload(
      sender: identity,
      senderUserId: userId,
      recipients: <RecipientDevice>[
        for (final device in devices)
          RecipientDevice(
            userId: contact.id,
            deviceId: device.deviceId,
            agreementPublicKey: device.agreementPublicKey,
            keyFingerprint: device.keyFingerprint,
          ),
      ],
      payload: <String, dynamic>{
        'type': 'media',
        'body': caption.trim(),
        'media': attachment.toJson(),
      },
    );
    await mediaRepository.save(
      LocalMedia(
        id: mediaId,
        kind: kind,
        mimeType: mimeType,
        size: bytes.length,
        data: base64Encode(bytes),
        createdAt: DateTime.now().toUtc(),
      ),
    );
    final message = LocalMessage(
      id: envelope.id,
      chatId: chat,
      peerUserId: contact.id,
      senderUserId: userId,
      body: caption.trim(),
      sentAt: DateTime.parse(envelope.sentAt).toUtc(),
      direction: MessageDirection.outgoing,
      state: MessageState.pending,
      mediaId: mediaId,
      mediaMime: mimeType,
      mediaKind: kind.name,
      mediaSize: bytes.length,
    );
    await _storeAndSend(contact: contact, envelope: envelope, message: message);
  }

  Future<void> _storeAndSend({
    required Contact contact,
    required MessageEnvelope envelope,
    required LocalMessage message,
  }) async {
    await repository.saveMessage(message);

    if (contact.id == auth.userId) {
      await repository.markState(envelope.id, MessageState.sent);
      await reloadMessages();
      await refreshChats();
      error.value = null;
      return;
    }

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
      error.value = null;
      await reloadMessages();
    } on Object catch (next) {
      // The message is already stored with the outbox, so an offline send is a
      // queued message rather than an error the user has to retry by hand.
      if (_isOffline(next)) {
        error.value = null;
        notice.value = 'Queued — will send when you are online.';
        await reloadMessages();
        return;
      }
      error.value = next.toString();
      await reloadMessages();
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
      final batch = await relay.pending();
      final payloads = batch.envelopes;
      final acknowledged = <String>[
        // The server quarantines envelopes it handed out too many times.
        for (final payload in batch.dead)
          if (payload['id'] case final String id when id.isNotEmpty) id,
      ];
      for (final payload in payloads) {
        try {
          final envelope = MessageEnvelope.fromJson(payload);
          if (envelope.sender.userId == userId) {
            acknowledged.add(envelope.id);
            continue;
          }
          final devices = await directory.devicesFor(envelope.sender.userId);
          final identity = await identityService.load();
          if (identity == null) return;
          if (peer.value?.id == envelope.sender.userId) {
            await _observeTrust(
              envelope.sender.userId,
              userId,
              identity,
              devices,
            );
          }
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
          final opened = await envelopes.openPayload(
            envelope: envelope,
            recipientUserId: userId,
            recipient: identity,
            senderSigningPublicKey: senderDevice.signingPublicKey,
            senderAgreementPublicKey: senderDevice.agreementPublicKey,
          );
          final readNow =
              _chatId == opened.chatId &&
              (privacy?.settings.value.readReceipts ?? true);
          final sentAt =
              DateTime.tryParse(opened.sentAt)?.toUtc() ??
              DateTime.now().toUtc();
          LocalMessage message;
          MediaAttachment? attachment;
          if (opened.type == 'media') {
            final mediaJson = asJson(opened.payload['media']);
            if (mediaJson == null) {
              throw const RawLibException(
                code: 'DECODE_ERROR',
                message: 'Media attachment is missing',
              );
            }
            attachment = MediaAttachment.fromJson(mediaJson);
            message = LocalMessage(
              id: opened.id,
              chatId: opened.chatId,
              peerUserId: opened.senderUserId,
              senderUserId: opened.senderUserId,
              body: opened.body,
              sentAt: sentAt,
              direction: MessageDirection.incoming,
              state: MessageState.delivered,
              mediaId: attachment.id,
              mediaMime: attachment.mimeType,
              mediaKind: attachment.kind.name,
              mediaSize: attachment.size,
              mediaKey: attachment.key,
              mediaNonce: attachment.nonce,
              mediaMac: attachment.mac,
            );
          } else {
            message = LocalMessage(
              id: opened.id,
              chatId: opened.chatId,
              peerUserId: opened.senderUserId,
              senderUserId: opened.senderUserId,
              body: opened.body,
              sentAt: sentAt,
              direction: MessageDirection.incoming,
              state: MessageState.delivered,
            );
          }
          await repository.saveMessage(message);
          acknowledged.add(envelope.id);
          // Store the message first, then fetch the blob in the background so
          // a large attachment cannot stall the rest of the queue.
          if (attachment != null) unawaited(_downloadMedia(attachment));
          try {
            await relay.sendReceipt(
              toUserId: opened.senderUserId,
              envelopeId: opened.id,
              chatId: opened.chatId,
              type: readNow ? ReceiptType.read : ReceiptType.delivered,
            );
            if (readNow) {
              await repository.markState(opened.id, MessageState.read);
            }
          } on Object {
            // The message stays delivered; opening the chat retries the read
            // receipt from the local outbox state.
          }
        } on Object {
          // Leave malformed or undecryptable envelopes queued for inspection.
        }
      }
      if (acknowledged.isNotEmpty) await relay.ack(acknowledged);
      if (_chatId != null) await repository.markChatRead(_chatId!);
      await syncReceipts();
      await refreshTyping();
      await reloadMessages();
      await refreshChats();
    } finally {
      _syncing = false;
    }
  }

  /// Retries envelopes left in the outbox by an offline send.
  Future<void> flushOutbox() async {
    final pending = await repository.outbox();
    var failed = 0;
    for (final entry in pending) {
      if (entry.attempts >= maxOutboxAttempts) {
        await repository.removeOutbox(entry.id);
        await repository.markState(entry.id, MessageState.failed);
        failed++;
        continue;
      }
      try {
        await relay.send(toUserId: entry.toUserId, envelope: entry.envelope);
        await repository.removeOutbox(entry.id);
        await repository.markState(entry.id, MessageState.sent);
      } on Object catch (error) {
        // Being offline keeps the message queued without spending its
        // permanent-failure budget. Real relay rejections still count.
        if (_isOffline(error)) continue;
        final next = entry.incrementAttempt();
        if (next.attempts >= maxOutboxAttempts) {
          await repository.removeOutbox(entry.id);
          await repository.markState(entry.id, MessageState.failed);
          failed++;
        } else {
          await repository.saveOutbox(next);
        }
      }
    }
    if (failed > 0) {
      notice.value = failed == 1
          ? 'A message could not be sent.'
          : '$failed messages could not be sent.';
    }
    await reloadMessages();
    await refreshChats();
  }

  /// Fetches and decrypts media after the message is already visible.
  Future<void> _downloadMedia(MediaAttachment attachment) async {
    final existing = _mediaDownloads[attachment.id];
    if (existing != null) {
      await existing;
      return;
    }
    final future = _downloadMediaOnce(attachment);
    _mediaDownloads[attachment.id] = future;
    try {
      await future;
    } finally {
      if (identical(_mediaDownloads[attachment.id], future)) {
        _mediaDownloads.removeWhere((id, _) => id == attachment.id);
      }
    }
  }

  Future<void> _downloadMediaOnce(MediaAttachment attachment) async {
    _setMediaProgress(attachment.id, 0);
    try {
      final existing = await mediaRepository.get(attachment.id);
      if (existing == null) {
        final ciphertext = await mediaApi.download(
          attachment.id,
          onProgress: (fraction) =>
              _setMediaProgress(attachment.id, fraction ?? 0),
        );
        final clear = await mediaCrypto.decrypt(
          ciphertext: ciphertext,
          key: attachment.key,
          nonce: attachment.nonce,
          mac: attachment.mac,
        );
        if (attachment.size != clear.length) {
          throw const RawLibException(
            code: 'DECODE_ERROR',
            message: 'Media size does not match the message',
          );
        }
        await mediaRepository.save(
          LocalMedia(
            id: attachment.id,
            kind: attachment.kind,
            mimeType: attachment.mimeType,
            size: clear.length,
            data: base64Encode(clear),
            createdAt: DateTime.now().toUtc(),
          ),
        );
      }
      if (mediaFailed.value.contains(attachment.id)) {
        mediaFailed.value = Set<String>.of(mediaFailed.value)
          ..remove(attachment.id);
      }
    } on Object {
      mediaFailed.value = <String>{...mediaFailed.value, attachment.id};
    } finally {
      _setMediaProgress(attachment.id, null);
      mediaRevision.value = mediaRevision.value + 1;
    }
  }

  void _setMediaProgress(String mediaId, double? fraction) {
    final next = Map<String, double>.of(mediaProgress.value);
    if (fraction == null) {
      next.remove(mediaId);
    } else {
      next[mediaId] = fraction.clamp(0.0, 1.0);
    }
    mediaProgress.value = next;
  }

  /// Retries attachments for messages whose media is not in SQLCipher yet.
  Future<void> _resumeMediaDownloads() async {
    final targets = <MediaAttachment>[];
    for (final message in messages.value) {
      final attachment = _attachmentFor(message);
      if (attachment == null) continue;
      if (_mediaDownloads.containsKey(attachment.id)) continue;
      if (mediaProgress.value.containsKey(attachment.id)) continue;
      if (mediaFailed.value.contains(attachment.id)) continue;
      final existing = await mediaRepository.get(attachment.id);
      if (existing == null) targets.add(attachment);
    }
    for (final attachment in targets) {
      unawaited(_downloadMedia(attachment));
    }
  }

  MediaAttachment? _attachmentFor(LocalMessage message) {
    final id = message.mediaId;
    final key = message.mediaKey;
    final nonce = message.mediaNonce;
    final mac = message.mediaMac;
    if (id == null || key == null || nonce == null || mac == null) {
      return null;
    }
    return MediaAttachment(
      id: id,
      kind: MediaKind.parse(message.mediaKind),
      mimeType: message.mediaMime ?? 'application/octet-stream',
      size: message.mediaSize ?? 0,
      key: key,
      nonce: nonce,
      mac: mac,
    );
  }

  LocalMessage? _messageWithMedia(String mediaId) {
    for (final message in messages.value) {
      if (message.mediaId == mediaId) return message;
    }
    return null;
  }

  static bool _isOffline(Object error) {
    if (error is! RawLibException) return false;
    if (error.kind == RawLibErrorKind.network ||
        error.kind == RawLibErrorKind.timeout) {
      return true;
    }
    return switch (error.code) {
      'NETWORK_ERROR' || 'TIMEOUT' || 'OFFLINE' || 'CONNECTION_FAILED' => true,
      _ => false,
    };
  }

  void _reset() {
    _chatId = null;
    _observedFingerprint = null;
    peer.value = null;
    chats.value = const <ChatSummary>[];
    messages.value = const <LocalMessage>[];
    peerTyping.value = false;
    trust.value = null;
    observedSafetyNumber.value = null;
    safetyChanged.value = false;
    error.value = null;
    loading.value = false;
    hasOlder.value = false;
    loadingOlder.value = false;
    uploadProgress.value = null;
    mediaProgress.value = const <String, double>{};
    mediaFailed.value = const <String>{};
    notice.value = null;
    _mediaDownloads.clear();
  }

  @override
  void onInit() {
    _liveSubscription = live?.signals.listen((_) {
      unawaited(syncIncoming());
    });
    _liveConnectionSubscription = live?.connected.listen((connected) {
      if (connected) {
        // A fresh connection is a good moment to retry failed attachments.
        mediaFailed.value = const <String>{};
        unawaited(syncIncoming());
      }
    }, fireImmediately: true);
    _authSubscription = auth.status.listen((status) {
      if (status == AuthStatus.signedOut) _reset();
    });
    _dataEpochSubscription = auth.localDataEpoch.listen((_) {
      _reset();
      unawaited(refreshChats());
    });
    own(chats);
    own(peer);
    own(messages);
    own(loading);
    own(error);
    own(peerTyping);
    own(trust);
    own(observedSafetyNumber);
    own(safetyChanged);
    own(hasOlder);
    own(loadingOlder);
    own(uploadProgress);
    own(mediaProgress);
    own(mediaFailed);
    own(mediaRevision);
    own(notice);
  }

  @override
  Future<void> onDispose() async {
    _authSubscription?.cancel();
    _authSubscription = null;
    _dataEpochSubscription?.cancel();
    _dataEpochSubscription = null;
    _liveConnectionSubscription?.cancel();
    _liveConnectionSubscription = null;
    await _liveSubscription?.cancel();
    _liveSubscription = null;
  }
}

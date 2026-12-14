import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:raw_lib/raw_lib.dart';

import 'package:sayin/core/security/identity_service.dart';
import 'package:sayin/core/security/secure_store.dart';
import 'package:sayin/core/storage/local_database.dart';
import 'package:sayin/features/auth/domain/auth_repository.dart';
import 'package:sayin/features/auth/presentation/auth_store.dart';
import 'package:sayin/features/chat/crypto/envelope_service.dart';
import 'package:sayin/features/chat/crypto/safety_number.dart';
import 'package:sayin/features/chat/data/raw_message_repository.dart';
import 'package:sayin/features/chat/domain/device_directory.dart';
import 'package:sayin/features/chat/domain/message_repository.dart';
import 'package:sayin/features/chat/domain/peer_trust.dart';
import 'package:sayin/features/chat/domain/relay_repository.dart';
import 'package:sayin/features/chat/presentation/chat_store.dart';
import 'package:sayin/features/contacts/domain/contact_repository.dart';
import 'package:sayin/features/media/data/media_crypto.dart';
import 'package:sayin/features/media/domain/media.dart';

class MemoryKeyStore implements IdentityKeyStore {
  final Map<String, String> values = <String, String>{};

  @override
  Future<void> clear() async => values.clear();

  @override
  Future<void> clearDatabaseKey() async => values.remove('db');

  @override
  Future<void> clearIdentity() async => values.remove('identity');

  @override
  Future<String> ensureDeviceId() async =>
      values.putIfAbsent('device', () => 'test-device');

  @override
  Future<String?> readDatabaseKey() async => values['db'];

  @override
  Future<String?> readIdentity() async => values['identity'];

  @override
  Future<void> writeDatabaseKey(String value) async => values['db'] = value;

  @override
  Future<void> writeIdentity(String value) async => values['identity'] = value;
}

class MemoryLocalDatabase implements LocalDatabase {
  MemoryDocumentStore? _store;

  @override
  Future<RawDocumentStore> open() async {
    return _store ??= await MemoryDocumentStore.open(name: 'chat-test');
  }

  @override
  Future<void> close() async {}

  @override
  Future<void> wipe() async {}
}

class FakeAuthRepository implements AuthRepository {
  @override
  String? get accessToken => 'token';

  @override
  Future<DeviceKeyBackup?> fetchKeyBackup() async => null;

  @override
  Future<Account> login({
    required String identifier,
    required String password,
  }) async => throw UnimplementedError();

  @override
  Future<void> logout() async {}

  @override
  Future<Account> register({
    required String email,
    required String username,
    required String password,
    required DeviceIdentity identity,
    required DeviceKeyBackup backup,
    String? displayName,
  }) async => throw UnimplementedError();

  @override
  Future<void> registerDevice(DeviceIdentity identity) async {}

  @override
  Future<Account?> restore() async => null;
}

class FakeMediaRepository implements MediaRepository {
  final Map<String, LocalMedia> values = <String, LocalMedia>{};

  @override
  Future<void> delete(String id) async => values.remove(id);

  @override
  Future<LocalMedia?> get(String id) async => values[id];

  @override
  Future<void> save(LocalMedia media) async => values[media.id] = media;
}

class FakeMediaGateway implements MediaGateway {
  final List<Uint8List> uploads = <Uint8List>[];
  final Map<String, Uint8List> remote = <String, Uint8List>{};
  int _next = 0;

  @override
  Future<Uint8List> download(
    String mediaId, {
    void Function(double? fraction)? onProgress,
  }) async {
    final value = remote[mediaId];
    if (value == null) throw StateError('missing media');
    onProgress?.call(1);
    return value;
  }

  @override
  Future<String> uploadAvatar({
    required Uint8List bytes,
    required String mimeType,
  }) async {
    final id = 'avatar-${_next++}';
    remote[id] = bytes;
    return id;
  }

  @override
  Future<String> uploadChatMedia({
    required Uint8List ciphertext,
    required String mimeType,
    required String recipientUserId,
    void Function(double? fraction)? onProgress,
  }) async {
    final id = 'media-${_next++}';
    uploads.add(ciphertext);
    remote[id] = ciphertext;
    onProgress?.call(1);
    return id;
  }
}

class FakeTrustRepository implements PeerTrustRepository {
  final Map<String, PeerTrust> values = <String, PeerTrust>{};

  @override
  Future<PeerTrust?> get(String peerUserId) async => values[peerUserId];

  @override
  Future<void> save(PeerTrust trust) async => values[trust.peerUserId] = trust;
}

class FakeDirectory implements DeviceDirectory {
  FakeDirectory(this.device);

  PublicDevice device;

  @override
  Future<List<PublicDevice>> devicesFor(String userId) async => <PublicDevice>[
    device,
  ];
}

class FakeRelay implements RelayRepository {
  final List<Map<String, dynamic>> sent = <Map<String, dynamic>>[];
  final List<Map<String, dynamic>> queued = <Map<String, dynamic>>[];
  final List<Map<String, dynamic>> dead = <Map<String, dynamic>>[];
  final List<RelayReceipt> receipts = <RelayReceipt>[];
  final List<String> acknowledged = <String>[];
  final List<String> acknowledgedReceipts = <String>[];
  final List<bool> typingStates = <bool>[];
  bool peerTyping = false;
  bool online = true;
  RawLibException? sendError;
  @override
  Future<void> ackReceipts(List<String> receiptIds) async {
    acknowledgedReceipts.addAll(receiptIds);
    receipts.removeWhere((receipt) => receiptIds.contains(receipt.id));
  }

  @override
  Future<List<RelayReceipt>> pendingReceipts({int limit = 50}) async =>
      List<RelayReceipt>.of(receipts);

  @override
  Future<void> sendReceipt({
    required String toUserId,
    required String envelopeId,
    required String chatId,
    required ReceiptType type,
  }) async {}

  @override
  Future<void> setTyping({
    required String toUserId,
    required bool typing,
  }) async {
    typingStates.add(typing);
  }

  @override
  Future<bool> typingStatus(String peerUserId) async => peerTyping;

  @override
  Future<void> ack(List<String> envelopeIds) async {
    acknowledged.addAll(envelopeIds);
    queued.removeWhere(
      (envelope) => envelopeIds.contains(envelope['id']?.toString()),
    );
  }

  @override
  Future<RelayBatch> pending({int limit = 100}) async => RelayBatch(
    envelopes: List<Map<String, dynamic>>.of(queued),
    dead: List<Map<String, dynamic>>.of(dead),
  );

  @override
  Future<void> send({
    required String toUserId,
    required Map<String, dynamic> envelope,
  }) async {
    final error = sendError;
    if (error != null) throw error;
    if (!online) {
      throw const RawLibException(code: 'OFFLINE', message: 'No connection');
    }
    sent.add(envelope);
  }
}

Future<ChatStore> buildStore({
  required MessageRepository repository,
  required IdentityService identityService,
  required AuthStore auth,
  required PublicDevice device,
  required FakeRelay relay,
  FakeMediaRepository? mediaRepository,
  FakeMediaGateway? mediaApi,
}) async {
  return ChatStore(
    repository: repository,
    directory: FakeDirectory(device),
    relay: relay,
    identityService: identityService,
    envelopes: EnvelopeService(),
    safetyNumbers: SafetyNumberService(),
    trustRepository: FakeTrustRepository(),
    mediaRepository: mediaRepository ?? FakeMediaRepository(),
    mediaApi: mediaApi ?? FakeMediaGateway(),
    mediaCrypto: MediaCryptoService(),
    auth: auth,
  );
}

void main() {
  late MemoryLocalDatabase database;
  late MemoryKeyStore keyStore;
  late IdentityService identityService;
  late DeviceIdentity sender;
  late DeviceIdentity recipient;
  late RawMessageRepository repository;
  late AuthStore auth;

  setUp(() async {
    database = MemoryLocalDatabase();
    keyStore = MemoryKeyStore();
    identityService = IdentityService(keyStore: keyStore);
    sender = await identityService.create(platform: 'ios', deviceId: 'sender');
    recipient = await identityService.create(
      platform: 'android',
      deviceId: 'recipient',
    );
    await identityService.save(sender);
    repository = RawMessageRepository(database: database);
    auth = AuthStore(
      repository: FakeAuthRepository(),
      identityService: identityService,
      database: database,
      deviceId: sender.deviceId,
      platform: 'ios',
    );
    auth.account.value = const Account(
      id: 'alice',
      email: 'alice@example.com',
      username: 'alice',
    );
  });

  PublicDevice recipientDevice() => PublicDevice(
    deviceId: recipient.deviceId,
    signingPublicKey: recipient.signingPublicKey,
    agreementPublicKey: recipient.agreementPublicKey,
    keyFingerprint: recipient.keyFingerprint,
  );

  test('encrypts, stores, and relays an outgoing message', () async {
    final relay = FakeRelay();
    final store = await buildStore(
      repository: repository,
      identityService: identityService,
      auth: auth,
      device: recipientDevice(),
      relay: relay,
    );
    await store.open(const Contact(id: 'bob', username: 'bob'));
    await store.send('hello from the test');

    expect(store.messages.value.single.body, 'hello from the test');
    expect(store.messages.value.single.state, MessageState.sent);
    expect(await repository.outbox(), isEmpty);
    expect(store.chats.value.single.lastBody, 'hello from the test');

    final envelope = MessageEnvelope.fromJson(relay.sent.single);
    final opened = await EnvelopeService().open(
      envelope: envelope,
      recipientUserId: 'bob',
      recipient: recipient,
      senderSigningPublicKey: sender.signingPublicKey,
    );
    expect(opened.body, 'hello from the test');
  });

  test('opens, stores, and acknowledges an incoming envelope', () async {
    final relay = FakeRelay();
    final store = await buildStore(
      repository: repository,
      identityService: identityService,
      auth: auth,
      device: recipientDevice(),
      relay: relay,
    );
    await store.open(const Contact(id: 'bob', username: 'bob'));

    final incoming = await EnvelopeService().seal(
      sender: recipient,
      senderUserId: 'bob',
      recipients: <RecipientDevice>[
        RecipientDevice(
          userId: 'alice',
          deviceId: sender.deviceId,
          agreementPublicKey: sender.agreementPublicKey,
          keyFingerprint: sender.keyFingerprint,
        ),
      ],
      plaintext: 'hello alice',
      id: 'incoming-1',
      sentAt: DateTime.utc(2026, 1, 2),
    );
    relay.queued.add(incoming.toJson());

    await store.syncIncoming();

    expect(store.messages.value.single.body, 'hello alice');
    expect(store.messages.value.single.direction, MessageDirection.incoming);
    expect(store.messages.value.single.state, MessageState.read);
    expect(relay.acknowledged, <String>['incoming-1']);
    expect(relay.queued, isEmpty);
  });

  test(
    'acknowledges quarantined envelopes and still opens live ones',
    () async {
      final relay = FakeRelay();
      final store = await buildStore(
        repository: repository,
        identityService: identityService,
        auth: auth,
        device: recipientDevice(),
        relay: relay,
      );
      await store.open(const Contact(id: 'bob', username: 'bob'));

      final incoming = await EnvelopeService().seal(
        sender: recipient,
        senderUserId: 'bob',
        recipients: <RecipientDevice>[
          RecipientDevice(
            userId: 'alice',
            deviceId: sender.deviceId,
            agreementPublicKey: sender.agreementPublicKey,
            keyFingerprint: sender.keyFingerprint,
          ),
        ],
        plaintext: 'still delivered',
        id: 'incoming-2',
        sentAt: DateTime.utc(2026, 1, 3),
      );
      relay.dead.add(<String, dynamic>{'id': 'poison-1'});
      relay.queued.add(incoming.toJson());

      await store.syncIncoming();

      expect(store.messages.value.single.body, 'still delivered');
      expect(
        relay.acknowledged,
        containsAll(<String>['poison-1', 'incoming-2']),
      );
    },
  );

  test('applies read receipts and syncs typing state', () async {
    final relay = FakeRelay();
    final store = await buildStore(
      repository: repository,
      identityService: identityService,
      auth: auth,
      device: recipientDevice(),
      relay: relay,
    );
    await store.open(const Contact(id: 'bob', username: 'bob'));
    await store.send('receipt me');
    final sent = store.messages.value.single;
    expect(sent.state, MessageState.sent);

    relay.receipts.add(
      RelayReceipt(
        id: 'receipt-1',
        envelopeId: sent.id,
        chatId: sent.chatId,
        fromUserId: 'bob',
        toUserId: 'alice',
        type: ReceiptType.read,
        at: DateTime.utc(2026, 1, 2),
      ),
    );
    await store.syncReceipts();
    expect(store.messages.value.single.state, MessageState.read);
    expect(relay.acknowledgedReceipts, <String>['receipt-1']);

    relay.peerTyping = true;
    await store.refreshTyping();
    expect(store.peerTyping.value, isTrue);

    await store.setTyping(true);
    await store.setTyping(false);
    expect(relay.typingStates, <bool>[true, false]);
  });

  test(
    'blocks sending after a key change until the contact is verified',
    () async {
      final relay = FakeRelay();
      final trustRepository = FakeTrustRepository();
      final directory = FakeDirectory(recipientDevice());
      final store = ChatStore(
        repository: repository,
        directory: directory,
        relay: relay,
        identityService: identityService,
        envelopes: EnvelopeService(),
        safetyNumbers: SafetyNumberService(),
        trustRepository: trustRepository,
        mediaRepository: FakeMediaRepository(),
        mediaApi: FakeMediaGateway(),
        mediaCrypto: MediaCryptoService(),
        auth: auth,
      );
      await store.open(const Contact(id: 'bob', username: 'bob'));
      final originalNumber = store.observedSafetyNumber.value;
      expect(trustRepository.values['bob']?.fingerprint, isNotNull);

      final rotated = await identityService.create(
        platform: 'android',
        deviceId: 'recipient-v2',
      );
      directory.device = PublicDevice(
        deviceId: rotated.deviceId,
        signingPublicKey: rotated.signingPublicKey,
        agreementPublicKey: rotated.agreementPublicKey,
        keyFingerprint: rotated.keyFingerprint,
      );

      await expectLater(
        store.send('after rotation'),
        throwsA(
          isA<RawLibException>().having(
            (error) => error.code,
            'code',
            'CONFLICT',
          ),
        ),
      );
      expect(store.safetyChanged.value, isTrue);
      expect(store.observedSafetyNumber.value, isNot(originalNumber));

      await store.verifySafety();
      expect(store.safetyChanged.value, isFalse);
      await store.send('verified');
      expect(relay.sent, hasLength(1));
    },
  );

  test('encrypts and stores an outgoing photo', () async {
    final relay = FakeRelay();
    final mediaRepository = FakeMediaRepository();
    final mediaApi = FakeMediaGateway();
    final store = await buildStore(
      repository: repository,
      identityService: identityService,
      auth: auth,
      device: recipientDevice(),
      relay: relay,
      mediaRepository: mediaRepository,
      mediaApi: mediaApi,
    );
    await store.open(const Contact(id: 'bob', username: 'bob'));
    final original = Uint8List.fromList(<int>[1, 2, 3, 4, 5]);
    await store.sendMedia(bytes: original, mimeType: 'image/png');

    final message = store.messages.value.single;
    expect(message.mediaId, 'media-0');
    expect(message.mediaMime, 'image/png');
    expect(message.mediaSize, original.length);
    expect(mediaApi.uploads, hasLength(1));
    expect(mediaRepository.values['media-0']?.bytes, original);
    expect(relay.sent, hasLength(1));

    final envelope = MessageEnvelope.fromJson(relay.sent.single);
    final opened = await EnvelopeService().openPayload(
      envelope: envelope,
      recipientUserId: 'bob',
      recipient: recipient,
      senderSigningPublicKey: sender.signingPublicKey,
    );
    expect(opened.type, 'media');
  });

  test('downloads, decrypts, and stores incoming media', () async {
    final relay = FakeRelay();
    final mediaRepository = FakeMediaRepository();
    final mediaApi = FakeMediaGateway();
    final crypto = MediaCryptoService();
    final store = await buildStore(
      repository: repository,
      identityService: identityService,
      auth: auth,
      device: recipientDevice(),
      relay: relay,
      mediaRepository: mediaRepository,
      mediaApi: mediaApi,
    );
    await store.open(const Contact(id: 'bob', username: 'bob'));

    final original = Uint8List.fromList(<int>[9, 8, 7, 6]);
    final encrypted = await crypto.encrypt(original);
    mediaApi.remote['incoming-media'] = encrypted.ciphertext;
    final attachment = MediaAttachment(
      id: 'incoming-media',
      kind: MediaKind.image,
      mimeType: 'image/jpeg',
      size: original.length,
      key: encrypted.key,
      nonce: encrypted.nonce,
      mac: encrypted.mac,
    );
    final incoming = await EnvelopeService().sealPayload(
      sender: recipient,
      senderUserId: 'bob',
      recipients: <RecipientDevice>[
        RecipientDevice(
          userId: 'alice',
          deviceId: sender.deviceId,
          agreementPublicKey: sender.agreementPublicKey,
          keyFingerprint: sender.keyFingerprint,
        ),
      ],
      payload: <String, dynamic>{
        'type': 'media',
        'body': 'look',
        'media': attachment.toJson(),
      },
      id: 'incoming-media-message',
      sentAt: DateTime.utc(2026, 1, 3),
    );
    relay.queued.add(incoming.toJson());

    await store.syncIncoming();
    // Media is fetched in the background after the message is stored; await
    // the in-flight download before asserting on the decrypted bytes.
    await store.retryMedia('incoming-media');

    final message = store.messages.value.single;
    expect(message.mediaId, 'incoming-media');
    expect(message.body, 'look');
    expect(mediaRepository.values['incoming-media']?.bytes, original);
    expect(relay.acknowledged, <String>['incoming-media-message']);
  });

  test('keeps a notes-to-self message local without the relay', () async {
    final relay = FakeRelay();
    final store = await buildStore(
      repository: repository,
      identityService: identityService,
      auth: auth,
      device: recipientDevice(),
      relay: relay,
    );
    await store.open(const Contact(id: 'alice', username: 'alice'));
    await store.send('remember this');
    expect(store.messages.value.single.body, 'remember this');
    expect(store.messages.value.single.state, MessageState.sent);
    expect(relay.sent, isEmpty);
    expect(await repository.outbox(), isEmpty);
  });

  test('keeps an offline message pending and flushes the outbox', () async {
    final relay = FakeRelay()..online = false;
    final store = await buildStore(
      repository: repository,
      identityService: identityService,
      auth: auth,
      device: recipientDevice(),
      relay: relay,
    );
    await store.open(const Contact(id: 'bob', username: 'bob'));
    await store.send('offline');

    expect(store.notice.value, contains('Queued'));
    expect(store.messages.value.single.state, MessageState.pending);
    expect(
      (await repository.outbox()).single.id,
      store.messages.value.single.id,
    );

    relay.online = true;
    await store.flushOutbox();
    expect(store.messages.value.single.state, MessageState.sent);
    expect(await repository.outbox(), isEmpty);
    expect(relay.sent, hasLength(1));
  });

  test('stops retrying an outbox entry after the attempt limit', () async {
    final relay = FakeRelay()
      ..sendError = const RawLibException(
        code: 'FORBIDDEN',
        message: 'This contact is unavailable',
      );
    final store = await buildStore(
      repository: repository,
      identityService: identityService,
      auth: auth,
      device: recipientDevice(),
      relay: relay,
    );
    await store.open(const Contact(id: 'bob', username: 'bob'));
    await expectLater(
      store.send('never sends'),
      throwsA(isA<RawLibException>()),
    );

    for (var attempt = 0; attempt < ChatStore.maxOutboxAttempts; attempt++) {
      await store.flushOutbox();
    }

    expect(store.messages.value.single.state, MessageState.failed);
    expect(await repository.outbox(), isEmpty);
    expect(store.notice.value, isNotNull);
  });

  test('pages older history without dropping loaded messages', () async {
    final store = await buildStore(
      repository: repository,
      identityService: identityService,
      auth: auth,
      device: recipientDevice(),
      relay: FakeRelay(),
    );
    await store.open(const Contact(id: 'bob', username: 'bob'));
    final chatId = store.chatId!;
    final base = DateTime.utc(2026, 1, 1, 12);
    for (var index = 0; index < 1201; index++) {
      await repository.saveMessage(
        LocalMessage(
          id: 'm$index',
          chatId: chatId,
          peerUserId: 'bob',
          senderUserId: 'alice',
          body: 'body $index',
          sentAt: base.add(Duration(seconds: index)),
          direction: MessageDirection.outgoing,
          state: MessageState.sent,
        ),
      );
    }

    await store.reloadMessages();
    expect(store.messages.value, hasLength(1000));
    expect(store.hasOlder.value, isTrue);

    await store.loadOlder();
    expect(store.messages.value, hasLength(1201));
    expect(store.messages.value.first.id, 'm0');
    expect(store.messages.value.last.id, 'm1200');
    expect(store.hasOlder.value, isFalse);
  });

  test('retries an incoming media download that failed', () async {
    final mediaRepository = FakeMediaRepository();
    final mediaApi = FakeMediaGateway();
    final crypto = MediaCryptoService();
    final relay = FakeRelay();

    final original = Uint8List.fromList(<int>[4, 3, 2, 1]);
    final encrypted = await crypto.encrypt(original);
    final attachment = MediaAttachment(
      id: 'retry-media',
      kind: MediaKind.image,
      mimeType: 'image/jpeg',
      size: original.length,
      key: encrypted.key,
      nonce: encrypted.nonce,
      mac: encrypted.mac,
    );
    final incoming = await EnvelopeService().sealPayload(
      sender: recipient,
      senderUserId: 'bob',
      recipients: <RecipientDevice>[
        RecipientDevice(
          userId: 'alice',
          deviceId: sender.deviceId,
          agreementPublicKey: sender.agreementPublicKey,
          keyFingerprint: sender.keyFingerprint,
        ),
      ],
      payload: <String, dynamic>{
        'type': 'media',
        'body': '',
        'media': attachment.toJson(),
      },
      id: 'retry-media-message',
      sentAt: DateTime.utc(2026, 1, 4),
    );
    relay.queued.add(incoming.toJson());

    final store = await buildStore(
      repository: repository,
      identityService: identityService,
      auth: auth,
      device: recipientDevice(),
      relay: relay,
      mediaRepository: mediaRepository,
      mediaApi: mediaApi,
    );
    await store.open(const Contact(id: 'bob', username: 'bob'));
    await store.syncIncoming();
    // The message is stored even though its blob is not available yet.
    await store.retryMedia('retry-media');
    expect(store.messages.value.single.mediaId, 'retry-media');
    expect(mediaRepository.values, isEmpty);
    expect(store.mediaFailed.value, contains('retry-media'));

    mediaApi.remote['retry-media'] = encrypted.ciphertext;
    await store.retryMedia('retry-media');
    expect(mediaRepository.values['retry-media']?.bytes, original);
    expect(store.mediaFailed.value, isNot(contains('retry-media')));
  });
}

import 'package:raw_lib/raw_lib.dart';

import 'package:sayin/core/live/live_gateway.dart';
import 'package:sayin/core/security/identity_service.dart';
import 'package:sayin/core/security/secure_store.dart';
import 'package:sayin/core/storage/local_database.dart';
import 'package:sayin/features/auth/data/raw_auth_repository.dart';
import 'package:sayin/features/auth/domain/auth_repository.dart';
import 'package:sayin/features/auth/presentation/auth_store.dart';
import 'package:sayin/features/chat/crypto/envelope_service.dart';
import 'package:sayin/features/chat/crypto/safety_number.dart';
import 'package:sayin/features/chat/data/raw_device_directory.dart';
import 'package:sayin/features/chat/data/raw_message_repository.dart';
import 'package:sayin/features/chat/data/raw_peer_trust_repository.dart';
import 'package:sayin/features/chat/data/raw_relay_repository.dart';
import 'package:sayin/features/chat/domain/device_directory.dart';
import 'package:sayin/features/chat/domain/message_repository.dart';
import 'package:sayin/features/chat/domain/peer_trust.dart';
import 'package:sayin/features/chat/domain/relay_repository.dart';
import 'package:sayin/features/chat/presentation/chat_store.dart';
import 'package:sayin/features/chat/ratchet/ratchet_service.dart';
import 'package:sayin/features/chat/ratchet/raw_ratchet_repository.dart';
import 'package:sayin/features/contacts/data/raw_contact_repository.dart';
import 'package:sayin/features/contacts/domain/contact_repository.dart';
import 'package:sayin/features/contacts/presentation/contacts_store.dart';
import 'package:sayin/features/health/data/rawly_system_repository.dart';
import 'package:sayin/features/health/domain/system_repository.dart';
import 'package:sayin/features/health/presentation/home_store.dart';
import 'package:sayin/features/media/data/media_api.dart';
import 'package:sayin/features/media/data/media_crypto.dart';
import 'package:sayin/features/media/data/raw_media_repository.dart';
import 'package:sayin/features/media/domain/media.dart';
import 'package:sayin/features/profile/data/raw_profile_repository.dart';
import 'package:sayin/features/profile/domain/profile_repository.dart';

/// Builds the root dependency graph.
///
/// Features depend on domain interfaces; raw_lib lives only in the data layer.
RawScope createAppScope({
  required String deviceId,
  required String platform,
  IdentityKeyStore? keyStore,
}) {
  final secureKeys = keyStore ?? SecureKeyStore();
  final database = SqliteLocalDatabase(keyStore: secureKeys);
  final identity = IdentityService(keyStore: secureKeys);
  final authRepository = RawAuthRepository(deviceId: deviceId);
  final live = LiveGateway(
    accessToken: () async => authRepository.accessToken,
    userId: () => authRepository.userId,
  );
  final contactRepository = RawContactRepository(client: authRepository.client);
  final messageRepository = RawMessageRepository(database: database);
  final deviceDirectory = RawDeviceDirectory(client: authRepository.client);
  final relayRepository = RawRelayRepository(client: authRepository.client);
  final trustRepository = RawPeerTrustRepository(database: database);
  final mediaRepository = RawMediaRepository(database: database);
  final mediaApi = MediaApi(client: authRepository.client);
  final mediaCrypto = MediaCryptoService();
  final profileRepository = RawProfileRepository(client: authRepository.client);
  final ratchet = RatchetService(
    repository: RawRatchetRepository(database: database),
  );
  final envelopes = EnvelopeService(ratchet: ratchet);
  final safetyNumbers = SafetyNumberService();

  return RawScope.root()
    ..put<IdentityKeyStore>(secureKeys, dispose: false)
    ..put<IdentityService>(identity, dispose: false)
    ..put<LocalDatabase>(database, dispose: false)
    ..put<AuthRepository>(authRepository, dispose: false)
    ..put<LiveGateway>(live, dispose: false)
    ..put<ContactRepository>(contactRepository, dispose: false)
    ..put<MessageRepository>(messageRepository, dispose: false)
    ..put<DeviceDirectory>(deviceDirectory, dispose: false)
    ..put<RelayRepository>(relayRepository, dispose: false)
    ..put<EnvelopeService>(envelopes, dispose: false)
    ..put<PeerTrustRepository>(trustRepository, dispose: false)
    ..put<SafetyNumberService>(safetyNumbers, dispose: false)
    ..put<MediaRepository>(mediaRepository, dispose: false)
    ..put<MediaGateway>(mediaApi, dispose: false)
    ..put<MediaCryptoService>(mediaCrypto, dispose: false)
    ..put<ProfileRepository>(profileRepository, dispose: false)
    ..putLazy<AuthStore>(
      (scope) => AuthStore(
        repository: scope.read<AuthRepository>(),
        identityService: scope.read<IdentityService>(),
        keyStore: scope.read<IdentityKeyStore>(),
        database: scope.read<LocalDatabase>(),
        deviceId: deviceId,
        platform: platform,
        live: live,
      ),
    )
    ..putLazy<ContactsStore>(
      (scope) => ContactsStore(
        repository: scope.read<ContactRepository>(),
        live: scope.read<LiveGateway>(),
      ),
    )
    ..putLazy<ChatStore>(
      (scope) => ChatStore(
        repository: scope.read<MessageRepository>(),
        directory: scope.read<DeviceDirectory>(),
        relay: scope.read<RelayRepository>(),
        identityService: scope.read<IdentityService>(),
        envelopes: scope.read<EnvelopeService>(),
        safetyNumbers: scope.read<SafetyNumberService>(),
        trustRepository: scope.read<PeerTrustRepository>(),
        mediaRepository: scope.read<MediaRepository>(),
        mediaApi: scope.read<MediaGateway>(),
        mediaCrypto: scope.read<MediaCryptoService>(),
        live: scope.read<LiveGateway>(),
        auth: scope.read<AuthStore>(),
      ),
    )
    ..putLazy<SystemRepository>((_) => RawlySystemRepository(), dispose: false)
    ..putLazy<HomeStore>((scope) => HomeStore(scope.read<SystemRepository>()));
}

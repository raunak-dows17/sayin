import 'package:raw_lib/raw_lib.dart';

import 'package:sayin/core/security/identity_service.dart';
import 'package:sayin/core/security/secure_store.dart';
import 'package:sayin/core/storage/local_database.dart';
import 'package:sayin/features/auth/data/raw_auth_repository.dart';
import 'package:sayin/features/auth/domain/auth_repository.dart';
import 'package:sayin/features/auth/presentation/auth_store.dart';
import 'package:sayin/features/health/data/rawly_system_repository.dart';
import 'package:sayin/features/health/domain/system_repository.dart';
import 'package:sayin/features/health/presentation/home_store.dart';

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

  return RawScope.root()
    ..put<IdentityKeyStore>(secureKeys, dispose: false)
    ..put<IdentityService>(identity, dispose: false)
    ..put<LocalDatabase>(database, dispose: false)
    ..put<AuthRepository>(RawAuthRepository(deviceId: deviceId), dispose: false)
    ..putLazy<AuthStore>(
      (scope) => AuthStore(
        repository: scope.read<AuthRepository>(),
        identityService: scope.read<IdentityService>(),
        keyStore: scope.read<IdentityKeyStore>(),
        database: scope.read<LocalDatabase>(),
        deviceId: deviceId,
        platform: platform,
      ),
    )
    ..putLazy<SystemRepository>((_) => RawlySystemRepository(), dispose: false)
    ..putLazy<HomeStore>((scope) => HomeStore(scope.read<SystemRepository>()));
}

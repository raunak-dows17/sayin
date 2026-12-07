import 'package:flutter_test/flutter_test.dart';
import 'package:raw_lib/raw_lib.dart';
import 'package:sayin/core/security/identity_service.dart';
import 'package:sayin/core/security/secure_store.dart';
import 'package:sayin/core/storage/local_database.dart';
import 'package:sayin/features/auth/domain/auth_repository.dart';
import 'package:sayin/features/auth/presentation/auth_store.dart';

class FakeAuthRepository implements AuthRepository {
  Account? account;
  DeviceKeyBackup? backup;
  DeviceIdentity? registeredIdentity;
  DeviceIdentity? deviceRegistration;
  bool loggedOut = false;

  @override
  String? get accessToken => 'test-token';

  @override
  Future<Account?> restore() async => account;

  @override
  Future<Account> login({
    required String identifier,
    required String password,
  }) async {
    return account!;
  }

  @override
  Future<Account> register({
    required String email,
    required String username,
    required String password,
    required DeviceIdentity identity,
    required DeviceKeyBackup backup,
    String? displayName,
  }) async {
    registeredIdentity = identity;
    this.backup = backup;
    account = Account(
      id: 'user-1',
      email: email,
      username: username,
      displayName: displayName,
    );
    return account!;
  }

  @override
  Future<void> logout() async => loggedOut = true;

  @override
  Future<DeviceKeyBackup?> fetchKeyBackup() async => backup;

  @override
  Future<void> registerDevice(DeviceIdentity identity) async {
    deviceRegistration = identity;
  }
}

class MemoryLocalDatabase implements LocalDatabase {
  bool wiped = false;

  @override
  Future<RawDocumentStore> open() => MemoryDocumentStore.open();

  @override
  Future<void> close() async {}

  @override
  Future<void> wipe() async => wiped = true;
}

class MemoryIdentityKeyStore implements IdentityKeyStore {
  final Map<String, String> values = <String, String>{};

  @override
  Future<void> clear() async => values.clear();

  @override
  Future<String> ensureDeviceId() async =>
      values.putIfAbsent('device', () => 'device-test-0001');

  @override
  Future<String?> readDatabaseKey() async => values['db'];

  @override
  Future<String?> readIdentity() async => values['identity'];

  @override
  Future<void> writeDatabaseKey(String value) async => values['db'] = value;

  @override
  Future<void> writeIdentity(String value) async => values['identity'] = value;
}

AuthStore buildStore({
  required FakeAuthRepository repository,
  required MemoryIdentityKeyStore keyStore,
  required MemoryLocalDatabase database,
}) {
  final store = AuthStore(
    repository: repository,
    identityService: IdentityService(keyStore: keyStore),
    keyStore: keyStore,
    database: database,
    deviceId: 'device-test-0001',
    platform: 'ios',
  );
  final scope = RawScope.test(setup: (scope) => scope.put<AuthStore>(store));
  expect(scope.read<AuthStore>(), same(store));
  return store;
}

void main() {
  test('registers keys and opens the encrypted database', () async {
    final repository = FakeAuthRepository();
    final keyStore = MemoryIdentityKeyStore();
    final database = MemoryLocalDatabase();
    final store = buildStore(
      repository: repository,
      keyStore: keyStore,
      database: database,
    );

    final account = await store.registerAccount(
      email: 'ada@example.com',
      username: 'ada',
      password: 'correct horse battery',
      displayName: 'Ada',
    );

    expect(account.username, 'ada');
    expect(repository.registeredIdentity, isNotNull);
    expect(repository.registeredIdentity!.deviceId, 'device-test-0001');
    expect(repository.backup, isNotNull);
    expect(repository.deviceRegistration, isNotNull);
    expect(keyStore.values['identity'], isNotNull);
    expect(store.status.value, AuthStatus.authenticated);
    expect(store.databaseReady.value, isTrue);
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('restores an identity from the server backup on a new device', () async {
    final repository = FakeAuthRepository();
    final keyStore = MemoryIdentityKeyStore();
    final database = MemoryLocalDatabase();
    final source = IdentityService(keyStore: MemoryIdentityKeyStore());
    final identity = await source.create(platform: 'ios');
    repository
      ..account = const Account(
        id: 'user-1',
        email: 'ada@example.com',
        username: 'ada',
      )
      ..backup = await source.seal(
        identity: identity,
        password: 'correct horse battery',
      );

    final store = buildStore(
      repository: repository,
      keyStore: keyStore,
      database: database,
    );
    await store.loginWithPassword(
      identifier: 'ada@example.com',
      password: 'correct horse battery',
    );

    final restored = await IdentityService(keyStore: keyStore).load();
    expect(restored, isNotNull);
    expect(restored!.signingPublicKey, identity.signingPublicKey);
    expect(restored.deviceId, 'device-test-0001');
    expect(store.status.value, AuthStatus.authenticated);
    expect(store.databaseReady.value, isTrue);
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('sign out wipes local keys and history', () async {
    final repository = FakeAuthRepository()
      ..account = const Account(
        id: 'user-1',
        email: 'ada@example.com',
        username: 'ada',
      );
    final keyStore = MemoryIdentityKeyStore();
    final database = MemoryLocalDatabase();
    final store = buildStore(
      repository: repository,
      keyStore: keyStore,
      database: database,
    );
    final identity = await IdentityService(keyStore: keyStore)
        .create(platform: 'ios', deviceId: 'device-test-0001');
    await keyStore.writeIdentity('{}');
    expect(identity.deviceId, 'device-test-0001');

    await store.signOut();

    expect(repository.loggedOut, isTrue);
    expect(database.wiped, isTrue);
    expect(keyStore.values, isEmpty);
    expect(store.status.value, AuthStatus.signedOut);
  });
}

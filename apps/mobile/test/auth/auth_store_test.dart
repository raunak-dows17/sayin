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
  int fetchKeyBackupCalls = 0;
  String registerAccountId = 'user-1';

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
      id: registerAccountId,
      email: email,
      username: username,
      displayName: displayName,
    );
    return account!;
  }

  @override
  Future<void> logout() async => loggedOut = true;

  @override
  Future<DeviceKeyBackup?> fetchKeyBackup() async {
    fetchKeyBackupCalls++;
    return backup;
  }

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
  Future<void> clearDatabaseKey() async => values.remove('db');

  @override
  Future<void> clearIdentity() async => values.remove('identity');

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
    expect(restored.userId, 'user-1');
    expect(store.status.value, AuthStatus.authenticated);
    expect(store.databaseReady.value, isTrue);
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('reuses the stored identity for the same account', () async {
    final repository = FakeAuthRepository()
      ..account = const Account(
        id: 'user-1',
        email: 'ada@example.com',
        username: 'ada',
      );
    final keyStore = MemoryIdentityKeyStore();
    final database = MemoryLocalDatabase();
    final service = IdentityService(keyStore: keyStore);
    final identity = await service.create(
      platform: 'ios',
      deviceId: 'device-test-0001',
      userId: 'user-1',
    );
    await service.save(identity);
    final store = buildStore(
      repository: repository,
      keyStore: keyStore,
      database: database,
    );

    await store.loginWithPassword(
      identifier: 'ada@example.com',
      password: 'correct horse battery',
    );

    final loaded = await service.load();
    expect(loaded!.signingPublicKey, identity.signingPublicKey);
    expect(repository.fetchKeyBackupCalls, 0);
    expect(database.wiped, isFalse);
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('wipes local state when a different account signs in', () async {
    final keyStore = MemoryIdentityKeyStore();
    final service = IdentityService(keyStore: keyStore);
    final oldIdentity = await service.create(
      platform: 'ios',
      deviceId: 'device-test-0001',
      userId: 'user-1',
    );
    await service.save(oldIdentity);

    final source = IdentityService(keyStore: MemoryIdentityKeyStore());
    final newIdentity = await source.create(
      platform: 'ios',
      deviceId: 'device-test-0001',
      userId: 'user-2',
    );
    final repository = FakeAuthRepository()
      ..account = const Account(
        id: 'user-2',
        email: 'grace@example.com',
        username: 'grace',
      )
      ..backup = await source.seal(
        identity: newIdentity,
        password: 'correct horse battery',
      );
    final database = MemoryLocalDatabase();
    final store = buildStore(
      repository: repository,
      keyStore: keyStore,
      database: database,
    );

    await store.loginWithPassword(
      identifier: 'grace@example.com',
      password: 'correct horse battery',
    );

    final loaded = await service.load();
    expect(database.wiped, isTrue);
    expect(repository.fetchKeyBackupCalls, 1);
    expect(loaded!.userId, 'user-2');
    expect(loaded.signingPublicKey, newIdentity.signingPublicKey);
    expect(store.localDataEpoch.value, 1);
    expect(store.status.value, AuthStatus.authenticated);
  }, timeout: const Timeout(Duration(minutes: 2)));

  test(
    'initialize signs out when the session does not match the identity',
    () async {
      final keyStore = MemoryIdentityKeyStore();
      final service = IdentityService(keyStore: keyStore);
      await service.save(
        await service.create(
          platform: 'ios',
          deviceId: 'device-test-0001',
          userId: 'user-1',
        ),
      );
      final repository = FakeAuthRepository()
        ..account = const Account(
          id: 'user-2',
          email: 'grace@example.com',
          username: 'grace',
        );
      final database = MemoryLocalDatabase();
      final store = buildStore(
        repository: repository,
        keyStore: keyStore,
        database: database,
      );

      await store.initialize();

      expect(database.wiped, isTrue);
      expect(repository.loggedOut, isTrue);
      expect(store.status.value, AuthStatus.signedOut);
      expect(store.account.value, isNull);
      expect(await service.load(), isNull);
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test('adopts a legacy identity without wiping one time', () async {
    final keyStore = MemoryIdentityKeyStore();
    final service = IdentityService(keyStore: keyStore);
    await service.save(
      await service.create(platform: 'ios', deviceId: 'device-test-0001'),
    );
    final repository = FakeAuthRepository()
      ..account = const Account(
        id: 'user-1',
        email: 'ada@example.com',
        username: 'ada',
      );
    final database = MemoryLocalDatabase();
    final store = buildStore(
      repository: repository,
      keyStore: keyStore,
      database: database,
    );

    await store.initialize();

    expect(database.wiped, isFalse);
    expect(store.status.value, AuthStatus.authenticated);
    expect((await service.load())!.userId, 'user-1');
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('registering a second account wipes the first account data', () async {
    final keyStore = MemoryIdentityKeyStore();
    final service = IdentityService(keyStore: keyStore);
    await service.save(
      await service.create(
        platform: 'ios',
        deviceId: 'device-test-0001',
        userId: 'user-1',
      ),
    );
    final repository = FakeAuthRepository()..registerAccountId = 'user-2';
    final database = MemoryLocalDatabase();
    final store = buildStore(
      repository: repository,
      keyStore: keyStore,
      database: database,
    );

    await store.registerAccount(
      email: 'grace@example.com',
      username: 'grace',
      password: 'correct horse battery',
    );

    final loaded = await service.load();
    expect(database.wiped, isTrue);
    expect(loaded!.userId, 'user-2');
    expect(store.status.value, AuthStatus.authenticated);
  }, timeout: const Timeout(Duration(minutes: 2)));
}

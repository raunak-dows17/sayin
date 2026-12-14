// The constructor mirrors the dependency names for readability.
// ignore_for_file: prefer_initializing_formals

import 'dart:async';

import 'package:raw_lib/raw_lib.dart';

import 'package:sayin/core/live/live_gateway.dart';
import 'package:sayin/core/security/chat_lock_service.dart';
import 'package:sayin/core/security/identity_service.dart';
import 'package:sayin/core/storage/local_database.dart';
import 'package:sayin/features/auth/domain/auth_repository.dart';
import 'package:sayin/features/profile/domain/profile_repository.dart';

enum AuthStatus { unknown, signedOut, authenticating, authenticated, failed }

/// Orchestrates auth, identity ownership, and the local database.
class AuthStore extends RawStore {
  AuthStore({
    required AuthRepository repository,
    required IdentityService identityService,
    required LocalDatabase database,
    required String deviceId,
    required String platform,
    this.live,
    this.profileRepository,
    this.chatLock,
  }) : _repository = repository,
       _identityService = identityService,
       _database = database,
       _deviceId = deviceId,
       _platform = platform;

  final AuthRepository _repository;
  final IdentityService _identityService;
  final LocalDatabase _database;
  final String _deviceId;
  final String _platform;
  final LiveGateway? live;
  final ProfileRepository? profileRepository;
  final ChatLockService? chatLock;

  final RawValue<AuthStatus> status = RawValue<AuthStatus>(
    AuthStatus.unknown,
    debugName: 'authStatus',
  );
  final RawValue<Account?> account = RawValue<Account?>(
    null,
    debugName: 'authAccount',
  );
  final RawValue<bool> databaseReady = RawValue<bool>(
    false,
    debugName: 'databaseReady',
  );

  /// Bumped whenever the local database is wiped because a different account
  /// signed in. Feature stores listen to drop their in-memory snapshots.
  final RawValue<int> localDataEpoch = RawValue<int>(
    0,
    debugName: 'localDataEpoch',
  );

  late final RawCommand<Account> login = RawCommand<Account>(
    mode: RawCommandMode.droppable,
    debugName: 'authLogin',
  );
  late final RawCommand<Account> register = RawCommand<Account>(
    mode: RawCommandMode.droppable,
    debugName: 'authRegister',
  );

  bool get isAuthenticated => status.value == AuthStatus.authenticated;

  String? get userId => account.value?.id;

  Future<void> initialize() async {
    try {
      final restored = await _repository.restore();
      if (restored == null) {
        status.value = AuthStatus.signedOut;
        return;
      }
      var identity = await _identityService.load();
      if (identity == null) {
        await _repository.logout();
        status.value = AuthStatus.signedOut;
        return;
      }
      if (identity.userId != null && identity.userId != restored.id) {
        // The stored session belongs to a different account than the local
        // identity. There is no password here to reopen that account's backup,
        // so drop stale local data and require a fresh login.
        await _wipeLocalState();
        await _repository.logout();
        status.value = AuthStatus.signedOut;
        return;
      }
      if (identity.userId == null) {
        // One-time migration for installs created before account binding.
        identity = identity.copyWith(userId: restored.id);
        await _identityService.save(identity);
      }
      await _activate(restored, identity: identity);
    } on Object catch (_) {
      status.value = AuthStatus.signedOut;
    }
  }

  Future<Account> loginWithPassword({
    required String identifier,
    required String password,
  }) async {
    final result = await login.runWith((_) async {
      status.value = AuthStatus.authenticating;
      final next = await _repository.login(
        identifier: identifier,
        password: password,
      );
      final identity = await _resolveIdentity(next: next, password: password);
      await _activate(next, identity: identity);
      return next;
    });
    if (result.hasError) {
      status.value = AuthStatus.failed;
      final error = result.errorOrNull;
      if (error is Exception) throw error;
      throw StateError('Login failed');
    }
    final value = result.dataOrNull;
    if (value == null) throw StateError('Login returned no account');
    return value;
  }

  Future<Account> registerAccount({
    required String email,
    required String username,
    required String password,
    String? displayName,
  }) async {
    final result = await register.runWith((_) async {
      status.value = AuthStatus.authenticating;
      final existing = await _identityService.load();
      final identity = await _identityService.create(
        platform: _platform,
        deviceId: _deviceId,
      );
      final backup = await _identityService.seal(
        identity: identity,
        password: password,
      );
      final next = await _repository.register(
        email: email,
        username: username,
        password: password,
        displayName: displayName,
        identity: identity,
        backup: backup,
      );
      if (existing != null) {
        // Registering a new account must never inherit another account's
        // local history, even a legacy unbound identity.
        await _wipeLocalState();
      }
      final bound = identity.copyWith(userId: next.id);
      await _identityService.save(bound);
      await _activate(next, identity: bound);
      return next;
    });
    if (result.hasError) {
      status.value = AuthStatus.failed;
      final error = result.errorOrNull;
      if (error is Exception) throw error;
      throw StateError('Registration failed');
    }
    final value = result.dataOrNull;
    if (value == null) throw StateError('Registration returned no account');
    return value;
  }

  /// Returns the identity that belongs to [next], restoring its encrypted
  /// backup or wiping local state left by a different account.
  Future<DeviceIdentity> _resolveIdentity({
    required Account next,
    required String password,
  }) async {
    var identity = await _identityService.load();
    if (identity != null && identity.userId == null) {
      // Legacy install: only one account could exist before account binding.
      identity = identity.copyWith(userId: next.id);
      await _identityService.save(identity);
    }
    if (identity != null && identity.userId == next.id) return identity;

    // Open the backup before wiping so a failed fetch keeps the old data.
    final backup = await _repository.fetchKeyBackup();
    if (backup == null) {
      throw const RawLibException(
        code: 'NOT_FOUND',
        message: 'No encrypted key backup exists for this account',
      );
    }
    final restored = await _identityService.open(
      backup: backup,
      password: password,
      platform: _platform,
      deviceId: _deviceId,
      userId: next.id,
    );
    if (identity != null) await _wipeLocalState();
    await _identityService.save(restored);
    return restored;
  }

  Future<void> _wipeLocalState() async {
    await _database.wipe();
    await _identityService.clearIdentity();
    await chatLock?.clear();
    localDataEpoch.value = localDataEpoch.value + 1;
  }

  Future<void> _loadProfile() async {
    final repository = profileRepository;
    final current = account.value;
    if (repository == null || current == null) return;
    try {
      final profile = await repository.fetch();
      final latest = account.value;
      if (latest == null || latest.id != current.id) return;
      account.value = Account(
        id: latest.id,
        email: latest.email,
        username: latest.username,
        displayName: profile.displayName ?? latest.displayName,
        avatarMediaId: profile.avatarMediaId ?? latest.avatarMediaId,
      );
    } on Object {
      // The signed-in shell still works without a profile fetch.
    }
  }

  Future<void> _activate(Account next, {DeviceIdentity? identity}) async {
    final current = identity ?? await _identityService.load();
    if (current == null) {
      throw const RawLibException(
        code: 'UNAUTHORIZED',
        message: 'No device identity is available',
      );
    }
    if (current.userId != null && current.userId != next.id) {
      throw const RawLibException(
        code: 'IDENTITY_MISMATCH',
        message: 'The device identity belongs to a different account',
      );
    }
    await _database.open();
    databaseReady.value = true;
    account.value = next;
    status.value = AuthStatus.authenticated;
    unawaited(_loadProfile());
    // Reconnect so the socket authenticates as the new account/session.
    await live?.disconnect();
    unawaited(live?.connect());
    try {
      await _repository.registerDevice(current);
    } on Object {
      // Local history must remain available offline; the next online call
      // retries device registration.
    }
  }

  @override
  void onInit() {
    own(status);
    own(account);
    own(databaseReady);
    own(localDataEpoch);
    own(login);
    own(register);
  }

  @override
  Future<void> onDispose() async {
    await live?.dispose();
  }
}

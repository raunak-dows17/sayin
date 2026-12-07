import 'package:dio/dio.dart';
import 'package:raw_lib/raw_lib.dart';

import 'package:sayin/core/config/app_config.dart';
import 'package:sayin/core/rawly/rawly_gateway.dart';
import 'package:sayin/core/security/identity_service.dart';
import 'package:sayin/core/security/secure_store.dart';
import 'package:sayin/features/auth/domain/auth_repository.dart';

/// raw_lib-backed auth gateway.
class RawAuthRepository implements AuthRepository {
  RawAuthRepository({
    required String deviceId,
    RawLibClient? client,
    SecureTokenStore? tokenStore,
  }) : _client =
           client ??
           RawLibClient(baseUrl: AppConfig.apiBaseUrl, deviceId: deviceId) {
    _session = _client.createSession<AuthUser>(
      store: tokenStore ?? SecureTokenStore(),
      decodeUser: AuthUser.fromJson,
      deviceId: deviceId,
    );
    rawly = AuthenticatedRawly(client: _client, session: _session);
    // Keep Rawly and REST requests on the exact session that was created.
    // raw_lib normally attaches these itself; this guard also covers a client
    // reused across a device-id or token transition.
    _client.addInterceptor(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          final token = await _session.accessToken();
          if (token != null && token.isNotEmpty) {
            options.headers['authorization'] = 'Bearer $token';
          }
          final sessionDevice = await _session.ensureDeviceId();
          if (sessionDevice != null && sessionDevice.isNotEmpty) {
            options.headers['x-device-id'] = sessionDevice;
          }
          handler.next(options);
        },
      ),
    );
  }

  final RawLibClient _client;
  late final SessionManager<AuthUser> _session;
  late final RawlyGateway rawly;

  RawLibClient get client => _client;

  @override
  String? get accessToken => _session.state.accessToken;

  /// Returns a token suitable for a new socket handshake.
  ///
  /// Rawly sockets authenticate with a `hello` frame rather than an HTTP
  /// response, so the transport cannot drive raw_lib's normal 401 refresh.
  /// Refresh once before connecting/reconnecting; network failures fall back
  /// to the current token.
  Future<String?> accessTokenForConnection() async {
    if (_session.canRefresh) {
      try {
        await _session.refresh();
      } on Object {
        // Keep the existing token when the refresh request itself fails.
      }
    }
    return _session.state.accessToken ?? await _session.accessToken();
  }

  String? get userId => _session.state.user?.id;

  String? get deviceId => _session.deviceId;

  @override
  Future<Account?> restore() async {
    await _session.restore();
    if (_session.isAuthenticated && _session.state.user == null) {
      await _session.me();
    }
    return _account;
  }

  @override
  Future<Account> login({
    required String identifier,
    required String password,
  }) async {
    await _session.login(email: identifier, password: password);
    return _requireAccount();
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
    await _session.register(
      email: email,
      password: password,
      username: username,
      displayName: displayName,
      extra: <String, dynamic>{
        'device': identity.toDeviceJson(),
        'keyBackup': backup.toJson(),
      },
    );
    return _requireAccount();
  }

  @override
  Future<void> logout() => _session.logout();

  @override
  Future<DeviceKeyBackup?> fetchKeyBackup() async {
    final result = await rawly.callTarget('KeyBackup:get');
    final data = asJson(result.unwrap());
    if (data == null) return null;
    final backup = asJson(data['backup']);
    if (backup == null) return null;
    return DeviceKeyBackup.fromJson(backup);
  }

  @override
  Future<void> registerDevice(DeviceIdentity identity) async {
    await rawly.callTarget(
      'Device:register',
      kind: IntentKind.action,
      input: identity.toDeviceJson(),
    );
  }

  Account? get _account {
    final user = _session.state.user;
    if (user == null || !_session.isAuthenticated) return null;
    return Account(
      id: user.id ?? '',
      email: user.email ?? '',
      username: user.username ?? '',
      displayName: user.displayName,
    );
  }

  Account _requireAccount() {
    final account = _account;
    if (account == null) {
      throw const RawLibException(
        code: 'UNAUTHORIZED',
        message: 'The auth response did not include a user',
      );
    }
    return account;
  }
}

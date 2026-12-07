import 'package:raw_lib/raw_lib.dart';

/// Rawly calls that recover from expired access tokens.
///
/// Rawly returns intent errors inside an HTTP 200 snapshot, so the transport
/// cannot trigger its normal 401 refresh path. This wrapper detects auth
/// failures, refreshes the session once, and retries the intent.
abstract interface class RawlyGateway {
  Future<IntentResult<Object?>> callTarget(
    String target, {
    IntentKind kind = IntentKind.read,
    Object? input,
  });
}

class AuthenticatedRawly implements RawlyGateway {
  AuthenticatedRawly({required this.client, required this.session});

  final RawLibClient client;
  final SessionManager<AuthUser> session;

  @override
  Future<IntentResult<Object?>> callTarget(
    String target, {
    IntentKind kind = IntentKind.read,
    Object? input,
  }) async {
    final first = await client.rawly.callTarget(
      target,
      kind: kind,
      input: input,
    );
    if (first.ok || !_isAuthFailure(first.error)) return first;
    if (!await session.refresh()) return first;
    return await client.rawly.callTarget(target, kind: kind, input: input);
  }

  bool _isAuthFailure(RawLibException? error) {
    if (error == null) return false;
    return switch (error.code) {
      'UNAUTHORIZED' ||
      'TOKEN_EXPIRED' ||
      'TOKEN_INVALID' ||
      'SESSION_REVOKED' ||
      'FINGERPRINT_MISMATCH' => true,
      _ => false,
    };
  }
}

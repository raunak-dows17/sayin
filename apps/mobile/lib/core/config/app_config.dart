/// The public server, used only by the data layer.
abstract final class AppConfig {
  /// Base URL for the Sayin API.
  ///
  /// Android emulators reach the host through `10.0.2.2`:
  /// `--dart-define=SAYIN_API_URL=http://10.0.2.2:3000`
  static const String apiBaseUrl = String.fromEnvironment(
    'SAYIN_API_URL',
    defaultValue: 'http://192.168.87.6:3000',
  );

  /// Rawly HTTP path mounted by the server.
  static const String rawlyPath = '/api/rawly';

  /// Rawly WebSocket endpoint derived from [apiBaseUrl].
  static Uri get webSocketUrl {
    final base = Uri.parse(apiBaseUrl);
    return base.replace(
      scheme: base.scheme == 'https' ? 'wss' : 'ws',
      path: '/rawly/ws',
    );
  }
}

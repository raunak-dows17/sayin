import 'dart:async';

import 'package:raw_lib/raw_lib.dart';

import 'package:sayin/core/config/app_config.dart';

/// Long-lived Rawly socket used for presence and, later, messages/receipts.
class LiveGateway {
  LiveGateway({required Future<String?> Function() accessToken})
    : _accessToken = accessToken,
      socket = RawSocketClient(
        config: RawSocketConfig(
          url: AppConfig.webSocketUrl,
          auth: () async {
            final token = await accessToken();
            return <String, dynamic>{
              if (token != null && token.isNotEmpty) 'accessToken': token,
            };
          },
        ),
      );

  final Future<String?> Function() _accessToken;
  final RawSocketClient socket;

  final RawValue<Set<String>> online = RawValue<Set<String>>(
    <String>{},
    debugName: 'onlineContacts',
  );
  final RawValue<bool> connected = RawValue<bool>(
    false,
    debugName: 'liveConnected',
  );

  StreamSubscription<RawlyStreamEvent>? _presenceSubscription;
  Timer? _heartbeat;
  bool _started = false;

  Future<void> connect() async {
    if (_started) return;
    final token = await _accessToken();
    if (token == null || token.isEmpty) return;
    _started = true;
    await socket.connect();
    connected.value = true;

    _presenceSubscription = socket
        .subscribe(<Intent>[Intent.stream('Presence:watch')])
        .listen((event) {
          if (!event.isNext) return;
          final data = asJson(event.data);
          final ids = data?['online'];
          if (ids is List) {
            online.value = ids.map((id) => id.toString()).toSet();
          }
        });

    await _heartbeatOnce();
    _heartbeat = Timer.periodic(
      const Duration(seconds: 30),
      (_) => unawaited(_heartbeatOnce()),
    );
  }

  Future<void> _heartbeatOnce() async {
    try {
      await socket.query(<Intent>[
        Intent.action(
          'Presence:set',
          input: <String, dynamic>{'ttlSeconds': 45},
        ),
      ]);
    } on Object {
      // Reconnect/liveness is handled by RawSocketClient.
    }
  }

  Future<void> disconnect() async {
    _heartbeat?.cancel();
    _heartbeat = null;
    await _presenceSubscription?.cancel();
    _presenceSubscription = null;
    connected.value = false;
    online.value = <String>{};
    _started = false;
    await socket.disconnect();
  }

  Future<void> dispose() async {
    await disconnect();
    await socket.dispose();
  }
}

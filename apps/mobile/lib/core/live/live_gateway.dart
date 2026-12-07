import 'dart:async';

import 'package:raw_lib/raw_lib.dart';

import 'package:sayin/core/config/app_config.dart';

/// Long-lived Rawly socket for presence and notification-driven sync.
class LiveGateway {
  LiveGateway({
    required Future<String?> Function() accessToken,
    required String? Function() userId,
  }) : _accessToken = accessToken,
       // The callback is private, but the constructor argument is public.
       // ignore: prefer_initializing_formals
       _userId = userId,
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

  static const List<Duration> _retryDelays = <Duration>[
    Duration(seconds: 2),
    Duration(seconds: 5),
    Duration(seconds: 10),
    Duration(seconds: 20),
    Duration(seconds: 30),
  ];

  final Future<String?> Function() _accessToken;
  final String? Function() _userId;
  final RawSocketClient socket;

  final RawValue<Set<String>> online = RawValue<Set<String>>(
    <String>{},
    debugName: 'onlineContacts',
  );
  final RawValue<bool> connected = RawValue<bool>(
    false,
    debugName: 'liveConnected',
  );

  final StreamController<String> _signals =
      StreamController<String>.broadcast();

  StreamSubscription<RawlyStreamEvent>? _presenceSubscription;
  StreamSubscription<RawlyStreamEvent>? _notificationSubscription;
  StreamSubscription<RawSocketState>? _socketStateSubscription;
  Timer? _heartbeat;
  Timer? _retryTimer;
  int _retryIndex = 0;
  bool _started = false;

  /// Notification types for the signed-in user: message, receipt, typing.
  Stream<String> get signals => _signals.stream;

  Future<void> connect() async {
    if (_started) return;
    final token = await _accessToken();
    if (token == null || token.isEmpty) return;
    _started = true;

    _socketStateSubscription ??= socket.states.listen((state) {
      final isConnected = state == RawSocketState.connected;
      connected.value = isConnected;
      if (!isConnected) online.value = <String>{};
    });

    try {
      await socket.connect();
      connected.value = true;
      await _subscribe();
      await _heartbeatOnce();
      _heartbeat ??= Timer.periodic(
        const Duration(seconds: 30),
        (_) => unawaited(_heartbeatOnce()),
      );
      _retryIndex = 0;
    } on Object {
      connected.value = false;
      _started = false;
      _scheduleRetry();
    }
  }

  Future<void> _subscribe() async {
    _presenceSubscription ??= socket
        .subscribe(<Intent>[Intent.stream('Presence:watch')])
        .listen((event) {
          if (!event.isNext) return;
          final data = asJson(event.data);
          final ids = data?['online'];
          if (ids is List) {
            online.value = ids.map((id) => id.toString()).toSet();
          }
        });

    final userId = _userId();
    if (userId != null && userId.isNotEmpty) {
      _notificationSubscription ??= socket
          .subscribeNotifications(<String>['user:$userId'])
          .listen((event) {
            if (!event.isNext) return;
            final notification = notificationFromEvent(event);
            _signals.add(notification.type);
            unawaited(_ack(notification.id));
          });
    }
  }

  void _scheduleRetry() {
    _retryTimer?.cancel();
    final delay = _retryDelays[_retryIndex.clamp(0, _retryDelays.length - 1)];
    _retryIndex++;
    _retryTimer = Timer(delay, () => unawaited(connect()));
  }

  Future<void> _heartbeatOnce() async {
    if (!socket.isConnected) return;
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

  Future<void> _ack(String id) async {
    try {
      await socket.ack(<String>[id]);
    } on Object {
      // Notifications are best-effort; the relay queue is authoritative.
    }
  }

  Future<void> disconnect() async {
    _retryTimer?.cancel();
    _retryTimer = null;
    _retryIndex = 0;
    _heartbeat?.cancel();
    _heartbeat = null;
    await _notificationSubscription?.cancel();
    _notificationSubscription = null;
    await _presenceSubscription?.cancel();
    _presenceSubscription = null;
    await _socketStateSubscription?.cancel();
    _socketStateSubscription = null;
    connected.value = false;
    online.value = <String>{};
    _started = false;
    await socket.disconnect();
  }

  Future<void> dispose() async {
    await disconnect();
    await _signals.close();
    await socket.dispose();
  }
}

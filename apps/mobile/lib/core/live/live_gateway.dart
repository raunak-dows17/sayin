import 'dart:async';

import 'package:raw_lib/raw_lib.dart';

import 'package:sayin/core/config/app_config.dart';

/// Long-lived Rawly socket for presence and notification-driven sync.
///
/// Rawly reconnects the socket on its own, but a subscription can still be
/// closed when reconnect attempts are exhausted or a slow consumer is dropped.
/// This gateway therefore recreates both subscriptions whenever the connection
/// returns and keeps retrying after Rawly gives up.
class LiveGateway {
  LiveGateway({
    required Future<String?> Function() accessToken,
    required String? Function() userId,
    required String? Function() deviceId,
    bool Function()? presenceEnabled,
  }) : _presenceEnabled = presenceEnabled ?? (() => true),
       _accessToken = accessToken,
       // The public parameter mirrors the private field.
       // ignore: prefer_initializing_formals
       _userId = userId,
       socket = RawSocketClient(
         config: RawSocketConfig(
           url: AppConfig.webSocketUrl,
           auth: () async {
             final token = await accessToken();
             final device = deviceId();
             return <String, dynamic>{
               if (token != null && token.isNotEmpty) 'accessToken': token,
               // Sessions are fingerprinted by device id. Rawly sockets have
               // no headers, so the hello frame must carry it too.
               if (device != null && device.isNotEmpty) 'deviceId': device,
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
  final bool Function() _presenceEnabled;
  final RawSocketClient socket;

  final RawValue<Set<String>> online = RawValue<Set<String>>(
    <String>{},
    debugName: 'onlineContacts',
  );
  final RawValue<Map<String, DateTime>> lastSeen =
      RawValue<Map<String, DateTime>>(
        const <String, DateTime>{},
        debugName: 'lastSeenContacts',
      );
  final RawValue<bool> connected = RawValue<bool>(
    false,
    debugName: 'liveConnected',
  );

  final StreamController<String> _signals =
      StreamController<String>.broadcast();

  // Cancelled in disconnect() and replaced when the socket reconnects.
  // ignore: cancel_subscriptions
  StreamSubscription<RawlyStreamEvent>? _presenceSubscription;
  // Cancelled in disconnect() and replaced when the socket reconnects.
  // ignore: cancel_subscriptions
  StreamSubscription<RawlyStreamEvent>? _notificationSubscription;
  StreamSubscription<RawSocketState>? _socketStateSubscription;
  Timer? _heartbeat;
  Timer? _retryTimer;
  int _retryIndex = 0;
  bool _started = false;
  bool _disposed = false;

  /// Notification types for the signed-in user: message, receipt, typing.
  Stream<String> get signals => _signals.stream;

  Future<void> connect() async {
    if (_disposed || _started) return;
    final token = await _accessToken();
    if (_disposed || token == null || token.isEmpty) return;
    _started = true;
    _bindSocketState();

    try {
      await socket.connect();
      _onConnected();
    } on Object {
      // Rawly owns reconnect backoff; the state listener picks up exhaustion.
      connected.value = false;
    }
  }

  void _bindSocketState() {
    _socketStateSubscription ??= socket.states.listen(_onSocketState);
  }

  void _onSocketState(RawSocketState state) {
    if (state == RawSocketState.connected) {
      _retryTimer?.cancel();
      _retryTimer = null;
      _retryIndex = 0;
      connected.value = true;
      // Rawly may have reconnected on its own, in which case connect() is not
      // running. Recreate anything it dropped and resume the heartbeat.
      _onConnected();
      return;
    }

    connected.value = false;
    if (state == RawSocketState.disconnected) {
      online.value = <String>{};
      if (!_started) return;
      // Rawly exhausted its own reconnect attempts and closed every
      // subscription. Drop the stale references and start a slower retry loop.
      _clearSubscriptions();
      _scheduleRetry();
    }
  }

  void _onConnected() {
    _ensureSubscriptions();
    _startHeartbeat();
    unawaited(_heartbeatOnce());
  }

  void _ensureSubscriptions() {
    if (_disposed || !_started) return;

    _presenceSubscription ??= socket
        .subscribe(<Intent>[Intent.stream('Presence:watch')])
        .listen(
          _onPresenceEvent,
          onError: (Object _) => _resetPresenceSubscription(),
          onDone: _resetPresenceSubscription,
          cancelOnError: false,
        );

    final userId = _userId();
    if (userId == null || userId.isEmpty) {
      _cancelNotificationSubscription();
      return;
    }
    _notificationSubscription ??= socket
        .subscribeNotifications(<String>['user:$userId'])
        .listen(
          _onNotificationEvent,
          onError: (Object _) => _resetNotificationSubscription(),
          onDone: _resetNotificationSubscription,
          cancelOnError: false,
        );
  }

  void _onPresenceEvent(RawlyStreamEvent event) {
    if (!event.isNext) return;
    final data = asJson(event.data);
    if (data == null) return;
    final ids = data['online'];
    if (ids is List) {
      online.value = ids.map((id) => id.toString()).toSet();
    }
    final seen = asJson(data['lastSeen']);
    if (seen != null) {
      lastSeen.value = <String, DateTime>{
        for (final entry in seen.entries)
          if (DateTime.tryParse(entry.value.toString()) case final at?)
            entry.key: at.toLocal(),
      };
    }
  }

  void _onNotificationEvent(RawlyStreamEvent event) {
    if (!event.isNext) return;
    final notification = notificationFromEvent(event);
    if (notification.type == 'presence') {
      _applyPresence(asJson(notification.data));
    } else {
      _signals.add(notification.type);
    }
    unawaited(_ack(notification.id));
  }

  /// Applies the push sent when a contact goes online, so the header updates
  /// without waiting for the next presence poll.
  void _applyPresence(Map<String, dynamic>? data) {
    final userId = data?['userId']?.toString();
    if (userId == null || userId.isEmpty) return;
    final next = Set<String>.of(online.value);
    if (data?['online'] == true) {
      next.add(userId);
    } else {
      next.remove(userId);
    }
    online.value = next;
    final at = DateTime.tryParse(data?['lastSeen']?.toString() ?? '');
    if (at != null) {
      lastSeen.value = <String, DateTime>{
        ...lastSeen.value,
        userId: at.toLocal(),
      };
    }
  }

  void _resetPresenceSubscription() {
    _presenceSubscription = null;
    _resubscribeWhenConnected();
  }

  void _resetNotificationSubscription() {
    _notificationSubscription = null;
    _resubscribeWhenConnected();
  }

  void _resubscribeWhenConnected() {
    if (_disposed || !_started || !socket.isConnected) return;
    scheduleMicrotask(_ensureSubscriptions);
  }

  void _cancelNotificationSubscription() {
    final subscription = _notificationSubscription;
    if (subscription == null) return;
    _notificationSubscription = null;
    unawaited(subscription.cancel());
  }

  void _clearSubscriptions() {
    final presence = _presenceSubscription;
    _presenceSubscription = null;
    unawaited(presence?.cancel());
    _cancelNotificationSubscription();
  }

  void _scheduleRetry() {
    if (_disposed || !_started || _retryTimer != null) return;
    final delay = _retryDelays[_retryIndex.clamp(0, _retryDelays.length - 1)];
    _retryIndex++;
    _retryTimer = Timer(delay, () {
      _retryTimer = null;
      if (_disposed || !_started) return;
      unawaited(_reconnect());
    });
  }

  Future<void> _reconnect() async {
    if (_disposed || !_started) return;
    try {
      await socket.connect();
      _onConnected();
    } on Object {
      connected.value = false;
      _scheduleRetry();
    }
  }

  void _startHeartbeat() {
    _heartbeat?.cancel();
    _heartbeat = Timer.periodic(
      const Duration(seconds: 30),
      (_) => unawaited(_heartbeatOnce()),
    );
  }

  Future<void> _heartbeatOnce() async {
    if (!_started || !socket.isConnected || !_presenceEnabled()) return;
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
    _started = false;
    _retryTimer?.cancel();
    _retryTimer = null;
    _retryIndex = 0;
    _heartbeat?.cancel();
    _heartbeat = null;
    await _socketStateSubscription?.cancel();
    _socketStateSubscription = null;
    _clearSubscriptions();
    connected.value = false;
    online.value = <String>{};
    await socket.disconnect();
  }

  Future<void> dispose() async {
    _disposed = true;
    await disconnect();
    await _signals.close();
    await socket.dispose();
  }
}

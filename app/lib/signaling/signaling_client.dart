import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../settings/app_settings.dart';
import 'device_identity.dart';

class SignalingEvent {
  const SignalingEvent(this.type, this.payload);
  final String type;
  final Map<String, dynamic> payload;
}

class SignalingClient {
  SignalingClient._(this.identity, this._socket) {
    _subscription = _socket.listen(
      _onData,
      onError: _events.addError,
      onDone: () => _events.close(),
      cancelOnError: true,
    );
  }

  final DeviceIdentity identity;
  final WebSocket _socket;
  final _events = StreamController<SignalingEvent>.broadcast();
  late final StreamSubscription<dynamic> _subscription;
  final _auth = Completer<void>();

  Stream<SignalingEvent> get events => _events.stream;
  String get deviceId => identity.deviceId;
  String get displayName => identity.displayName;
  String get linkKey => identity.linkKey;

  static Future<SignalingClient> connect(
    RemoteSettings settings, {
    required String userAccessToken,
    required String userId,
  }) async {
    if (userAccessToken.isEmpty || userId.isEmpty) {
      throw StateError('请先登录账号。');
    }
    final identity = await DeviceIdentityStore.loadOrRegister(
      settings,
      userAccessToken: userAccessToken,
      userId: userId,
    );
    final httpUri = Uri.parse(identity.serverUrl);
    final socketUri = httpUri.replace(
      scheme: httpUri.scheme == 'https' ? 'wss' : 'ws',
      path: '/v1/ws',
      query: null,
      fragment: null,
    );
    final socket = await WebSocket.connect(socketUri.toString())
        .timeout(const Duration(seconds: 10));
    final client = SignalingClient._(identity, socket);
    client._send('auth', {
      'device_id': identity.deviceId,
      'token': identity.token,
    });
    try {
      await client._auth.future.timeout(const Duration(seconds: 10));
      return client;
    } on Object {
      await client.close();
      rethrow;
    }
  }

  void _onData(dynamic data) {
    if (data is! String) return;
    final decoded = jsonDecode(data);
    if (decoded is! Map<String, dynamic>) return;
    final type = decoded['type']?.toString() ?? '';
    final rawPayload = decoded['payload'];
    final payload = rawPayload is Map<String, dynamic>
        ? rawPayload
        : <String, dynamic>{};
    if (type == 'auth.ok') {
      if (!_auth.isCompleted) _auth.complete();
      return;
    }
    if (type == 'error' && !_auth.isCompleted) {
      _auth.completeError(
        StateError(payload['message']?.toString() ?? 'Authentication failed'),
      );
      return;
    }
    if (!_events.isClosed) _events.add(SignalingEvent(type, payload));
  }

  void requestPresence() => _send('presence.list', {});

  void syncTrustedControllerIds(Iterable<String> deviceIds) {
    _send('trusted_devices.sync', {
      'device_ids': deviceIds.where((id) => id.isNotEmpty).toSet().toList(),
    });
  }

  void requestSession(String targetDeviceId, {required String linkKey}) {
    _send('session.request', {
      'target_device_id': targetDeviceId,
      'link_key': linkKey,
    });
  }

  void acceptSession(String sessionId, {bool autoApproved = false}) {
    _send('session.accept', {
      'session_id': sessionId,
      'auto_approved': autoApproved,
    });
  }

  void rejectSession(String sessionId) {
    _send('session.reject', {'session_id': sessionId});
  }

  void sendSignal(
    String sessionId,
    String signalType,
    Map<String, Object?> payload,
  ) {
    _send('session.signal', {
      'session_id': sessionId,
      'signal_type': signalType,
      'payload': payload,
    });
  }

  void closeSession(String sessionId) {
    _send('session.close', {'session_id': sessionId});
  }

  void _send(String type, Map<String, Object?> payload) {
    _socket.add(jsonEncode({'type': type, 'payload': payload}));
  }

  Future<void> close() async {
    await _subscription.cancel();
    await _socket.close();
    if (!_events.isClosed) await _events.close();
  }
}

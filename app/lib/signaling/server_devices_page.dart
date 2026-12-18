import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' hide MessageType;

import '../core/protocol.dart';
import '../media/controller_media_session.dart';
import '../media/host_media_session.dart';
import '../platform/windows_input.dart';
import '../settings/app_settings.dart';
import '../ui/app_theme.dart';
import '../ui/host_screen_selector.dart';
import '../ui/session_orientation_control.dart';
import 'invite_policy.dart';
import 'request_failure.dart';
import 'signaling_client.dart';
import 'user_session.dart';

class ServerDevicesController extends ChangeNotifier {
  List<Map<String, dynamic>> _devices = const [];
  bool _online = false;
  bool _connecting = false;
  String? _selectedDeviceId;
  Object? _owner;
  VoidCallback? _onRefresh;
  void Function(String deviceId, bool trusted)? _onSelectDevice;

  List<Map<String, dynamic>> get devices => _devices;
  bool get online => _online;
  bool get connecting => _connecting;
  String? get selectedDeviceId => _selectedDeviceId;

  void refresh() => _onRefresh?.call();

  void selectDevice(String deviceId, {bool trusted = false}) {
    if (deviceId.isEmpty) return;
    _selectedDeviceId = deviceId;
    notifyListeners();
    _onSelectDevice?.call(deviceId, trusted);
  }

  void _bind(
    Object owner, {
    required VoidCallback onRefresh,
    required void Function(String deviceId, bool trusted) onSelectDevice,
  }) {
    _owner = owner;
    _onRefresh = onRefresh;
    _onSelectDevice = onSelectDevice;
  }

  void _unbind(Object owner) {
    if (!identical(_owner, owner)) return;
    _owner = null;
    _onRefresh = null;
    _onSelectDevice = null;
  }

  void _setDevices(List<Map<String, dynamic>> devices) {
    _devices = List.unmodifiable(devices);
    if (_devices.isEmpty) _selectedDeviceId = null;
    notifyListeners();
  }

  void _setConnection({required bool online, required bool connecting}) {
    if (_online == online && _connecting == connecting) return;
    _online = online;
    _connecting = connecting;
    if (!online) _selectedDeviceId = null;
    notifyListeners();
  }
}

class ServerDevicesPage extends StatefulWidget {
  const ServerDevicesPage({
    super.key,
    this.autoConnect = true,
    this.showInlineDevices = true,
    this.controller,
  });

  final bool autoConnect;
  final bool showInlineDevices;
  final ServerDevicesController? controller;

  @override
  State<ServerDevicesPage> createState() => _ServerDevicesPageState();
}

class _ServerDevicesPageState extends State<ServerDevicesPage>
    with AutomaticKeepAliveClientMixin {
  final _targetDeviceId = TextEditingController();
  final _targetLinkKey = TextEditingController();
  late final ServerDevicesController _serverDevices;
  late final bool _ownsServerDevices;
  SignalingClient? _client;
  StreamSubscription<SignalingEvent>? _events;
  HostMediaSession? _hostMedia;
  ControllerMediaSession? _controllerMedia;
  List<Map<String, dynamic>> _devices = [];
  String? _activeSessionId;
  String? _pendingHostInvite;
  String? _requestedDeviceId;
  final List<(String, Map<String, dynamic>)> _pendingControllerSignals = [];
  bool _controllerMediaReady = false;
  bool _drainingControllerSignals = false;
  final ValueNotifier<bool> _controllerVideoReady = ValueNotifier(false);
  final ValueNotifier<String> _controllerMediaStatus = ValueNotifier(
    '正在建立视频连接…',
  );
  final ValueNotifier<HostScreenState> _controllerScreens = ValueNotifier(
    const HostScreenState(screens: [], selectedIndex: 0),
  );
  final ValueNotifier<bool> _controllerInputFocus = ValueNotifier(false);
  String? _status;
  String? _error;
  bool _connecting = false;
  late bool _autoConnect;
  Timer? _reconnectTimer;
  Timer? _requestTimer;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _serverDevices = widget.controller ?? ServerDevicesController();
    _ownsServerDevices = widget.controller == null;
    _serverDevices._bind(
      this,
      onRefresh: () => _client?.requestPresence(),
      onSelectDevice: _selectDevice,
    );
    AppSettingsController.instance.addListener(_syncTrustedControllers);
    _autoConnect = widget.autoConnect;
    if (_autoConnect) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_connect());
      });
    }
  }

  @override
  void dispose() {
    _reconnectTimer?.cancel();
    _requestTimer?.cancel();
    _events?.cancel();
    AppSettingsController.instance.removeListener(_syncTrustedControllers);
    _targetDeviceId.dispose();
    _targetLinkKey.dispose();
    unawaited(_closeSession());
    unawaited(_client?.close());
    _controllerVideoReady.dispose();
    _controllerMediaStatus.dispose();
    _controllerScreens.dispose();
    _controllerInputFocus.dispose();
    _serverDevices._unbind(this);
    if (_ownsServerDevices) _serverDevices.dispose();
    super.dispose();
  }

  void _selectDevice(String deviceId, bool trusted) {
    _targetDeviceId.text = _formatDeviceId(deviceId);
    if (!mounted) return;
    setState(() => _error = null);
    if (trusted) {
      _targetLinkKey.clear();
      unawaited(_request(deviceId, '', trusted: true));
    }
  }

  void _syncTrustedControllers() {
    _client?.syncTrustedControllerIds(
      AppSettingsController.instance.value.trustedControllers.map(
        (controller) => controller.deviceId,
      ),
    );
  }

  VoidCallback? _copyDeviceCredentials(
    BuildContext context,
    SignalingClient? client,
  ) {
    final deviceId = client?.deviceId;
    final linkKey = client?.linkKey;
    if (deviceId == null || linkKey == null) return null;
    return () => _copy(
      context,
      '设备 ID: ${_formatDeviceId(deviceId)}\n'
          '链接密钥: ${_formatLinkKey(linkKey)}',
      '设备 ID 和链接密钥已复制',
    );
  }

  Future<void> _connect() async {
    if (_connecting || _client != null) return;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    setState(() {
      _connecting = true;
      _error = null;
      _status = '正在连接信令服务器…';
    });
    _serverDevices._setConnection(online: false, connecting: true);
    try {
      final session = UserSessionController.instance.session;
      if (session == null || session.isExpired) {
        throw StateError('登录已失效，请重新登录。');
      }
      final client = await SignalingClient.connect(
        AppSettingsController.instance.value,
        userAccessToken: session.accessToken,
        userId: session.user.userId,
      );
      _client = client;
      _syncTrustedControllers();
      _events = client.events.listen(
        _onSignal,
        onError: (Object _) => _scheduleReconnect(),
        onDone: () => _scheduleReconnect(),
      );
      client.requestPresence();
      if (mounted) {
        setState(() {
          _connecting = false;
          _status = '已上线';
          _error = null;
        });
        _serverDevices._setConnection(online: true, connecting: false);
      }
    } on Object catch (error) {
      if (mounted) {
        setState(() {
          _connecting = false;
          _error = error.toString();
          _status = null;
        });
        _serverDevices._setConnection(online: false, connecting: false);
        _scheduleReconnect();
      }
    }
  }

  void _scheduleReconnect() {
    _requestTimer?.cancel();
    _requestTimer = null;
    _requestedDeviceId = null;
    _inviteSessionId = null;
    final disconnectedClient = _client;
    _client = null;
    _events = null;
    if (disconnectedClient != null) unawaited(disconnectedClient.close());
    if (!mounted || !_autoConnect || _reconnectTimer?.isActive == true) return;
    if (mounted) {
      setState(() {
        _connecting = false;
        _status = '连接已断开，正在自动重连…';
      });
      _serverDevices._setConnection(online: false, connecting: false);
    }
    _reconnectTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && _autoConnect) unawaited(_connect());
    });
  }

  Future<void> _disconnect({bool manual = true}) async {
    if (manual) _autoConnect = false;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    await _closeSession();
    await _events?.cancel();
    _events = null;
    await _client?.close();
    _client = null;
    if (mounted) {
      setState(() {
        _devices = [];
        _status = null;
        _error = null;
      });
      _serverDevices._setDevices(const []);
      _serverDevices._setConnection(online: false, connecting: false);
    }
  }

  Future<void> _toggleConnection() async {
    if (_client != null) {
      await _disconnect();
      return;
    }
    _autoConnect = true;
    await _connect();
  }

  void _onSignal(SignalingEvent event) {
    switch (event.type) {
      case 'presence.list':
        final raw = event.payload['devices'];
        if (raw is List) {
          final devices = raw
              .whereType<Map>()
              .map((item) => Map<String, dynamic>.from(item))
              .toList();
          setState(() => _devices = devices);
          _serverDevices._setDevices(devices);
        }
      case 'session.invite':
        unawaited(_handleInvite(event.payload));
      case 'session.ringing':
        _inviteSessionId = event.payload['session_id']?.toString();
        setState(() => _status = '正在等待主机接受…');
      case 'session.accepted':
        _requestTimer?.cancel();
        _requestTimer = null;
        _activeSessionId = event.payload['session_id']?.toString();
        unawaited(_handleAccepted());
      case 'session.rejected':
        _requestTimer?.cancel();
        _requestTimer = null;
        setState(() {
          _status = '对方拒绝了连接';
          _requestedDeviceId = null;
          _inviteSessionId = null;
        });
      case 'session.closed':
        unawaited(_closeSession(notifyHost: false));
      case 'session.signal':
        unawaited(_handleSignal(event.payload));
      case 'session_replaced':
        setState(() => _error = '当前设备已在另一处上线。');
        unawaited(_disconnect());
      case 'error':
        final payload = event.payload;
        final message = requestErrorMessage(payload);
        if (isTerminalRequestError(payload)) {
          _requestTimer?.cancel();
          _requestTimer = null;
          setState(() {
            _requestedDeviceId = null;
            _inviteSessionId = null;
            _error = message;
            _status = _client == null ? null : '已上线';
          });
        } else {
          setState(() => _error = message);
        }
        if ((payload['message']?.toString() ?? '').toLowerCase().contains(
          'session',
        )) {
          unawaited(_closeSession(notifyHost: false));
        }
    }
  }

  Future<void> _handleInvite(Map<String, dynamic> payload) async {
    final sessionId = payload['session_id']?.toString();
    final name = payload['controller_display_name']?.toString() ?? '未知设备';
    final controllerDeviceId = payload['controller_device_id']?.toString();
    if (sessionId == null || !mounted) return;
    final sameAccount = payload['same_account'] == true;
    final trustedInvite = payload['trusted'] == true;
    final autoAccept = shouldAutoAcceptInvite(
      payload: payload,
      autoAcceptSameAccount:
          AppSettingsController.instance.value.autoAcceptSameAccount,
    );
    final decision = autoAccept
        ? (accepted: true, remember: false)
        : await showDialog<({bool accepted, bool remember})>(
            context: context,
            builder: (context) {
              var remember = false;
              return StatefulBuilder(
                builder: (context, setDialogState) => AlertDialog(
                  title: const Text('远程控制请求'),
                  content: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        sameAccount ? '$name（同账号）请求控制这台设备。' : '$name 请求控制这台设备。',
                      ),
                      if (sameAccount && controllerDeviceId != null) ...[
                        const SizedBox(height: 14),
                        CheckboxListTile(
                          value: remember,
                          contentPadding: EdgeInsets.zero,
                          controlAffinity: ListTileControlAffinity.leading,
                          title: const Text('信任此设备'),
                          subtitle: const Text('以后从这里连接时无需链接密钥，也不会再次询问。'),
                          onChanged: (value) {
                            setDialogState(() => remember = value ?? false);
                          },
                        ),
                      ],
                    ],
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context, (
                        accepted: false,
                        remember: false,
                      )),
                      child: const Text('拒绝'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(context, (
                        accepted: true,
                        remember: remember,
                      )),
                      child: const Text('允许'),
                    ),
                  ],
                ),
              );
            },
          );
    if (decision?.accepted == true) {
      if (!mounted) return;
      final remembered =
          decision!.remember &&
          sameAccount &&
          controllerDeviceId != null &&
          controllerDeviceId.isNotEmpty;
      if (remembered) {
        await AppSettingsController.instance.update(
          AppSettingsController.instance.value.withTrustedController(
            TrustedController(deviceId: controllerDeviceId, displayName: name),
          ),
        );
        if (!mounted) return;
      }
      _pendingHostInvite = sessionId;
      _client?.acceptSession(sessionId, autoApproved: autoAccept);
      if (trustedInvite || autoAccept) {
        final message = trustedInvite ? '$name 已通过受信任设备连接' : '$name 已通过同账号自动批准';
        setState(() => _status = message);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
      } else if (remembered) {
        setState(() => _status = '已将 $name 设为受信任设备');
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('已将 $name 设为受信任设备')));
      } else {
        setState(() => _status = '正在建立端到端媒体连接…');
      }
    } else {
      _client?.rejectSession(sessionId);
    }
  }

  Future<void> _handleAccepted() async {
    final client = _client;
    if (client == null) return;
    if (_pendingHostInvite != null) {
      final sessionId = _pendingHostInvite!;
      _pendingHostInvite = null;
      final input = WindowsInputInjector();
      final media = HostMediaSession(
        sendSignal: (type, payload) =>
            _forwardMediaSignal(sessionId, type, payload),
        onControlInput: input.inject,
        onDisplayChanged: input.setTargetDisplay,
      );
      _hostMedia = media;
      _activeSessionId = sessionId;
      await media.start();
      setState(() => _status = '远程会话进行中');
    } else if (_requestedDeviceId != null) {
      _controllerVideoReady.value = false;
      _controllerMediaStatus.value = '正在建立视频连接…';
      final media = ControllerMediaSession(
        sendSignal: (type, payload) =>
            _forwardMediaSignal(_activeSessionId!, type, payload),
        onRendererReady: (_) {
          if (!mounted) return;
          _controllerVideoReady.value = true;
          _controllerMediaStatus.value = '视频轨道已连接';
        },
        onStats: (metrics) {
          if (!mounted) return;
          _controllerMediaStatus.value =
              '${metrics.codec.isEmpty ? 'H.264' : metrics.codec} · '
              '${metrics.fps.toStringAsFixed(1)} FPS · '
              '${metrics.rttMs.round()} ms · '
              '${(metrics.bitrateKbps / 1000).toStringAsFixed(1)} Mbps';
        },
        onScreensChanged: (state) => _controllerScreens.value = state,
        onInputFocusChanged: (focused) {
          if (!mounted) return;
          _controllerInputFocus.value = focused;
        },
      );
      await media.initialize();
      _controllerMedia = media;
      _activeSessionId ??= _inviteSessionId;
      _requestedDeviceId = null;
      _controllerMediaReady = true;
      unawaited(_drainControllerSignals());
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ServerRemoteView(
            renderer: media.renderer,
            status: _controllerMediaStatus,
            ready: _controllerVideoReady,
            screens: _controllerScreens,
            inputFocus: _controllerInputFocus,
            sendControl: media.sendControl,
            onClose: _closeSession,
          ),
        ),
      );
    }
  }

  String? _inviteSessionId;

  Future<void> _handleSignal(Map<String, dynamic> payload) async {
    final type = payload['signal_type']?.toString();
    final signal = payload['payload'];
    if (type == null || signal is! Map) return;
    final data = Map<String, dynamic>.from(signal);
    if (_hostMedia != null) {
      if (type == 'answer') await _hostMedia!.applyAnswer(data);
      if (type == 'ice') await _hostMedia!.addRemoteCandidate(data);
    } else if (type == 'offer' || type == 'ice') {
      _pendingControllerSignals.add((type, data));
      if (_controllerMediaReady) unawaited(_drainControllerSignals());
    }
  }

  Future<void> _drainControllerSignals() async {
    if (_drainingControllerSignals || !_controllerMediaReady) return;
    _drainingControllerSignals = true;
    try {
      while (_pendingControllerSignals.isNotEmpty) {
        final (type, data) = _pendingControllerSignals.removeAt(0);
        final media = _controllerMedia;
        if (media == null) break;
        if (type == 'offer') {
          await media.applyOffer(data);
        } else if (type == 'ice') {
          await media.addRemoteCandidate(data);
        }
      }
    } finally {
      _drainingControllerSignals = false;
    }
  }

  Future<void> _forwardMediaSignal(
    String sessionId,
    MessageType type,
    Map<String, Object?> payload,
  ) async {
    final signalType = switch (type) {
      MessageType.mediaOffer => 'offer',
      MessageType.mediaAnswer => 'answer',
      MessageType.mediaIce => 'ice',
      _ => null,
    };
    if (signalType != null) {
      _client?.sendSignal(sessionId, signalType, payload);
    }
  }

  Future<void> _request(
    String deviceId,
    String linkKey, {
    bool trusted = false,
  }) async {
    final client = _client;
    if (client == null) return;
    final normalizedId = deviceId.replaceAll(RegExp(r'\s+'), '');
    final normalizedKey = linkKey.replaceAll(RegExp(r'\s+'), '');
    if (!RegExp(r'^\d{9}$').hasMatch(normalizedId)) {
      setState(() => _error = '设备 ID 应为 9 位数字。');
      return;
    }
    if (!trusted && !RegExp(r'^[A-Za-z0-9]{8}$').hasMatch(normalizedKey)) {
      setState(() => _error = '链接密钥应为 8 位字母或数字。');
      return;
    }
    _requestedDeviceId = normalizedId;
    _inviteSessionId = null;
    _requestTimer?.cancel();
    setState(() {
      _error = null;
      _status = trusted ? '正在连接受信任设备…' : '正在请求连接…';
    });
    _requestTimer = Timer(const Duration(seconds: 20), () {
      if (!mounted || _requestedDeviceId != normalizedId) return;
      setState(() {
        _requestedDeviceId = null;
        _inviteSessionId = null;
        _error = '连接请求超时，请重试。';
        _status = _client == null ? null : '已上线';
      });
    });
    client.requestSession(normalizedId, linkKey: normalizedKey);
  }

  Future<void> _closeSession({bool notifyHost = true}) async {
    final sessionId = _activeSessionId;
    _activeSessionId = null;
    _requestTimer?.cancel();
    _requestTimer = null;
    _pendingHostInvite = null;
    _requestedDeviceId = null;
    _inviteSessionId = null;
    _pendingControllerSignals.clear();
    _controllerMediaReady = false;
    _drainingControllerSignals = false;
    await _hostMedia?.close();
    await _controllerMedia?.close();
    _hostMedia = null;
    _controllerMedia = null;
    _controllerVideoReady.value = false;
    _controllerScreens.value = const HostScreenState(
      screens: [],
      selectedIndex: 0,
    );
    if (notifyHost && sessionId != null) _client?.closeSession(sessionId);
    if (mounted) setState(() => _status = '已上线');
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final client = _client;
    final online = client != null;
    final connecting = _connecting || _requestedDeviceId != null;
    final compact = MediaQuery.sizeOf(context).width < 700;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        compact ? 18 : 40,
        compact ? 24 : 38,
        compact ? 18 : 40,
        48,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 980),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '设备与连接',
                          style: TextStyle(
                            color: AppPalette.textMuted,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.2,
                          ),
                        ),
                        SizedBox(height: 5),
                        Text(
                          '远程协助',
                          style: TextStyle(
                            color: AppPalette.textPrimary,
                            fontSize: 30,
                            height: 1.15,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.7,
                          ),
                        ),
                      ],
                    ),
                  ),
                  _ConnectionBadge(online: online, connecting: _connecting),
                ],
              ),
              const SizedBox(height: 8),
              const Text(
                '分享本机识别码，或连接另一台设备。',
                style: TextStyle(color: AppPalette.textSecondary, fontSize: 13),
              ),
              const SizedBox(height: 24),
              _LocalDeviceCard(
                displayName: client?.displayName,
                deviceId: client?.deviceId,
                linkKey: client?.linkKey,
                status: _status,
                connected: online,
                connecting: _connecting,
                onToggleConnection: _toggleConnection,
                onCopyAll: _copyDeviceCredentials(context, client),
              ),
              const SizedBox(height: 14),
              _ConnectDeviceCard(
                deviceId: _targetDeviceId,
                linkKey: _targetLinkKey,
                enabled: online && !connecting,
                status: _status,
                error: _error,
                onConnect: () =>
                    _request(_targetDeviceId.text, _targetLinkKey.text),
              ),
              const SizedBox(height: 14),
              if (widget.showInlineDevices) ...[
                _OnlineDevicesCard(
                  devices: _devices,
                  online: online,
                  onRefresh: client?.requestPresence,
                  onPick: (deviceId) => _selectDevice(deviceId, false),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ConnectionBadge extends StatelessWidget {
  const _ConnectionBadge({required this.online, required this.connecting});

  final bool online;
  final bool connecting;

  @override
  Widget build(BuildContext context) {
    final color = online
        ? Theme.of(context).colorScheme.secondary
        : AppPalette.textMuted;
    final label = connecting
        ? '正在上线'
        : online
        ? '本机在线'
        : '本机离线';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
      decoration: BoxDecoration(
        color: AppPalette.surfaceRaised,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: AppPalette.border),
        boxShadow: [
          BoxShadow(
            color: color.withValues(alpha: online ? 0.14 : 0.05),
            blurRadius: 14,
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (connecting)
            SizedBox(
              width: 10,
              height: 10,
              child: CircularProgressIndicator(strokeWidth: 1.5, color: color),
            )
          else
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
          const SizedBox(width: 7),
          Text(label, style: TextStyle(color: color, fontSize: 12)),
        ],
      ),
    );
  }
}

class _LocalDeviceCard extends StatelessWidget {
  const _LocalDeviceCard({
    required this.displayName,
    required this.deviceId,
    required this.linkKey,
    required this.status,
    required this.connected,
    required this.connecting,
    required this.onToggleConnection,
    required this.onCopyAll,
  });

  final String? displayName;
  final String? deviceId;
  final String? linkKey;
  final String? status;
  final bool connected;
  final bool connecting;
  final VoidCallback onToggleConnection;
  final VoidCallback? onCopyAll;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final cardStart = Color.alphaBlend(
      scheme.primary.withValues(alpha: 0.22),
      AppPalette.ink,
    );
    final cardEnd = Color.alphaBlend(
      scheme.secondary.withValues(alpha: 0.12),
      AppPalette.inkRaised,
    );
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [cardStart, cardEnd],
        ),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: scheme.primary.withValues(alpha: 0.24)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.32),
            blurRadius: 30,
            offset: const Offset(0, 14),
          ),
          BoxShadow(
            color: scheme.primary.withValues(alpha: 0.12),
            blurRadius: 26,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 41,
                height: 41,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.09),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(
                  Icons.computer_rounded,
                  size: 21,
                  color: scheme.secondary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '本机设备',
                      style: TextStyle(
                        color: AppPalette.textOnDark,
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      displayName ?? '上线后自动获取设备信息',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppPalette.textOnDarkMuted,
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
              Tooltip(
                message: '一键复制设备 ID 和链接密钥',
                child: TextButton.icon(
                  onPressed: onCopyAll,
                  style: TextButton.styleFrom(
                    foregroundColor: AppPalette.textOnDark,
                  ),
                  icon: const Icon(Icons.copy_all_rounded, size: 17),
                  label: const Text('一键复制'),
                ),
              ),
              PopupMenuButton<String>(
                tooltip: '本机设备操作',
                color: AppPalette.surface,
                onSelected: (value) {
                  if (value == 'toggle') {
                    onToggleConnection();
                  }
                },
                itemBuilder: (context) => [
                  PopupMenuItem(
                    value: 'toggle',
                    enabled: !connecting,
                    child: Row(
                      children: [
                        Icon(
                          connected
                              ? Icons.cloud_off_outlined
                              : Icons.cloud_upload_outlined,
                          size: 18,
                        ),
                        const SizedBox(width: 10),
                        Text(connected ? '下线' : '上线'),
                      ],
                    ),
                  ),
                ],
                icon: const Icon(
                  Icons.more_horiz_rounded,
                  color: AppPalette.textOnDark,
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          _FieldColumns(
            key: const Key('local-device-fields'),
            children: [
              _DeviceValueField(
                dark: true,
                label: '本机识别码',
                value: deviceId == null ? '—' : _formatDeviceId(deviceId!),
                onCopy: deviceId == null
                    ? null
                    : () => _copy(context, deviceId!, '本机识别码已复制'),
              ),
              _DeviceValueField(
                dark: true,
                label: '链接密钥',
                value: linkKey == null ? '—' : _formatLinkKey(linkKey!),
                onCopy: linkKey == null
                    ? null
                    : () => _copy(context, linkKey!, '链接密钥已复制'),
              ),
            ],
          ),
          if (status != null && status!.isNotEmpty) ...[
            const SizedBox(height: 15),
            Row(
              children: [
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: connecting
                        ? AppPalette.warning
                        : AppPalette.textOnDarkMuted,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    status!,
                    style: const TextStyle(
                      color: AppPalette.textOnDarkMuted,
                      fontSize: 11.5,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _ConnectDeviceCard extends StatelessWidget {
  const _ConnectDeviceCard({
    required this.deviceId,
    required this.linkKey,
    required this.enabled,
    required this.status,
    required this.error,
    required this.onConnect,
  });

  final TextEditingController deviceId;
  final TextEditingController linkKey;
  final bool enabled;
  final String? status;
  final String? error;
  final VoidCallback onConnect;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: AppPalette.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppPalette.border),
        boxShadow: const [
          BoxShadow(
            color: Color(0x52000000),
            blurRadius: 26,
            offset: Offset(0, 9),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: scheme.primaryContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.add_to_queue_rounded,
                    size: 19,
                    color: scheme.primary,
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '连接远程设备',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        enabled ? '输入对方的本机识别码与链接密钥' : '本机上线后即可发起连接',
                        style: const TextStyle(
                          color: AppPalette.textMuted,
                          fontSize: 11.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            _FieldColumns(
              key: const Key('remote-connect-fields'),
              children: [
                TextField(
                  controller: deviceId,
                  enabled: enabled,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.next,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(9),
                  ],
                  decoration: const InputDecoration(
                    labelText: '被控端 ID',
                    hintText: '请输入 9 位设备 ID',
                    prefixIcon: Icon(Icons.dialpad_rounded),
                  ),
                ),
                TextField(
                  controller: linkKey,
                  enabled: enabled,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) {
                    if (enabled) onConnect();
                  },
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp('[A-Za-z0-9]')),
                    LengthLimitingTextInputFormatter(8),
                  ],
                  decoration: const InputDecoration(
                    labelText: '链接密钥',
                    hintText: '请输入 8 位链接密钥',
                    prefixIcon: Icon(Icons.key_rounded),
                  ),
                ),
              ],
            ),
            if (status != null && !enabled) ...[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: AppPalette.surfaceSubtle,
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Text(
                  status!,
                  style: const TextStyle(
                    color: AppPalette.textSecondary,
                    fontSize: 11.5,
                  ),
                ),
              ),
            ],
            if (error != null) ...[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: AppPalette.danger.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.error_outline_rounded,
                      color: AppPalette.danger,
                      size: 17,
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        error!,
                        style: const TextStyle(
                          color: AppPalette.danger,
                          fontSize: 11.5,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: enabled ? onConnect : null,
                icon: const Icon(Icons.arrow_forward_rounded, size: 19),
                label: const Text('发起远程连接'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FieldColumns extends StatelessWidget {
  const _FieldColumns({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 560) {
          return Column(
            children: [
              for (var index = 0; index < children.length; index++) ...[
                if (index > 0) const SizedBox(height: 12),
                children[index],
              ],
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var index = 0; index < children.length; index++) ...[
              if (index > 0) const SizedBox(width: 14),
              Expanded(child: children[index]),
            ],
          ],
        );
      },
    );
  }
}

class _DeviceValueField extends StatelessWidget {
  const _DeviceValueField({
    required this.label,
    required this.value,
    required this.onCopy,
    this.dark = false,
  });

  final String label;
  final String value;
  final VoidCallback? onCopy;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(15, 12, 7, 12),
      decoration: BoxDecoration(
        color: dark ? Colors.white.withValues(alpha: 0.07) : AppPalette.input,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: dark
              ? Colors.white.withValues(alpha: 0.08)
              : AppPalette.border,
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    color: dark
                        ? AppPalette.textOnDarkMuted
                        : AppPalette.textMuted,
                    fontSize: 11,
                  ),
                ),
                const SizedBox(height: 7),
                SelectableText(
                  value,
                  style: TextStyle(
                    color: dark
                        ? AppPalette.textOnDark
                        : AppPalette.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 1,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: '复制$label',
            onPressed: onCopy,
            style: IconButton.styleFrom(
              foregroundColor: dark
                  ? AppPalette.textOnDarkMuted
                  : AppPalette.textSecondary,
            ),
            icon: const Icon(Icons.copy_rounded, size: 17),
          ),
        ],
      ),
    );
  }
}

class _OnlineDevicesCard extends StatelessWidget {
  const _OnlineDevicesCard({
    required this.devices,
    required this.online,
    required this.onRefresh,
    required this.onPick,
  });

  final List<Map<String, dynamic>> devices;
  final bool online;
  final VoidCallback? onRefresh;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppPalette.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppPalette.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: AppPalette.success.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: const Icon(
                    Icons.devices_other_rounded,
                    color: AppPalette.success,
                    size: 19,
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '在线设备',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        devices.isEmpty
                            ? '同一账号下的设备会显示在这里'
                            : '${devices.length} 台设备在线',
                        style: const TextStyle(
                          color: AppPalette.textMuted,
                          fontSize: 11.5,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: '刷新在线设备',
                  onPressed: online ? onRefresh : null,
                  icon: const Icon(Icons.refresh_rounded, size: 20),
                ),
              ],
            ),
            if (!online || devices.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 18),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 20,
                  ),
                  decoration: BoxDecoration(
                    color: AppPalette.surfaceSubtle,
                    borderRadius: BorderRadius.circular(15),
                    border: Border.all(color: AppPalette.border),
                  ),
                  child: Column(
                    children: [
                      Icon(
                        online
                            ? Icons.devices_other_outlined
                            : Icons.cloud_off_outlined,
                        color: AppPalette.textMuted,
                        size: 26,
                      ),
                      const SizedBox(height: 9),
                      Text(
                        online ? '暂无其他在线设备' : '本机上线后可查看其他在线设备',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: AppPalette.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Column(
                  children: devices.map((device) {
                    final id = device['device_id']?.toString() ?? '';
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      decoration: BoxDecoration(
                        color: AppPalette.surfaceSubtle,
                        borderRadius: BorderRadius.circular(15),
                        border: Border.all(color: AppPalette.border),
                      ),
                      child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 13,
                          vertical: 3,
                        ),
                        leading: Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: AppPalette.surface,
                            borderRadius: BorderRadius.circular(11),
                          ),
                          child: const Icon(
                            Icons.computer_rounded,
                            size: 19,
                            color: AppPalette.textSecondary,
                          ),
                        ),
                        title: Text(
                          device['display_name']?.toString() ?? '未知设备',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: Text(
                          _formatDeviceId(id),
                          style: const TextStyle(
                            color: AppPalette.textMuted,
                            fontSize: 10.5,
                            letterSpacing: 0.2,
                          ),
                        ),
                        trailing: TextButton(
                          onPressed: id.isEmpty ? null : () => onPick(id),
                          child: const Text('选择'),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

String _formatDeviceId(String value) {
  final normalized = value.replaceAll(RegExp(r'\s+'), '');
  if (normalized.length != 9) return value;
  return '${normalized.substring(0, 3)} ${normalized.substring(3, 6)} '
      '${normalized.substring(6)}';
}

String _formatLinkKey(String value) {
  final normalized = value.replaceAll(RegExp(r'\s+'), '');
  if (normalized.length != 8) return value;
  return '${normalized.substring(0, 4)} ${normalized.substring(4)}';
}

void _copy(BuildContext context, String value, String message) {
  Clipboard.setData(ClipboardData(text: value));
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}

class ServerRemoteView extends StatefulWidget {
  const ServerRemoteView({
    super.key,
    required this.renderer,
    required this.status,
    required this.ready,
    required this.screens,
    required this.inputFocus,
    required this.sendControl,
    required this.onClose,
  });

  final RTCVideoRenderer? renderer;
  final ValueListenable<String> status;
  final ValueListenable<bool> ready;
  final ValueListenable<HostScreenState> screens;
  final ValueListenable<bool> inputFocus;
  final Future<void> Function(ControlInput input) sendControl;
  final Future<void> Function() onClose;

  @override
  State<ServerRemoteView> createState() => _ServerRemoteViewState();
}

class _ServerRemoteViewState extends State<ServerRemoteView> {
  final _focus = FocusNode();
  final _keyboardFocus = FocusNode();
  final _keyboardController = TextEditingController();
  int _buttons = 0;
  bool _viewMode = false;
  bool _keyboardVisible = false;
  double _scale = 1;
  Offset _pan = Offset.zero;
  Size _viewportSize = Size.zero;
  Size _videoSize = Size.zero;
  double _gestureStartScale = 1;
  Offset _gestureStartFocal = Offset.zero;
  Offset _gestureContentPoint = Offset.zero;

  @override
  void initState() {
    super.initState();
    widget.inputFocus.addListener(_onInputFocusChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(SessionOrientationControl.lockPortrait());
    });
  }

  @override
  void dispose() {
    widget.inputFocus.removeListener(_onInputFocusChanged);
    _focus.dispose();
    _keyboardFocus.dispose();
    _keyboardController.dispose();
    unawaited(SessionOrientationControl.lockPortrait());
    super.dispose();
  }

  Offset _videoTopLeft(double scale, Offset pan) {
    return Offset(
      (_viewportSize.width - _videoSize.width * scale) / 2 + pan.dx,
      (_viewportSize.height - _videoSize.height * scale) / 2 + pan.dy,
    );
  }

  Offset _clampPan(double scale, Offset pan) {
    final maxX = ((_videoSize.width * scale - _viewportSize.width) / 2).clamp(
      0.0,
      double.infinity,
    );
    final maxY = ((_videoSize.height * scale - _viewportSize.height) / 2).clamp(
      0.0,
      double.infinity,
    );
    return Offset(pan.dx.clamp(-maxX, maxX), pan.dy.clamp(-maxY, maxY));
  }

  void _setZoomAround(double scale, Offset focal) {
    final target = scale.clamp(1.0, 4.0);
    if (_videoSize.isEmpty || _viewportSize.isEmpty) {
      setState(() => _scale = target);
      return;
    }
    if (target <= 1.001) {
      setState(() {
        _scale = 1;
        _pan = Offset.zero;
      });
      return;
    }
    final previousTopLeft = _videoTopLeft(_scale, _pan);
    final contentPoint = Offset(
      (focal.dx - previousTopLeft.dx) / _scale,
      (focal.dy - previousTopLeft.dy) / _scale,
    );
    final centeredTopLeft = Offset(
      (_viewportSize.width - _videoSize.width * target) / 2,
      (_viewportSize.height - _videoSize.height * target) / 2,
    );
    final nextPan = _clampPan(
      target,
      Offset(
        focal.dx - contentPoint.dx * target - centeredTopLeft.dx,
        focal.dy - contentPoint.dy * target - centeredTopLeft.dy,
      ),
    );
    setState(() {
      _scale = target;
      _pan = nextPan;
    });
  }

  void _setZoom(double scale) {
    _setZoomAround(scale, _viewportSize.center(Offset.zero));
  }

  void _handleScaleStart(ScaleStartDetails details) {
    if (!_viewMode || _videoSize.isEmpty) return;
    _gestureStartScale = _scale;
    _gestureStartFocal = details.localFocalPoint;
    final topLeft = _videoTopLeft(_scale, _pan);
    _gestureContentPoint = Offset(
      (_gestureStartFocal.dx - topLeft.dx) / _scale,
      (_gestureStartFocal.dy - topLeft.dy) / _scale,
    );
  }

  void _handleScaleUpdate(ScaleUpdateDetails details) {
    if (!_viewMode || _videoSize.isEmpty) return;
    final target = (_gestureStartScale * details.scale).clamp(1.0, 4.0);
    if (target <= 1.001) {
      setState(() {
        _scale = 1;
        _pan = Offset.zero;
      });
      return;
    }
    final centeredTopLeft = Offset(
      (_viewportSize.width - _videoSize.width * target) / 2,
      (_viewportSize.height - _videoSize.height * target) / 2,
    );
    final nextPan = _clampPan(
      target,
      Offset(
        details.localFocalPoint.dx -
            _gestureContentPoint.dx * target -
            centeredTopLeft.dx,
        details.localFocalPoint.dy -
            _gestureContentPoint.dy * target -
            centeredTopLeft.dy,
      ),
    );
    setState(() {
      _scale = target;
      _pan = nextPan;
    });
  }

  void _resetZoom() {
    setState(() {
      _scale = 1;
      _pan = Offset.zero;
    });
  }

  void _toggleViewMode() {
    setState(() {
      _viewMode = !_viewMode;
      _buttons = 0;
    });
  }

  void _send(
    Offset position,
    Size size,
    ControlInputKind kind, [
    int value = 0,
  ]) {
    if (_viewMode) return;
    final normalized = _normalized(position, size);
    unawaited(
      widget.sendControl(
        ControlInput(
          kind: kind,
          x: normalized.$1,
          y: normalized.$2,
          value: value,
        ),
      ),
    );
  }

  void _applyButtonChanges(int currentButtons, Offset position, Size size) {
    if (_viewMode) return;
    final normalized = _normalized(position, size);
    const mappings = [
      (mask: kPrimaryMouseButton, button: 1),
      (mask: kSecondaryMouseButton, button: 2),
      (mask: kTertiaryButton, button: 3),
    ];
    for (final mapping in mappings) {
      final wasDown = _buttons & mapping.mask != 0;
      final isDown = currentButtons & mapping.mask != 0;
      if (wasDown == isDown) continue;
      unawaited(
        widget.sendControl(
          ControlInput(
            kind: ControlInputKind.mouseButton,
            flags: isDown ? 1 : 0,
            x: normalized.$1,
            y: normalized.$2,
            value: mapping.button,
          ),
        ),
      );
    }
    _buttons = currentButtons;
  }

  (int, int) _normalized(Offset position, Size size) {
    final x = (position.dx / size.width * 65535).round().clamp(0, 65535);
    final y = (position.dy / size.height * 65535).round().clamp(0, 65535);
    return (x, y);
  }

  Widget _buildInteractiveVideo(
    RTCVideoRenderer renderer,
    Size interactionSize,
  ) {
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerHover: (event) => _send(
        event.localPosition,
        interactionSize,
        ControlInputKind.mouseMove,
      ),
      onPointerMove: (event) {
        _send(event.localPosition, interactionSize, ControlInputKind.mouseMove);
        _applyButtonChanges(
          event.buttons == 0 ? _buttons : event.buttons,
          event.localPosition,
          interactionSize,
        );
      },
      onPointerDown: (event) {
        _focus.requestFocus();
        _send(event.localPosition, interactionSize, ControlInputKind.mouseMove);
        _applyButtonChanges(
          event.buttons == 0 ? kPrimaryMouseButton : event.buttons,
          event.localPosition,
          interactionSize,
        );
      },
      onPointerUp: (event) =>
          _applyButtonChanges(0, event.localPosition, interactionSize),
      onPointerCancel: (event) =>
          _applyButtonChanges(0, event.localPosition, interactionSize),
      onPointerSignal: (event) {
        if (event is PointerScrollEvent) {
          _send(
            event.localPosition,
            interactionSize,
            ControlInputKind.mouseWheel,
            event.scrollDelta.dy > 0 ? -120 : 120,
          );
        }
      },
      child: RTCVideoView(
        renderer,
        objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitContain,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final renderer = widget.renderer;
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) unawaited(widget.onClose());
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: renderer == null
            ? const Center(child: CircularProgressIndicator())
            : Stack(
                fit: StackFit.expand,
                children: [
                  _buildRemoteSurface(renderer),
                  if (_viewMode) _buildZoomControls(),
                  _buildStatsPill(),
                  _buildKeyboardBar(),
                  _buildTopControls(context),
                ],
              ),
      ),
    );
  }

  Widget _buildRemoteSurface(RTCVideoRenderer renderer) {
    return ValueListenableBuilder<bool>(
      valueListenable: widget.ready,
      builder: (context, ready, _) => ValueListenableBuilder<String>(
        valueListenable: widget.status,
        builder: (context, status, _) {
          if (!ready) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircularProgressIndicator(),
                  const SizedBox(height: 16),
                  Text(
                    status,
                    style: const TextStyle(color: AppPalette.textSecondary),
                  ),
                ],
              ),
            );
          }
          return ValueListenableBuilder<RTCVideoValue>(
            valueListenable: renderer,
            builder: (context, video, _) => LayoutBuilder(
              builder: (context, constraints) {
                _viewportSize = constraints.biggest;
                final aspect = video.width > 0 && video.height > 0
                    ? video.width / video.height
                    : 16 / 9;
                var width = constraints.maxWidth;
                var height = width / aspect;
                if (height > constraints.maxHeight) {
                  height = constraints.maxHeight;
                  width = height * aspect;
                }
                final videoSize = Size(width, height);
                _viewportSize = constraints.biggest;
                _videoSize = videoSize;
                final scaledSize = Size(
                  videoSize.width * _scale,
                  videoSize.height * _scale,
                );
                final topLeft = _videoTopLeft(_scale, _pan);
                if (!_viewMode && _scale <= 1.001) {
                  return Focus(
                    autofocus: true,
                    focusNode: _focus,
                    onKeyEvent: (node, event) {
                      final key = event.logicalKey.keyLabel;
                      final code = key.length == 1
                          ? key.toUpperCase().codeUnitAt(0)
                          : null;
                      if (code == null) return KeyEventResult.ignored;
                      unawaited(
                        widget.sendControl(
                          ControlInput(
                            kind: ControlInputKind.keyboard,
                            flags: event is KeyUpEvent ? 0 : 1,
                            value: code,
                          ),
                        ),
                      );
                      return KeyEventResult.handled;
                    },
                    child: Center(
                      child: SizedBox(
                        width: videoSize.width,
                        height: videoSize.height,
                        child: _buildInteractiveVideo(renderer, videoSize),
                      ),
                    ),
                  );
                }
                return Focus(
                  autofocus: true,
                  focusNode: _focus,
                  onKeyEvent: (node, event) {
                    final key = event.logicalKey.keyLabel;
                    final code = key.length == 1
                        ? key.toUpperCase().codeUnitAt(0)
                        : null;
                    if (code == null) return KeyEventResult.ignored;
                    unawaited(
                      widget.sendControl(
                        ControlInput(
                          kind: ControlInputKind.keyboard,
                          flags: event is KeyUpEvent ? 0 : 1,
                          value: code,
                        ),
                      ),
                    );
                    return KeyEventResult.handled;
                  },
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onDoubleTap: _viewMode ? _resetZoom : null,
                    onScaleStart: _viewMode ? _handleScaleStart : null,
                    onScaleUpdate: _viewMode ? _handleScaleUpdate : null,
                    child: ClipRect(
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Positioned(
                            left: topLeft.dx,
                            top: topLeft.dy,
                            width: scaledSize.width,
                            height: scaledSize.height,
                            child: _buildInteractiveVideo(renderer, scaledSize),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }

  Widget _buildTopControls(BuildContext context) {
    return Positioned(
      left: 0,
      right: 0,
      top: 0,
      child: SafeArea(
        bottom: false,
        minimum: const EdgeInsets.fromLTRB(10, 8, 10, 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _FloatingIconButton(
              tooltip: '关闭远程会话',
              icon: Icons.close_rounded,
              danger: true,
              onPressed: () async {
                await widget.onClose();
                if (context.mounted) Navigator.pop(context);
              },
            ),
            const SizedBox(width: 8),
            _FloatingIconButton(
              tooltip: '键盘',
              icon: Icons.keyboard_rounded,
              selected: _keyboardVisible,
              onPressed: _toggleKeyboard,
            ),
            const Spacer(),
            if (_viewMode) ...[
              const _ModePill(label: '缩放浏览'),
              const SizedBox(width: 8),
            ],
            _FloatingIconButton(
              tooltip: _viewMode ? '返回远程控制' : '进入缩放浏览',
              icon: _viewMode
                  ? Icons.touch_app_rounded
                  : Icons.zoom_out_map_rounded,
              selected: _viewMode,
              onPressed: _toggleViewMode,
            ),
            ValueListenableBuilder<HostScreenState>(
              valueListenable: widget.screens,
              builder: (context, screenState, _) {
                if (screenState.screens.length <= 1) {
                  return const SizedBox.shrink();
                }
                return _FloatingControlSurface(
                  child: HostScreenSelector(
                    state: screenState,
                    onSelected: (index) => unawaited(
                      widget.sendControl(
                        ControlInput(
                          kind: ControlInputKind.monitorSwitch,
                          value: index,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
            if (SessionOrientationControl.supportsManualRotation)
              const _FloatingControlSurface(child: SessionOrientationButton()),
          ],
        ),
      ),
    );
  }

  void _onInputFocusChanged() {
    if (widget.inputFocus.value) {
      _openKeyboard();
    } else {
      _closeKeyboard();
    }
  }

  void _openKeyboard() {
    if (_keyboardVisible) return;
    setState(() => _keyboardVisible = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _keyboardFocus.requestFocus();
    });
  }

  void _closeKeyboard() {
    if (!_keyboardVisible) return;
    setState(() => _keyboardVisible = false);
    _keyboardFocus.unfocus();
  }

  void _toggleKeyboard() {
    if (_keyboardVisible) {
      _closeKeyboard();
    } else {
      _openKeyboard();
    }
  }

  void _hideKeyboard() => _closeKeyboard();

  Future<void> _sendText(String text) async {
    for (final unit in text.codeUnits) {
      await widget.sendControl(
        ControlInput(
          kind: ControlInputKind.keyboard,
          flags: kControlInputUnicodeKey | 1,
          value: unit,
        ),
      );
      await widget.sendControl(
        ControlInput(
          kind: ControlInputKind.keyboard,
          flags: kControlInputUnicodeKey,
          value: unit,
        ),
      );
    }
  }

  Future<void> _submitKeyboardText(String text) async {
    if (text.isEmpty) return;
    await _sendText(text);
    await _sendEnterKey();
    _keyboardController.clear();
  }

  Future<void> _sendEnterKey() async {
    await widget.sendControl(
      ControlInput(
        kind: ControlInputKind.keyboard,
        flags: 1,
        value: 0x0D,
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 24));
    await widget.sendControl(
      ControlInput(
        kind: ControlInputKind.keyboard,
        value: 0x0D,
      ),
    );
  }

  Widget _buildKeyboardBar() {
    if (!_keyboardVisible) return const SizedBox.shrink();
    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: Material(
        color: const Color(0xF2222222),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _keyboardController,
                  focusNode: _keyboardFocus,
                  autofocus: true,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (text) =>
                      unawaited(_submitKeyboardText(text)),
                  style: const TextStyle(color: Colors.white, fontSize: 14),
                  decoration: InputDecoration(
                    hintText: '输入文字，发送到电脑',
                    isDense: true,
                    filled: true,
                    fillColor: Colors.white10,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: '收起键盘',
                onPressed: _hideKeyboard,
                icon: const Icon(Icons.keyboard_hide_rounded),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStatsPill() {
    if (_keyboardVisible) return const SizedBox.shrink();
    return Positioned(
      left: 12,
      bottom: 12,
      child: SafeArea(
        top: false,
        child: ValueListenableBuilder<bool>(
          valueListenable: widget.ready,
          builder: (context, ready, _) {
            if (!ready) return const SizedBox.shrink();
            if (!AppSettingsController.instance.value.showSessionStats) {
              return const SizedBox.shrink();
            }
            return ValueListenableBuilder<String>(
              valueListenable: widget.status,
              builder: (context, status, _) => status.isEmpty
                  ? const SizedBox.shrink()
                  : _StatusPill(text: status),
            );
          },
        ),
      ),
    );
  }

  Widget _buildZoomControls() {
    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.only(bottom: 12),
        child: Center(
          child: Container(
            height: 50,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.76),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.white12),
              boxShadow: const [
                BoxShadow(color: Colors.black54, blurRadius: 18),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: '缩小',
                  onPressed: _scale > 1.001
                      ? () => _setZoom(_scale - 0.5)
                      : null,
                  icon: const Icon(Icons.remove_rounded),
                ),
                SizedBox(
                  width: 58,
                  child: Text(
                    '${(_scale * 100).round()}%',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: '放大',
                  onPressed: _scale < 3.999
                      ? () => _setZoom(_scale + 0.5)
                      : null,
                  icon: const Icon(Icons.add_rounded),
                ),
                const SizedBox(
                  height: 24,
                  child: VerticalDivider(color: Colors.white24),
                ),
                IconButton(
                  tooltip: '恢复 100%',
                  onPressed: _scale > 1.001 ? () => _setZoom(1) : null,
                  icon: const Icon(Icons.fit_screen_rounded),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FloatingIconButton extends StatelessWidget {
  const _FloatingIconButton({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
    this.selected = false,
    this.danger = false,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;
  final bool selected;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: danger
            ? const Color(0xFFC53B42).withValues(alpha: 0.9)
            : selected
            ? scheme.primary.withValues(alpha: 0.92)
            : Colors.black.withValues(alpha: 0.62),
        shape: const CircleBorder(),
        child: InkWell(
          onTap: onPressed,
          customBorder: const CircleBorder(),
          child: SizedBox(
            width: 46,
            height: 46,
            child: Icon(icon, color: Colors.white, size: 21),
          ),
        ),
      ),
    );
  }
}

class _FloatingControlSurface extends StatelessWidget {
  const _FloatingControlSurface({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 46,
      height: 46,
      margin: const EdgeInsets.only(left: 8),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.62),
        shape: BoxShape.circle,
      ),
      child: IconTheme(
        data: const IconThemeData(color: Colors.white, size: 21),
        child: Center(child: child),
      ),
    );
  }
}

class _ModePill extends StatelessWidget {
  const _ModePill({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 34,
      padding: const EdgeInsets.symmetric(horizontal: 11),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.82),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: Colors.white24),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.pinch_rounded, color: Colors.white, size: 15),
          const SizedBox(width: 5),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(maxWidth: 260),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.58),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(color: Colors.white, fontSize: 10.5),
      ),
    );
  }
}

import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter_webrtc/flutter_webrtc.dart' hide MessageType;

import '../core/protocol.dart';
import '../platform/windows_displays.dart';
import '../platform/windows_text_input_probe.dart';
import '../settings/app_settings.dart';
import 'adaptive_media_controller.dart';
import 'ice_config.dart';

typedef MediaSignalSender = Future<void> Function(
  MessageType type,
  Map<String, Object?> payload,
);

class HostMediaSession {
  HostMediaSession({
    required this.sendSignal,
    this.onControlInput,
    this.onDisplayChanged,
  }) {
    AppSettingsController.instance.addListener(_onSettingsChanged);
  }

  final MediaSignalSender sendSignal;
  final void Function(ControlInput input)? onControlInput;
  final void Function(WindowsDisplay display)? onDisplayChanged;
  RTCPeerConnection? _peer;
  RTCDataChannel? _controlChannel;
  MediaStream? _screen;
  RTCRtpSender? _videoSender;
  List<_HostScreen> _hostScreens = const [];
  int _selectedScreenIndex = 0;
  AdaptiveMediaController? _adaptiveMedia;
  ReceiverMediaFeedback? _receiverFeedback;
  DateTime? _receiverFeedbackAt;
  Timer? _statsTimer;
  WindowsTextInputProbe? _focusProbe;
  Timer? _focusTimer;
  bool _lastInputFocus = false;
  bool _inputFocusReady = false;
  Future<void> _parameterWrite = Future<void>.value();
  Future<void> _screenSwitch = Future<void>.value();
  double _scaleResolutionDownBy = 1;
  bool _connected = false;
  bool _closed = false;

  bool get connected => _connected;

  void _onSettingsChanged() {
    _adaptiveMedia = null;
    final peer = _peer;
    if (peer != null) unawaited(_configureVideoSender(peer));
  }

  Future<void> start() async {
    await WebRTC.initialize(
      options: const {'zeroPlayoutDelay': true, 'enableWARP': true},
    );
    final sources = await desktopCapturer.getSources(
      types: [SourceType.Screen],
      thumbnailSize: ThumbnailSize(480, 270),
    );
    if (sources.isEmpty) {
      throw StateError('No Windows desktop capture source was found.');
    }
    _hostScreens = _buildHostScreens(sources, WindowsDisplays.list());
    final initialScreen = _hostScreens.first;
    _screen = await _openScreen(initialScreen.source);
    onDisplayChanged?.call(initialScreen.display);

    final peer = await createPeerConnection({
      'iceServers': loadIceServers(),
      'sdpSemantics': 'unified-plan',
    });
    _peer = peer;
    peer.onIceCandidate = (candidate) {
      final value = candidate.candidate;
      if (value == null || _closed) return;
      unawaited(
        sendSignal(MessageType.mediaIce, {
          'candidate': value,
          'sdpMid': candidate.sdpMid,
          'sdpMLineIndex': candidate.sdpMLineIndex,
        }),
      );
    };
    peer.onConnectionState = (state) {
      _connected =
          state == RTCPeerConnectionState.RTCPeerConnectionStateConnected;
    };

    _videoSender = await peer.addTrack(
      _screen!.getVideoTracks().first,
      _screen!,
    );
    final controlChannel = await peer.createDataChannel(
      'control',
      RTCDataChannelInit()
        ..ordered = true
        ..binaryType = 'binary',
    );
    _controlChannel = controlChannel;
    controlChannel.onDataChannelState = (state) {
      if (state == RTCDataChannelState.RTCDataChannelOpen) {
        unawaited(_sendScreenState());
      }
    };
    controlChannel.onMessage = (message) {
      if (!message.isBinary) return;
      try {
        final input = ControlInput.decode(message.binary);
        if (input.kind == ControlInputKind.monitorSwitch) {
          _requestScreenSwitch(input.value);
          return;
        }
        onControlInput?.call(input);
      } on Object {
        // Ignore malformed control messages instead of dropping the session.
      }
    };

    await _preferH264(peer);
    await _configureVideoSender(peer);
    final offer = await peer.createOffer();
    await peer.setLocalDescription(offer);
    final local = await peer.getLocalDescription();
    await sendSignal(MessageType.mediaOffer, {
      'sdp': local?.sdp,
      'type': local?.type ?? 'offer',
    });
    _statsTimer?.cancel();
    _statsTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => unawaited(_pollOutboundStats()),
    );
    if (Platform.isWindows) {
      unawaited(_startInputFocusProbe());
    }
  }

  Future<MediaStream> _openScreen(DesktopCapturerSource source) async {
    final settings = AppSettingsController.instance.value;
    final stream = await navigator.mediaDevices.getDisplayMedia(
      <String, dynamic>{
        'video': {
          'deviceId': {'exact': source.id},
          'mandatory': {
            'frameRate': settings.maxFps.toDouble(),
            'maxFrameRate': settings.maxFps.toDouble(),
            'width': _captureWidth,
            'height': _captureHeight,
            'maxWidth': _captureWidth,
            'maxHeight': _captureHeight,
          },
        },
        'audio': false,
      },
    );
    final videoTrack = stream.getVideoTracks().first;
    final captureWidth = _number(videoTrack.getSettings()['width']);
    _scaleResolutionDownBy = captureWidth > _captureWidth
        ? (captureWidth / _captureWidth).clamp(1, 4).toDouble()
        : 1;
    return stream;
  }

  List<_HostScreen> _buildHostScreens(
    List<DesktopCapturerSource> sources,
    List<WindowsDisplay> displays,
  ) {
    final screens = sources
        .where((source) => source.type == SourceType.Screen)
        .toList();
    if (screens.isEmpty || displays.isEmpty) {
      throw StateError('No capturable Windows display was found.');
    }
    screens.sort((a, b) {
      final aIndex = _screenNameIndex(a.name);
      final bIndex = _screenNameIndex(b.name);
      if (aIndex != bIndex) return aIndex.compareTo(bIndex);
      return a.name.compareTo(b.name);
    });
    return [
      for (var index = 0; index < screens.length; index++)
        _HostScreen(
          source: screens[index],
          display: displays[index % displays.length],
          index: index,
        ),
    ];
  }

  int _screenNameIndex(String name) {
    final match = RegExp(
      r'^screen\s*(\d+)$',
      caseSensitive: false,
    ).firstMatch(name.trim());
    return int.tryParse(match?.group(1) ?? '') ?? 10000;
  }

  Future<void> _switchScreen(int index) async {
    if (_closed) return;
    if (index < 0) {
      await _sendScreenState();
      return;
    }
    if (index >= _hostScreens.length) return;
    if (index == _selectedScreenIndex) {
      await _sendScreenState();
      return;
    }
    final sender = _videoSender;
    if (sender == null) return;
    final next = _hostScreens[index];
    final nextStream = await _openScreen(next.source);
    final previous = _screen;
    try {
      await sender.replaceTrack(nextStream.getVideoTracks().first);
      _screen = nextStream;
      _selectedScreenIndex = index;
      onDisplayChanged?.call(next.display);
      await _configureVideoSender(_peer!);
      await _sendScreenState();
      for (final track in previous?.getTracks() ?? const <MediaStreamTrack>[]) {
        await track.stop();
      }
      await previous?.dispose();
    } on Object {
      for (final track in nextStream.getTracks()) {
        await track.stop();
      }
      await nextStream.dispose();
      rethrow;
    }
  }

  void _requestScreenSwitch(int index) {
    _screenSwitch = _screenSwitch.then((_) => _switchScreen(index)).catchError((
      Object _,
    ) {
      // Keep the current screen active when a switch fails.
    });
  }

  Future<void> _sendScreenState() async {
    final channel = _controlChannel;
    if (channel?.state != RTCDataChannelState.RTCDataChannelOpen) return;
    final screens = [
      for (final screen in _hostScreens)
        HostScreenInfo(
          index: screen.index,
          name: screen.source.name,
          x: screen.display.left,
          y: screen.display.top,
          width: screen.display.width,
          height: screen.display.height,
          primary: screen.display.primary,
        ),
    ];
    await channel!.send(
      RTCDataChannelMessage.fromBinary(
        encodeHostScreenState(
          HostScreenState(
            screens: screens,
            selectedIndex: _selectedScreenIndex,
          ),
        ),
      ),
    );
  }

  Future<void> _preferH264(RTCPeerConnection peer) async {
    try {
      final capabilities = await getRtpSenderCapabilities('video');
      final h264 =
          capabilities.codecs
              ?.where((codec) => codec.mimeType.toLowerCase().contains('h264'))
              .toList() ??
          const [];
      if (h264.isEmpty) return;
      final transceivers = await peer.getTransceivers();
      for (final transceiver in transceivers) {
        if (transceiver.receiver.track?.kind == 'video' ||
            transceiver.sender.track?.kind == 'video') {
          await transceiver.setCodecPreferences(h264);
        }
      }
    } on Object {
      // WebRTC will negotiate another available video codec.
    }
  }

  Future<void> _configureVideoSender(RTCPeerConnection peer) async {
    final settings = AppSettingsController.instance.value;
    final target = settings.adaptiveMedia
        ? (_adaptiveMedia ??= AdaptiveMediaController(
            configuredBitrateKbps: settings.maxBitrateKbps,
            configuredFps: settings.maxFps,
          )).current
        : AdaptiveMediaTarget(
            bitrateKbps: settings.maxBitrateKbps,
            fps: settings.maxFps,
            quality: MediaLinkQuality.high,
          );
    await _applySenderTarget(peer, target);
  }

  Future<void> _applySenderTarget(
    RTCPeerConnection peer,
    AdaptiveMediaTarget target,
  ) {
    final write = _parameterWrite.then((_) async {
      if (_closed || !identical(peer, _peer)) return;
      final senders = await peer.getSenders();
      for (final sender in senders) {
        if (sender.track?.kind != 'video') continue;
        final parameters = sender.parameters;
        final encodings = parameters.encodings;
        if (encodings != null && encodings.isNotEmpty) {
          parameters.degradationPreference =
              RTCDegradationPreference.MAINTAIN_FRAMERATE;
          encodings.first
            ..maxBitrate = target.bitrateKbps * 1000
            ..maxFramerate = target.fps
            ..scaleResolutionDownBy = _scaleResolutionDownBy;
        }
        await sender.setParameters(parameters);
      }
    });
    _parameterWrite = write.catchError((Object _) {
      // A simultaneous renegotiation can reject setParameters. The next
      // telemetry tick retries with the latest target.
    });
    return _parameterWrite;
  }

  void applyReceiverFeedback(ReceiverMediaFeedback feedback) {
    _receiverFeedback = feedback;
    _receiverFeedbackAt = DateTime.now();
    if (AppSettingsController.instance.value.adaptiveMedia) {
      unawaited(_pollOutboundStats());
    }
  }

  Future<void> _pollOutboundStats() async {
    final peer = _peer;
    if (_closed || peer == null) return;
    final settings = AppSettingsController.instance.value;

    final feedbackAt = _receiverFeedbackAt;
    final feedback =
        feedbackAt != null &&
            DateTime.now().difference(feedbackAt) < const Duration(seconds: 5)
        ? _receiverFeedback
        : null;
    var rttMs = feedback?.rttMs ?? 0;
    var packetLossPercent = feedback?.packetLossPercent ?? 0;
    var jitterMs = feedback?.jitterMs ?? 0;
    var deliveredFps = feedback?.deliveredFps ?? 0;
    var availableBitrateKbps = 0.0;
    try {
      final reports = await peer.getStats();
      for (final report in reports) {
        final values = report.values;
        switch (report.type) {
          case 'remote-inbound-rtp':
            if (values['kind']?.toString() != 'video' || feedback != null) {
              continue;
            }
            final fractionLost = _number(values['fractionLost']);
            rttMs = _number(values['roundTripTime']) * 1000;
            packetLossPercent = fractionLost * 100;
            jitterMs = _number(values['jitter']) * 1000;
          case 'candidate-pair':
            final selected = values['selected'] == true;
            final state = values['state']?.toString();
            if (!selected && state != 'succeeded') continue;
            if (feedback == null) {
              rttMs = _number(values['currentRoundTripTime']) * 1000;
            }
            final available =
                _number(values['availableOutgoingBitrate']) / 1000;
            if (available > 0) availableBitrateKbps = available;
          case 'outbound-rtp':
            if (values['kind']?.toString() != 'video') continue;
            if (deliveredFps <= 0) {
              deliveredFps = _number(values['framesPerSecond']);
            }
          default:
            break;
        }
      }
    } on Object {
      // Telemetry is best-effort and must never interrupt the media session.
      return;
    }

    final AdaptiveMediaTarget target;
    if (settings.adaptiveMedia) {
      final controller = _adaptiveMedia ??= AdaptiveMediaController(
        configuredBitrateKbps: settings.maxBitrateKbps,
        configuredFps: settings.maxFps,
      );
      target = controller.update(
        MediaLinkSample(
          rttMs: rttMs,
          packetLossPercent: packetLossPercent,
          jitterMs: jitterMs,
          availableBitrateKbps: availableBitrateKbps,
          deliveredFps: deliveredFps,
        ),
      );
    } else {
      target = AdaptiveMediaTarget(
        bitrateKbps: settings.maxBitrateKbps,
        fps: settings.maxFps,
        quality: MediaLinkQuality.high,
      );
    }
    await _applySenderTarget(peer, target);
  }

  double _number(Object? value) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '') ?? 0;
  }

  int get _captureWidth =>
      switch (AppSettingsController.instance.value.quality) {
        VideoQuality.smooth => 1280,
        VideoQuality.balanced => 1600,
        VideoQuality.high => 1920,
      };

  int get _captureHeight =>
      switch (AppSettingsController.instance.value.quality) {
        VideoQuality.smooth => 720,
        VideoQuality.balanced => 900,
        VideoQuality.high => 1080,
      };

  Future<void> applyAnswer(Map<String, dynamic> payload) async {
    final sdp = payload['sdp'] as String?;
    if (sdp == null || _peer == null) return;
    await _peer!.setRemoteDescription(
      RTCSessionDescription(sdp, payload['type'] as String? ?? 'answer'),
    );
  }

  Future<void> addRemoteCandidate(Map<String, dynamic> payload) async {
    final candidate = payload['candidate'] as String?;
    if (candidate == null || _peer == null) return;
    await _peer!.addCandidate(
      RTCIceCandidate(
        candidate,
        payload['sdpMid'] as String?,
        payload['sdpMLineIndex'] as int?,
      ),
    );
  }

  Future<void> _startInputFocusProbe() async {
    try {
      final probe = WindowsTextInputProbe();
      await probe.start();
      _focusProbe = probe;
      _focusTimer = Timer.periodic(
        const Duration(milliseconds: 400),
        (_) => unawaited(_pollInputFocus()),
      );
    } on Object {
      _focusProbe = null;
    }
  }

  Future<void> _pollInputFocus() async {
    final probe = _focusProbe;
    if (probe == null || _closed) return;
    final focused = await probe.isTextInputFocused();
    if (_inputFocusReady && focused == _lastInputFocus) return;
    _inputFocusReady = true;
    _lastInputFocus = focused;
    await _sendInputFocus(focused);
  }

  Future<void> _sendInputFocus(bool focused) async {
    final channel = _controlChannel;
    if (channel?.state != RTCDataChannelState.RTCDataChannelOpen) return;
    await channel!.send(
      RTCDataChannelMessage.fromBinary(encodeHostInputFocus(focused)),
    );
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _statsTimer?.cancel();
    _statsTimer = null;
    _focusTimer?.cancel();
    _focusTimer = null;
    await _focusProbe?.stop();
    _focusProbe = null;
    AppSettingsController.instance.removeListener(_onSettingsChanged);
    await _controlChannel?.close();
    _controlChannel = null;
    _videoSender = null;
    _hostScreens = const [];
    for (final track in _screen?.getTracks() ?? const <MediaStreamTrack>[]) {
      await track.stop();
    }
    await _screen?.dispose();
    _screen = null;
    await _peer?.close();
    await _peer?.dispose();
    _peer = null;
    _connected = false;
  }
}

class _HostScreen {
  const _HostScreen({
    required this.source,
    required this.display,
    required this.index,
  });

  final DesktopCapturerSource source;
  final WindowsDisplay display;
  final int index;
}

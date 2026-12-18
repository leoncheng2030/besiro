import 'dart:async';

import 'package:flutter_webrtc/flutter_webrtc.dart' hide MessageType;

import '../core/protocol.dart';
import 'adaptive_media_controller.dart';
import 'ice_config.dart';

typedef ControllerMediaSignalSender = Future<void> Function(
  MessageType type,
  Map<String, Object?> payload,
);

class ControllerMediaMetrics {
  const ControllerMediaMetrics({
    required this.fps,
    required this.codec,
    required this.rttMs,
    required this.jitterBufferMs,
    required this.bitrateKbps,
    required this.packetLossPercent,
    required this.quality,
  });

  final double fps;
  final String codec;
  final double rttMs;
  final double jitterBufferMs;
  final double bitrateKbps;
  final double packetLossPercent;
  final MediaLinkQuality quality;
}

class ControllerMediaSession {
  ControllerMediaSession({
    required this.sendSignal,
    required this.onRendererReady,
    required this.onStats,
    this.onScreensChanged,
    this.onInputFocusChanged,
  });

  final ControllerMediaSignalSender sendSignal;
  final void Function(RTCVideoRenderer renderer) onRendererReady;
  final void Function(ControllerMediaMetrics metrics) onStats;
  final void Function(HostScreenState state)? onScreensChanged;
  final void Function(bool focused)? onInputFocusChanged;
  final RTCVideoRenderer renderer = RTCVideoRenderer();

  RTCPeerConnection? _peer;
  RTCDataChannel? _controlChannel;
  final _pendingCandidates = <RTCIceCandidate>[];
  bool _hasRemoteDescription = false;
  bool _closed = false;
  Timer? _statsTimer;
  int? _lastBytesReceived;
  DateTime? _lastStatsAt;
  int? _lastPacketsLost;
  int? _lastPacketsReceived;

  Future<void> initialize() async {
    await WebRTC.initialize(
      options: const {'zeroPlayoutDelay': true, 'enableWARP': true},
    );
    await renderer.initialize();
  }

  Future<void> applyOffer(Map<String, dynamic> payload) async {
    final sdp = payload['sdp'] as String?;
    if (sdp == null) return;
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
    peer.onAddStream = (stream) => _attachRemoteStream(stream);
    peer.onTrack = (event) {
      if (event.streams.isNotEmpty) {
        _attachRemoteStream(event.streams.first);
        return;
      }
      if (event.track.kind != 'video') return;
      unawaited(() async {
        final stream = await createLocalMediaStream('remote-video');
        await stream.addTrack(event.track);
        _attachRemoteStream(stream);
      }());
    };
    peer.onDataChannel = (channel) {
      if (channel.label != 'control') return;
      _controlChannel = channel;
      channel.onMessage = (message) {
        if (!message.isBinary) return;
        final payload = message.binary;
        final state = decodeHostScreenState(payload);
        if (state != null) {
          onScreensChanged?.call(state);
          return;
        }
        final focused = decodeHostInputFocus(payload);
        if (focused != null) onInputFocusChanged?.call(focused);
      };
      channel.onDataChannelState = (state) {
        if (state == RTCDataChannelState.RTCDataChannelOpen) {
          unawaited(_requestScreenState());
        }
      };
      if (channel.state == RTCDataChannelState.RTCDataChannelOpen) {
        unawaited(_requestScreenState());
      }
    };

    await peer.setRemoteDescription(
      RTCSessionDescription(sdp, payload['type'] as String? ?? 'offer'),
    );
    _hasRemoteDescription = true;
    for (final candidate in _pendingCandidates) {
      await peer.addCandidate(candidate);
    }
    _pendingCandidates.clear();

    final answer = await peer.createAnswer({
      'mandatory': {'OfferToReceiveVideo': true},
      'optional': <Object>[],
    });
    await peer.setLocalDescription(answer);
    final local = await peer.getLocalDescription();
    await sendSignal(MessageType.mediaAnswer, {
      'sdp': local?.sdp,
      'type': local?.type ?? 'answer',
    });
    _statsTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => unawaited(_pollStats()),
    );
  }

  void _attachRemoteStream(MediaStream stream) {
    if (_closed) return;
    renderer.srcObject = stream;
    onRendererReady(renderer);
  }

  Future<void> _pollStats() async {
    final peer = _peer;
    final stream = renderer.srcObject;
    if (peer == null || stream == null) return;
    final tracks = stream.getVideoTracks();
    if (tracks.isEmpty) return;
    try {
      final reports = await peer.getStats(tracks.first);
      double fps = 0;
      double jitterMs = 0;
      double networkJitterMs = 0;
      double rttMs = 0;
      String codec = '';
      String? videoCodecId;
      int? bytesReceived;
      int? packetsLost;
      int? packetsReceived;
      var fractionLostPercent = 0.0;
      var packetLossPercent = 0.0;
      for (final report in reports) {
        final values = report.values;
        if (report.type == 'inbound-rtp') {
          final kind = values['kind']?.toString();
          if (kind != null && kind != 'video') continue;
          fps = _number(values['framesPerSecond']);
          videoCodecId = values['codecId']?.toString();
          bytesReceived = _integer(values['bytesReceived']);
          final delay = _number(values['jitterBufferDelay']);
          final emitted = _number(values['jitterBufferEmittedCount']);
          if (emitted > 0) jitterMs = delay / emitted * 1000;
          networkJitterMs = _number(values['jitter']) * 1000;
          packetsLost = _integer(values['packetsLost'])?.abs();
          packetsReceived = _integer(values['packetsReceived']);
          fractionLostPercent = _number(values['fractionLost']) * 100;
        } else if (report.type == 'candidate-pair') {
          final selected = values['selected'] == true;
          final state = values['state']?.toString();
          if (selected || state == 'succeeded') {
            final rtt = _number(values['currentRoundTripTime']);
            if (rtt > 0) rttMs = rtt * 1000;
          }
        }
      }
      final lostNow = packetsLost;
      final receivedNow = packetsReceived;
      if (lostNow != null && receivedNow != null) {
        final lostDelta = _lastPacketsLost == null
            ? lostNow
            : lostNow - _lastPacketsLost!;
        final receivedDelta = _lastPacketsReceived == null
            ? receivedNow
            : receivedNow - _lastPacketsReceived!;
        final total = lostDelta + receivedDelta;
        if (total > 0) {
          packetLossPercent = lostDelta.clamp(0, total) * 100 / total;
        }
        _lastPacketsLost = lostNow;
        _lastPacketsReceived = receivedNow;
      }
      if (fractionLostPercent > 0) {
        packetLossPercent = fractionLostPercent;
      }
      if (videoCodecId != null) {
        for (final report in reports) {
          if (report.id != videoCodecId) continue;
          final mime = report.values['mimeType']?.toString();
          if (mime != null) {
            codec = mime.replaceFirst('video/', '').toUpperCase();
          }
          break;
        }
      }
      final now = DateTime.now();
      var bitrateKbps = 0.0;
      if (bytesReceived != null &&
          _lastBytesReceived != null &&
          _lastStatsAt != null) {
        final seconds = now.difference(_lastStatsAt!).inMilliseconds / 1000;
        final byteDelta = bytesReceived - _lastBytesReceived!;
        if (seconds > 0 && byteDelta >= 0) {
          bitrateKbps = byteDelta * 8 / seconds / 1000;
        }
      }
      if (bytesReceived != null) _lastBytesReceived = bytesReceived;
      _lastStatsAt = now;
      final quality = classifyMediaLink(
        MediaLinkSample(
          rttMs: rttMs,
          packetLossPercent: packetLossPercent,
          jitterMs: networkJitterMs,
          deliveredFps: fps,
        ),
      );
      onStats(
        ControllerMediaMetrics(
          fps: fps,
          codec: codec,
          rttMs: rttMs,
          jitterBufferMs: jitterMs,
          bitrateKbps: bitrateKbps,
          packetLossPercent: packetLossPercent,
          quality: quality,
        ),
      );
      await sendSignal(
        MessageType.mediaFeedback,
        ReceiverMediaFeedback(
          rttMs: rttMs,
          packetLossPercent: packetLossPercent,
          jitterMs: networkJitterMs,
          deliveredFps: fps,
          bitrateKbps: bitrateKbps,
        ).toJson(),
      );
    } on Object {
      // Statistics are diagnostic and must not interrupt media playback.
    }
  }

  double _number(Object? value) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '') ?? 0;
  }

  int? _integer(Object? value) {
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '');
  }

  Future<void> addRemoteCandidate(Map<String, dynamic> payload) async {
    final value = payload['candidate'] as String?;
    if (value == null) return;
    final candidate = RTCIceCandidate(
      value,
      payload['sdpMid'] as String?,
      payload['sdpMLineIndex'] as int?,
    );
    if (!_hasRemoteDescription || _peer == null) {
      _pendingCandidates.add(candidate);
      return;
    }
    await _peer!.addCandidate(candidate);
  }

  Future<void> sendControl(ControlInput input) async {
    final channel = _controlChannel;
    if (channel?.state != RTCDataChannelState.RTCDataChannelOpen) return;
    await channel!.send(RTCDataChannelMessage.fromBinary(input.encode()));
  }

  Future<void> _requestScreenState() async {
    final channel = _controlChannel;
    if (channel?.state != RTCDataChannelState.RTCDataChannelOpen) return;
    await channel!.send(
      RTCDataChannelMessage.fromBinary(
        const ControlInput(
          kind: ControlInputKind.monitorSwitch,
          value: -1,
        ).encode(),
      ),
    );
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _statsTimer?.cancel();
    _statsTimer = null;
    _lastPacketsLost = null;
    _lastPacketsReceived = null;
    await _controlChannel?.close();
    _controlChannel = null;
    renderer.srcObject = null;
    await _peer?.close();
    await _peer?.dispose();
    _peer = null;
    await renderer.dispose();
  }
}

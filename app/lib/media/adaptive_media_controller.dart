import 'dart:math';

enum MediaLinkQuality { constrained, balanced, high }

extension MediaLinkQualityInfo on MediaLinkQuality {
  String get label => switch (this) {
    MediaLinkQuality.constrained => '弱网保护',
    MediaLinkQuality.balanced => '均衡',
    MediaLinkQuality.high => '高清',
  };
}

class ReceiverMediaFeedback {
  const ReceiverMediaFeedback({
    required this.rttMs,
    required this.packetLossPercent,
    required this.jitterMs,
    required this.deliveredFps,
    required this.bitrateKbps,
  });

  final double rttMs;
  final double packetLossPercent;
  final double jitterMs;
  final double deliveredFps;
  final double bitrateKbps;

  Map<String, Object> toJson() => {
    'rttMs': rttMs,
    'packetLossPercent': packetLossPercent,
    'jitterMs': jitterMs,
    'deliveredFps': deliveredFps,
    'bitrateKbps': bitrateKbps,
  };

  static ReceiverMediaFeedback fromJson(Map<String, dynamic> json) {
    return ReceiverMediaFeedback(
      rttMs: _nonNegativeDouble(json['rttMs']),
      packetLossPercent: _nonNegativeDouble(json['packetLossPercent'])
          .clamp(0, 100),
      jitterMs: _nonNegativeDouble(json['jitterMs']),
      deliveredFps: _nonNegativeDouble(json['deliveredFps']),
      bitrateKbps: _nonNegativeDouble(json['bitrateKbps']),
    );
  }
}

class MediaLinkSample {
  const MediaLinkSample({
    this.rttMs = 0,
    this.packetLossPercent = 0,
    this.jitterMs = 0,
    this.availableBitrateKbps = 0,
    this.deliveredFps = 0,
  });

  final double rttMs;
  final double packetLossPercent;
  final double jitterMs;
  final double availableBitrateKbps;
  final double deliveredFps;

  bool get hasNetworkSignal =>
      rttMs > 0 ||
      packetLossPercent > 0 ||
      jitterMs > 0 ||
      availableBitrateKbps > 0;

  MediaLinkSample copyWith({
    double? rttMs,
    double? packetLossPercent,
    double? jitterMs,
    double? availableBitrateKbps,
    double? deliveredFps,
  }) {
    return MediaLinkSample(
      rttMs: rttMs ?? this.rttMs,
      packetLossPercent: packetLossPercent ?? this.packetLossPercent,
      jitterMs: jitterMs ?? this.jitterMs,
      availableBitrateKbps: availableBitrateKbps ?? this.availableBitrateKbps,
      deliveredFps: deliveredFps ?? this.deliveredFps,
    );
  }
}

class AdaptiveMediaTarget {
  const AdaptiveMediaTarget({
    required this.bitrateKbps,
    required this.fps,
    required this.quality,
  });

  final int bitrateKbps;
  final int fps;
  final MediaLinkQuality quality;
}

/// Converts receiver and sender telemetry into a conservative low-latency
/// target. Bitrate reacts immediately to congestion; recovery is deliberately
/// slower to avoid oscillation.
class AdaptiveMediaController {
  AdaptiveMediaController({
    required int configuredBitrateKbps,
    required int configuredFps,
  }) : _configuredBitrateKbps = configuredBitrateKbps,
       _configuredFps = configuredFps,
       _currentBitrateKbps = max(1, (configuredBitrateKbps * 0.8).round()),
       _currentFps = configuredFps;

  final int _configuredBitrateKbps;
  final int _configuredFps;
  int _currentBitrateKbps;
  int _currentFps;
  int _healthySamples = 0;

  AdaptiveMediaTarget get current => AdaptiveMediaTarget(
    bitrateKbps: _currentBitrateKbps,
    fps: _currentFps,
    quality: _qualityForCurrentTarget(),
  );

  AdaptiveMediaTarget update(MediaLinkSample sample) {
    final quality = classifyMediaLink(sample);
    var targetBitrate = switch (quality) {
      MediaLinkQuality.constrained => max(
        256,
        (_configuredBitrateKbps * 0.4).round(),
      ),
      MediaLinkQuality.balanced => max(
        384,
        (_configuredBitrateKbps * 0.72).round(),
      ),
      MediaLinkQuality.high => _configuredBitrateKbps,
    };
    var targetFps = switch (quality) {
      MediaLinkQuality.constrained => min(_configuredFps, 15),
      MediaLinkQuality.balanced => min(_configuredFps, 24),
      MediaLinkQuality.high => _configuredFps,
    };

    if (quality == MediaLinkQuality.constrained &&
        (sample.packetLossPercent >= 18 ||
            sample.rttMs >= 300 ||
            sample.jitterMs >= 100)) {
      targetBitrate = max(160, (_configuredBitrateKbps * 0.25).round());
      targetFps = min(_configuredFps, 12);
    }

    if (sample.availableBitrateKbps > 0) {
      final usable = max(128, (sample.availableBitrateKbps * 0.82).round());
      targetBitrate = min(targetBitrate, usable);
    }

    targetBitrate = targetBitrate.clamp(128, _configuredBitrateKbps);
    targetFps = targetFps.clamp(1, _configuredFps);

    if (targetBitrate < _currentBitrateKbps) {
      _currentBitrateKbps = targetBitrate;
      _healthySamples = 0;
    } else if (targetBitrate > _currentBitrateKbps) {
      _healthySamples++;
      if (_healthySamples >= 2) {
        final recoveryStep = max(32, (_currentBitrateKbps * 0.18).round());
        _currentBitrateKbps = min(
          targetBitrate,
          _currentBitrateKbps + recoveryStep,
        );
      }
    } else {
      _healthySamples = min(3, _healthySamples + 1);
    }

    if (targetFps < _currentFps) {
      _currentFps = targetFps;
    } else if (targetFps > _currentFps && quality == MediaLinkQuality.high) {
      _currentFps = min(targetFps, _currentFps + 3);
    }

    return current;
  }

  MediaLinkQuality _qualityForCurrentTarget() {
    final bitrateRatio = _currentBitrateKbps / _configuredBitrateKbps;
    final fpsRatio = _currentFps / _configuredFps;
    if (bitrateRatio < 0.55 || fpsRatio < 0.65) {
      return MediaLinkQuality.constrained;
    }
    if (bitrateRatio < 0.9 || fpsRatio < 0.95) {
      return MediaLinkQuality.balanced;
    }
    return MediaLinkQuality.high;
  }
}

MediaLinkQuality classifyMediaLink(MediaLinkSample sample) {
  if (!sample.hasNetworkSignal && sample.deliveredFps <= 0) {
    return MediaLinkQuality.balanced;
  }
  if (sample.packetLossPercent >= 8 ||
      sample.rttMs >= 180 ||
      sample.jitterMs >= 60) {
    return MediaLinkQuality.constrained;
  }
  if (sample.packetLossPercent >= 2.5 ||
      sample.rttMs >= 90 ||
      sample.jitterMs >= 25) {
    return MediaLinkQuality.balanced;
  }
  if (sample.packetLossPercent <= 0.8 &&
      sample.rttMs <= 65 &&
      sample.jitterMs <= 15) {
    return MediaLinkQuality.high;
  }
  return MediaLinkQuality.balanced;
}

double _nonNegativeDouble(Object? value) {
  final parsed = value is num
      ? value.toDouble()
      : double.tryParse(value?.toString() ?? '') ?? 0;
  return parsed.isFinite ? max(0, parsed) : 0;
}

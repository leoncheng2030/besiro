import 'package:flutter_test/flutter_test.dart';
import 'package:besiro/media/adaptive_media_controller.dart';

void main() {
  test('classifies packet loss and latency into conservative profiles', () {
    expect(
      classifyMediaLink(
        const MediaLinkSample(rttMs: 35, packetLossPercent: 0.2),
      ),
      MediaLinkQuality.high,
    );
    expect(
      classifyMediaLink(
        const MediaLinkSample(rttMs: 120, packetLossPercent: 0.2),
      ),
      MediaLinkQuality.balanced,
    );
    expect(
      classifyMediaLink(
        const MediaLinkSample(rttMs: 220, packetLossPercent: 12),
      ),
      MediaLinkQuality.constrained,
    );
  });

  test('bitrate drops immediately and recovers gradually', () {
    final controller = AdaptiveMediaController(
      configuredBitrateKbps: 5000,
      configuredFps: 30,
    );

    final congested = controller.update(
      const MediaLinkSample(rttMs: 210, packetLossPercent: 14, jitterMs: 15),
    );
    expect(congested.bitrateKbps, 2000);
    expect(congested.fps, 15);
    expect(congested.quality, MediaLinkQuality.constrained);

    final recoveredOnce = controller.update(
      const MediaLinkSample(rttMs: 30, packetLossPercent: 0.1),
    );
    expect(recoveredOnce.bitrateKbps, 2000);

    final recoveredTwice = controller.update(
      const MediaLinkSample(rttMs: 30, packetLossPercent: 0.1),
    );
    expect(recoveredTwice.bitrateKbps, greaterThan(2000));
    expect(recoveredTwice.bitrateKbps, lessThan(5000));
    expect(recoveredTwice.quality, MediaLinkQuality.constrained);
  });

  test('available bandwidth caps the target', () {
    final controller = AdaptiveMediaController(
      configuredBitrateKbps: 8000,
      configuredFps: 30,
    );

    final target = controller.update(
      const MediaLinkSample(
        rttMs: 25,
        packetLossPercent: 0,
        availableBitrateKbps: 2500,
      ),
    );

    expect(target.bitrateKbps, lessThanOrEqualTo(2050));
    expect(target.fps, 30);
  });

  test('receiver feedback validates and round trips', () {
    final feedback = ReceiverMediaFeedback.fromJson({
      'rttMs': 48.5,
      'packetLossPercent': 3.25,
      'jitterMs': 12,
      'deliveredFps': 24,
      'bitrateKbps': 1800,
    });

    expect(feedback.rttMs, 48.5);
    expect(feedback.packetLossPercent, 3.25);
    expect(ReceiverMediaFeedback.fromJson(feedback.toJson()).deliveredFps, 24);
  });
}

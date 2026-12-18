import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const _CaptureProbe());
}

class _CaptureProbe extends StatefulWidget {
  const _CaptureProbe();

  @override
  State<_CaptureProbe> createState() => _CaptureProbeState();
}

class _CaptureProbeState extends State<_CaptureProbe> {
  String _status = 'starting';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _run());
  }

  Future<void> _run() async {
    try {
      await WebRTC.initialize();
      final sources = await desktopCapturer.getSources(
        types: [SourceType.Screen],
        thumbnailSize: ThumbnailSize(480, 270),
      );
      if (sources.isEmpty) throw StateError('No screen source');
      final stream = await navigator.mediaDevices.getDisplayMedia({
        'video': {
          'deviceId': {'exact': sources.first.id},
          'mandatory': {
            'frameRate': 30.0,
            'maxFrameRate': 30.0,
            'width': 1920,
            'height': 1080,
            'maxWidth': 1920,
            'maxHeight': 1080,
          },
        },
        'audio': false,
      });
      final track = stream.getVideoTracks().first;
      final settings = track.getSettings();
      await Future<void>.delayed(const Duration(seconds: 2));
      final frame = await track.captureFrame();
      final output = File(
        [
          Directory.current.path,
          'data',
          'host_capture_probe.png',
        ].join(Platform.pathSeparator),
      );
      await output.parent.create(recursive: true);
      await output.writeAsBytes(frame.asUint8List(), flush: true);
      _status = 'settings=$settings bytes=${frame.lengthInBytes}';
      stdout.writeln(_status);
      await stream.dispose();
    } on Object catch (error) {
      _status = 'error=$error';
      stderr.writeln(_status);
    }
    if (mounted) setState(() {});
    await Future<void>.delayed(const Duration(seconds: 1));
    exit(_status.startsWith('error=') ? 1 : 0);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: Scaffold(body: Center(child: Text(_status))),
    );
  }
}

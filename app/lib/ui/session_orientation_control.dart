import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class SessionOrientationControl {
  const SessionOrientationControl._();

  static bool get supportsManualRotation =>
      Platform.isAndroid || Platform.operatingSystem == 'ohos';

  static Future<void> toggle(BuildContext context) async {
    if (!supportsManualRotation) return;
    await SystemChrome.setPreferredOrientations([
      MediaQuery.orientationOf(context) == Orientation.landscape
          ? DeviceOrientation.portraitUp
          : DeviceOrientation.landscapeLeft,
    ]);
    await HapticFeedback.selectionClick();
  }

  static Future<void> lockPortrait() async {
    if (!supportsManualRotation) return;
    await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  }
}

class SessionOrientationButton extends StatelessWidget {
  const SessionOrientationButton({super.key});

  @override
  Widget build(BuildContext context) {
    if (!SessionOrientationControl.supportsManualRotation) {
      return const SizedBox.shrink();
    }
    return IconButton(
      tooltip: MediaQuery.orientationOf(context) == Orientation.landscape
          ? '切换为竖屏'
          : '切换为横屏',
      onPressed: () => SessionOrientationControl.toggle(context),
      icon: const Icon(Icons.screen_rotation_outlined),
    );
  }
}

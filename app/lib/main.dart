import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:logger/logger.dart';

import 'app.dart';
import 'platform/windows_window.dart';
import 'settings/app_settings.dart';
import 'signaling/user_session.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final webrtcLog = Platform.environment['BESIRO_WEBRTC_LOG'] ??
      Platform.environment['RC_WEBRTC_LOG'];
  if (webrtcLog == '1') {
    final logFile = File(
      '${Directory.systemTemp.path}${Platform.pathSeparator}besiro-webrtc.log',
    );
    // The HarmonyOS WebRTC fork exposes Helper but not the Windows-only
    // setLogger extension. Dispatch dynamically so one main entrypoint can
    // build for both platforms.
    (Helper as dynamic).setLogger(
      Logger(
        filter: ProductionFilter(),
        output: FileOutput(file: logFile, overrideExisting: true),
      ),
      'info',
    );
  }
  await AppSettingsController.initialize();
  await UserSessionController.initialize();
  if (Platform.isWindows) {
    final startupEnabled = await WindowsWindow.isStartupEnabled();
    if (startupEnabled != null &&
        startupEnabled !=
            AppSettingsController.instance.value.launchAtStartup) {
      await AppSettingsController.instance.update(
        AppSettingsController.instance.value.copyWith(
          launchAtStartup: startupEnabled,
        ),
      );
    }
  }
  if (Platform.isAndroid || Platform.operatingSystem == 'ohos') {
    await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  }
  runApp(const BesiroApp());
}

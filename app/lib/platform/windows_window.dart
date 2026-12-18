import 'dart:io';

import 'package:flutter/services.dart';

class WindowsWindow {
  static const _channel = MethodChannel('besiro/window');

  static Future<bool?> isStartupEnabled() async {
    if (!Platform.isWindows) return null;
    try {
      return await _channel.invokeMethod<bool>('getStartupEnabled');
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  static Future<bool> setStartupEnabled(bool enabled) async {
    if (!Platform.isWindows) return true;
    try {
      await _channel.invokeMethod<void>('setStartupEnabled', enabled);
      return true;
    } on MissingPluginException {
      // Widget and unit tests do not load the Windows runner channel.
      return true;
    } on PlatformException {
      return false;
    }
  }
}

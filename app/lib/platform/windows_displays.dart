import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';

class WindowsDisplay {
  const WindowsDisplay({
    required this.deviceName,
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
    required this.primary,
  });

  final String deviceName;
  final int left;
  final int top;
  final int right;
  final int bottom;
  final bool primary;

  int get width => right - left;
  int get height => bottom - top;
}

class WindowsDisplays {
  const WindowsDisplays._();

  static List<WindowsDisplay> list() {
    if (!Platform.isWindows) {
      throw UnsupportedError(
        'Display enumeration is only available on Windows.',
      );
    }

    final displays = <WindowsDisplay>[];
    final callback = NativeCallable<MONITORENUMPROC>.isolateLocal((
      int monitor,
      int deviceContext,
      Pointer monitorRect,
      int data,
    ) {
      final info = calloc<MONITORINFOEX>();
      try {
        info.ref.monitorInfo.cbSize = sizeOf<MONITORINFOEX>();
        if (GetMonitorInfo(monitor, info.cast<MONITORINFO>()) != 0) {
          final rect = info.ref.monitorInfo.rcMonitor;
          displays.add(
            WindowsDisplay(
              deviceName: info.ref.szDevice,
              left: rect.left,
              top: rect.top,
              right: rect.right,
              bottom: rect.bottom,
              primary: info.ref.monitorInfo.dwFlags & MONITORINFOF_PRIMARY != 0,
            ),
          );
        }
      } finally {
        calloc.free(info);
      }
      return 1;
    }, exceptionalReturn: 0);
    try {
      if (EnumDisplayMonitors(0, nullptr, callback.nativeFunction, 0) == 0) {
        throw StateError('Windows did not report any display monitors.');
      }
    } finally {
      callback.close();
    }

    displays.sort((a, b) {
      if (a.primary != b.primary) return a.primary ? -1 : 1;
      final xComparison = a.left.compareTo(b.left);
      if (xComparison != 0) return xComparison;
      return a.top.compareTo(b.top);
    });
    return displays;
  }
}

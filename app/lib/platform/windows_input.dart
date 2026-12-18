import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';

import '../core/protocol.dart';
import 'windows_displays.dart';

class WindowsInputInjector {
  static const absoluteMouseFlags = MOUSEEVENTF_MOVE | MOUSEEVENTF_ABSOLUTE;

  final Set<int> _pressedKeys = {};
  final Set<int> _pressedButtons = {};
  final String? _tracePath = Platform.environment['BESIRO_INPUT_TRACE'] ??
      Platform.environment['RC_INPUT_TRACE'];
  WindowsDisplay? _targetDisplay;

  void setTargetDisplay(WindowsDisplay display) {
    _targetDisplay = display;
  }

  bool inject(ControlInput input) {
    if (!Platform.isWindows) {
      throw UnsupportedError('Input injection is not implemented yet.');
    }

    final result = switch (input.kind) {
      ControlInputKind.mouseMove => _sendMouseTarget(input.x, input.y),
      ControlInputKind.mouseButton => _injectMouseButton(input),
      ControlInputKind.mouseWheel => _injectMouseWheel(input),
      ControlInputKind.keyboard => _injectKeyboard(input),
      ControlInputKind.monitorSwitch => true,
    };
    if (_tracePath != null && input.kind != ControlInputKind.mouseMove) {
      File(_tracePath).writeAsStringSync(
        '${DateTime.now().toUtc().toIso8601String()} '
        '${input.kind.name} x=${input.x} y=${input.y} '
        'value=${input.value} flags=${input.flags} result=$result\n',
        mode: FileMode.append,
        flush: true,
      );
    }
    return result;
  }

  bool _injectMouseButton(ControlInput input) {
    final button = input.value;
    final flag = switch ((button, input.isDown)) {
      (1, true) => MOUSEEVENTF_LEFTDOWN,
      (1, false) => MOUSEEVENTF_LEFTUP,
      (2, true) => MOUSEEVENTF_RIGHTDOWN,
      (2, false) => MOUSEEVENTF_RIGHTUP,
      (3, true) => MOUSEEVENTF_MIDDLEDOWN,
      (3, false) => MOUSEEVENTF_MIDDLEUP,
      _ => 0,
    };
    if (flag == 0) return false;

    _sendMouseTarget(input.x, input.y);
    if (input.isDown) {
      _pressedButtons.add(button);
    } else {
      _pressedButtons.remove(button);
    }
    return _sendMouse(input.x, input.y, flag);
  }

  bool _injectMouseWheel(ControlInput input) {
    final pointer = calloc<INPUT>();
    try {
      pointer.ref.type = INPUT_MOUSE;
      pointer.ref.mi.mouseData = input.value;
      pointer.ref.mi.dwFlags = MOUSEEVENTF_WHEEL;
      return SendInput(1, pointer, sizeOf<INPUT>()) == 1;
    } finally {
      calloc.free(pointer);
    }
  }

  bool _injectKeyboard(ControlInput input) {
    final key = input.value;
    final unicode = input.flags & kControlInputUnicodeKey != 0;
    final down = input.isDown;
    if (!unicode && down) {
      _pressedKeys.add(key);
    } else if (!unicode) {
      _pressedKeys.remove(key);
    }

    final pointer = calloc<INPUT>();
    try {
      pointer.ref.type = INPUT_KEYBOARD;
      if (unicode) {
        pointer.ref.ki.wScan = key;
        pointer.ref.ki.dwFlags =
            KEYEVENTF_UNICODE | (down ? 0 : KEYEVENTF_KEYUP);
      } else {
        pointer.ref.ki.wVk = key;
        pointer.ref.ki.wScan = MapVirtualKey(key, MAPVK_VK_TO_VSC);
        pointer.ref.ki.dwFlags =
            (_isExtendedKey(key) ? KEYEVENTF_EXTENDEDKEY : 0) |
            (down ? 0 : KEYEVENTF_KEYUP);
      }
      return SendInput(1, pointer, sizeOf<INPUT>()) == 1;
    } finally {
      calloc.free(pointer);
    }
  }

  bool _sendMouse(int x, int y, int flags) {
    final pointer = calloc<INPUT>();
    try {
      pointer.ref.type = INPUT_MOUSE;
      pointer.ref.mi.dx = x;
      pointer.ref.mi.dy = y;
      pointer.ref.mi.dwFlags = flags;
      return SendInput(1, pointer, sizeOf<INPUT>()) == 1;
    } finally {
      calloc.free(pointer);
    }
  }

  bool _sendMouseTarget(int normalizedX, int normalizedY) {
    final display = _targetDisplay;
    if (display == null) {
      return _sendMouse(normalizedX, normalizedY, absoluteMouseFlags);
    }
    return _sendMouse(
      absoluteAxisForDisplay(
        normalized: normalizedX,
        displayStart: display.left,
        displaySize: display.width,
        virtualStart: GetSystemMetrics(SM_XVIRTUALSCREEN),
        virtualSize: GetSystemMetrics(SM_CXVIRTUALSCREEN),
      ),
      absoluteAxisForDisplay(
        normalized: normalizedY,
        displayStart: display.top,
        displaySize: display.height,
        virtualStart: GetSystemMetrics(SM_YVIRTUALSCREEN),
        virtualSize: GetSystemMetrics(SM_CYVIRTUALSCREEN),
      ),
      absoluteMouseFlags | MOUSEEVENTF_VIRTUALDESK,
    );
  }

  static int absoluteAxisForDisplay({
    required int normalized,
    required int displayStart,
    required int displaySize,
    required int virtualStart,
    required int virtualSize,
  }) {
    if (virtualSize <= 1 || displaySize <= 0) return 0;
    final pixel =
        displayStart + normalized.clamp(0, 65535) / 65535 * (displaySize - 1);
    return ((pixel - virtualStart) / (virtualSize - 1) * 65535).round().clamp(
      0,
      65535,
    );
  }

  void releaseAll() {
    for (final key in _pressedKeys.toList()) {
      inject(ControlInput(kind: ControlInputKind.keyboard, value: key));
    }
    for (final button in _pressedButtons.toList()) {
      inject(ControlInput(kind: ControlInputKind.mouseButton, value: button));
    }
    _pressedKeys.clear();
    _pressedButtons.clear();
  }

  bool _isExtendedKey(int virtualKey) {
    return switch (virtualKey) {
      0x21 ||
      0x22 ||
      0x23 ||
      0x24 ||
      0x25 ||
      0x26 ||
      0x27 ||
      0x28 ||
      0x2D ||
      0x2E ||
      0xA3 ||
      0xA5 => true,
      _ => false,
    };
  }
}

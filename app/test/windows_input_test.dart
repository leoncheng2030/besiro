import 'package:flutter_test/flutter_test.dart';
import 'package:besiro/platform/windows_input.dart';
import 'package:besiro/platform/windows_displays.dart';
import 'package:win32/win32.dart';

void main() {
  test('absolute pointer input stays within the primary monitor', () {
    expect(
      WindowsInputInjector.absoluteMouseFlags & MOUSEEVENTF_ABSOLUTE,
      MOUSEEVENTF_ABSOLUTE,
    );
    expect(
      WindowsInputInjector.absoluteMouseFlags & MOUSEEVENTF_VIRTUALDESK,
      0,
    );
  });

  test(
    'selected monitor coordinates are normalized into the virtual desktop',
    () {
      expect(
        WindowsInputInjector.absoluteAxisForDisplay(
          normalized: 0,
          displayStart: 2560,
          displaySize: 2560,
          virtualStart: 0,
          virtualSize: 5120,
        ),
        closeTo(32774, 1),
      );
      expect(
        WindowsInputInjector.absoluteAxisForDisplay(
          normalized: 65535,
          displayStart: 2560,
          displaySize: 2560,
          virtualStart: 0,
          virtualSize: 5120,
        ),
        65535,
      );
    },
  );

  test('Windows exposes physical monitor rectangles', () {
    final displays = WindowsDisplays.list();

    expect(displays, isNotEmpty);
    expect(displays.where((display) => display.primary), hasLength(1));
    expect(displays.first.width, greaterThan(0));
    expect(displays.first.height, greaterThan(0));
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:besiro/core/protocol.dart';

void main() {
  test('control input round trips', () {
    const input = ControlInput(
      kind: ControlInputKind.mouseButton,
      flags: 1,
      x: 1234,
      y: 5432,
      value: 2,
    );

    final decoded = ControlInput.decode(input.encode());

    expect(decoded.kind, ControlInputKind.mouseButton);
    expect(decoded.isDown, isTrue);
    expect(decoded.x, 1234);
    expect(decoded.y, 5432);
    expect(decoded.value, 2);
  });

  test('media feedback has a stable message code', () {
    expect(MessageType.mediaFeedback.code, 14);
    expect(MessageType.fromCode(14), MessageType.mediaFeedback);
  });

  test('monitor switch input round trips', () {
    const input = ControlInput(kind: ControlInputKind.monitorSwitch, value: 1);

    final decoded = ControlInput.decode(input.encode());

    expect(decoded.kind, ControlInputKind.monitorSwitch);
    expect(decoded.value, 1);
  });

  test('host screen list round trips', () {
    const state = HostScreenState(
      selectedIndex: 1,
      screens: [
        HostScreenInfo(
          index: 0,
          name: 'Screen 1',
          x: 0,
          y: 0,
          width: 2560,
          height: 1440,
          primary: true,
        ),
        HostScreenInfo(
          index: 1,
          name: 'Screen 2',
          x: 2560,
          y: 157,
          width: 2560,
          height: 1440,
          primary: false,
        ),
      ],
    );

    final decoded = decodeHostScreenState(encodeHostScreenState(state));

    expect(decoded, isNotNull);
    expect(decoded!.selectedIndex, 1);
    expect(decoded.screens, hasLength(2));
    expect(decoded.screens.last.x, 2560);
    expect(decoded.screens.last.primary, isFalse);
  });
}

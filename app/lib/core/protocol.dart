import 'dart:convert';
import 'dart:typed_data';

enum MessageType {
  mediaOffer(11),
  mediaAnswer(12),
  mediaIce(13),
  mediaFeedback(14);

  const MessageType(this.code);
  final int code;

  static MessageType? fromCode(int code) {
    for (final type in values) {
      if (type.code == code) return type;
    }
    return null;
  }
}

Uint8List encodeJsonMap(Map<String, Object?> value) =>
    Uint8List.fromList(utf8.encode(jsonEncode(value)));

enum ControlInputKind {
  mouseMove(1),
  mouseButton(2),
  mouseWheel(3),
  keyboard(4),
  monitorSwitch(5);

  const ControlInputKind(this.code);
  final int code;

  static ControlInputKind? fromCode(int code) {
    for (final type in values) {
      if (type.code == code) return type;
    }
    return null;
  }
}

/// When set in [ControlInput.flags], the keyboard event carries a UTF-16 code
/// unit in [ControlInput.value] and must be injected with KEYEVENTF_UNICODE
/// instead of a Windows virtual-key code.
const int kControlInputUnicodeKey = 2;

class ControlInput {
  const ControlInput({
    required this.kind,
    this.flags = 0,
    this.x = 0,
    this.y = 0,
    this.value = 0,
  });

  final ControlInputKind kind;
  final int flags;
  final int x;
  final int y;
  final int value;

  bool get isDown => flags & 1 != 0;

  Uint8List encode() {
    final payload = Uint8List(12);
    final data = ByteData.sublistView(payload);
    payload[0] = kind.code;
    payload[1] = flags;
    data.setUint16(2, x.clamp(0, 65535), Endian.little);
    data.setUint16(4, y.clamp(0, 65535), Endian.little);
    data.setInt32(8, value, Endian.little);
    return payload;
  }

  static ControlInput decode(Uint8List payload) {
    if (payload.length != 12) {
      throw const FormatException('Invalid control input payload.');
    }
    final kind = ControlInputKind.fromCode(payload[0]);
    if (kind == null) {
      throw FormatException('Unknown control event ${payload[0]}.');
    }
    final data = ByteData.sublistView(payload);
    return ControlInput(
      kind: kind,
      flags: payload[1],
      x: data.getUint16(2, Endian.little),
      y: data.getUint16(4, Endian.little),
      value: data.getInt32(8, Endian.little),
    );
  }
}

class HostScreenInfo {
  const HostScreenInfo({
    required this.index,
    required this.name,
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    required this.primary,
  });

  final int index;
  final String name;
  final int x;
  final int y;
  final int width;
  final int height;
  final bool primary;

  String get sizeLabel => '$width×$height';
  String get displayLabel => '$name${primary ? ' · 主屏' : ''}';

  Map<String, Object?> toJson() => {
    'index': index,
    'name': name,
    'x': x,
    'y': y,
    'width': width,
    'height': height,
    'primary': primary,
  };

  factory HostScreenInfo.fromJson(Map<String, dynamic> json) {
    return HostScreenInfo(
      index: (json['index'] as num?)?.toInt() ?? 0,
      name: json['name']?.toString() ?? '显示器',
      x: (json['x'] as num?)?.toInt() ?? 0,
      y: (json['y'] as num?)?.toInt() ?? 0,
      width: (json['width'] as num?)?.toInt() ?? 0,
      height: (json['height'] as num?)?.toInt() ?? 0,
      primary: json['primary'] == true,
    );
  }
}

class HostScreenState {
  const HostScreenState({required this.screens, required this.selectedIndex});

  final List<HostScreenInfo> screens;
  final int selectedIndex;

  HostScreenInfo? get selected {
    for (final screen in screens) {
      if (screen.index == selectedIndex) return screen;
    }
    return screens.isEmpty ? null : screens.first;
  }
}

const List<int> _hostScreenMessageMagic = [0x52, 0x43, 0x53, 0x31];
const int _hostScreenMessageType = 1;

Uint8List encodeHostScreenState(HostScreenState state) {
  final json = encodeJsonMap({
    'selected': state.selectedIndex,
    'screens': state.screens.map((screen) => screen.toJson()).toList(),
  });
  final payload = Uint8List(5 + json.length);
  payload.setAll(0, _hostScreenMessageMagic);
  payload[4] = _hostScreenMessageType;
  payload.setAll(5, json);
  return payload;
}

HostScreenState? decodeHostScreenState(Uint8List payload) {
  if (payload.length <= 5 ||
      payload[4] != _hostScreenMessageType ||
      !_hostScreenMessageMagic.indexed.every(
        (entry) => payload[entry.$1] == entry.$2,
      )) {
    return null;
  }
  final decoded = jsonDecode(utf8.decode(payload.sublist(5)));
  if (decoded is! Map<String, dynamic>) return null;
  final rawScreens = decoded['screens'];
  if (rawScreens is! List) return null;
  final screens = rawScreens
      .whereType<Map>()
      .map(
        (screen) => HostScreenInfo.fromJson(Map<String, dynamic>.from(screen)),
      )
      .toList();
  final selected = (decoded['selected'] as num?)?.toInt() ?? 0;
  return HostScreenState(screens: screens, selectedIndex: selected);
}

const int _hostInputFocusMessageType = 2;

Uint8List encodeHostInputFocus(bool focused) {
  final payload = Uint8List(6);
  payload.setAll(0, _hostScreenMessageMagic);
  payload[4] = _hostInputFocusMessageType;
  payload[5] = focused ? 1 : 0;
  return payload;
}

bool? decodeHostInputFocus(Uint8List payload) {
  if (payload.length != 6 ||
      payload[4] != _hostInputFocusMessageType ||
      !_hostScreenMessageMagic.indexed.every(
        (entry) => payload[entry.$1] == entry.$2,
      )) {
    return null;
  }
  return payload[5] != 0;
}

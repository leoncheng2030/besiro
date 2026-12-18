import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'local_store.dart';

enum VideoQuality { smooth, balanced, high }

enum AppAccent { blue, teal, green, violet }

extension VideoQualityInfo on VideoQuality {
  String get label => switch (this) {
    VideoQuality.smooth => '流畅',
    VideoQuality.balanced => '均衡',
    VideoQuality.high => '高清',
  };
}

@immutable
class TrustedController {
  const TrustedController({required this.deviceId, required this.displayName});

  factory TrustedController.fromJson(Map<String, dynamic> json) {
    return TrustedController(
      deviceId: json['device_id']?.toString() ?? '',
      displayName: json['display_name']?.toString() ?? '',
    );
  }

  final String deviceId;
  final String displayName;

  Map<String, String> toJson() => {
    'device_id': deviceId,
    'display_name': displayName,
  };
}

@immutable
class RemoteSettings {
  static const _schemaVersion = 6;
  static const defaultSignalServerUrl = String.fromEnvironment(
    'BESIRO_SIGNALING_URL',
    defaultValue: 'http://127.0.0.1:8000',
  );

  const RemoteSettings({
    this.accent = AppAccent.blue,
    this.quality = VideoQuality.balanced,
    this.maxBitrateKbps = 5000,
    this.maxFps = 60,
    this.adaptiveMedia = true,
    this.showSessionStats = true,
    this.autoAcceptSameAccount = false,
    this.launchAtStartup = false,
    this.trustedControllers = const [],
    this.signalServerUrl = defaultSignalServerUrl,
    this.deviceDisplayName = '',
    this.stunUrls = '',
    this.turnUrls = '',
    this.turnUsername = '',
    this.turnCredential = '',
  });

  final AppAccent accent;
  final VideoQuality quality;
  final int maxBitrateKbps;
  final int maxFps;
  final bool adaptiveMedia;
  final bool showSessionStats;
  final bool autoAcceptSameAccount;
  final bool launchAtStartup;
  final List<TrustedController> trustedControllers;
  final String signalServerUrl;
  final String deviceDisplayName;
  final String stunUrls;
  final String turnUrls;
  final String turnUsername;
  final String turnCredential;

  Map<String, Object?> toJson() => {
    'schemaVersion': _schemaVersion,
    'accent': accent.name,
    'quality': quality.name,
    'maxBitrateKbps': maxBitrateKbps,
    'maxFps': maxFps,
    'adaptiveMedia': adaptiveMedia,
    'showSessionStats': showSessionStats,
    'autoAcceptSameAccount': autoAcceptSameAccount,
    'launchAtStartup': launchAtStartup,
    'trustedControllers': [
      for (final controller in trustedControllers) controller.toJson(),
    ],
    'signalServerUrl': signalServerUrl,
    'deviceDisplayName': deviceDisplayName,
    'stunUrls': stunUrls,
    'turnUrls': turnUrls,
    'turnUsername': turnUsername,
    'turnCredential': turnCredential,
  };

  static RemoteSettings fromJson(Map<String, dynamic> json) {
    final schemaVersion = _positiveInt(json['schemaVersion'], 1);
    final storedMaxFps = _positiveInt(json['maxFps'], 60);
    final accentName = json['accent']?.toString();
    final accent = AppAccent.values.firstWhere(
      (value) => value.name == accentName,
      orElse: () => AppAccent.blue,
    );
    final qualityName = json['quality']?.toString();
    final quality = VideoQuality.values.firstWhere(
      (value) => value.name == qualityName,
      orElse: () => VideoQuality.balanced,
    );
    final trustedControllers = <TrustedController>[];
    final seenTrustedIds = <String>{};
    final rawTrustedControllers = json['trustedControllers'];
    if (rawTrustedControllers is List) {
      for (final raw in rawTrustedControllers) {
        if (raw is! Map) continue;
        final trusted = TrustedController.fromJson(
          Map<String, dynamic>.from(raw),
        );
        if (trusted.deviceId.isEmpty || !seenTrustedIds.add(trusted.deviceId)) {
          continue;
        }
        trustedControllers.add(trusted);
      }
    }
    return RemoteSettings(
      accent: accent,
      quality: quality,
      maxBitrateKbps: _positiveInt(json['maxBitrateKbps'], 5000),
      maxFps: schemaVersion < 2 && storedMaxFps == 30 ? 60 : storedMaxFps,
      adaptiveMedia: json['adaptiveMedia'] as bool? ?? true,
      showSessionStats: json['showSessionStats'] as bool? ?? true,
      autoAcceptSameAccount: json['autoAcceptSameAccount'] as bool? ?? false,
      launchAtStartup: json['launchAtStartup'] as bool? ?? false,
      trustedControllers: List.unmodifiable(trustedControllers),
      signalServerUrl:
          json['signalServerUrl']?.toString() ?? defaultSignalServerUrl,
      deviceDisplayName: json['deviceDisplayName']?.toString() ?? '',
      stunUrls: json['stunUrls']?.toString() ?? '',
      turnUrls: json['turnUrls']?.toString() ?? '',
      turnUsername: json['turnUsername']?.toString() ?? '',
      turnCredential: json['turnCredential']?.toString() ?? '',
    );
  }

  RemoteSettings copyWith({
    AppAccent? accent,
    VideoQuality? quality,
    int? maxBitrateKbps,
    int? maxFps,
    bool? adaptiveMedia,
    bool? showSessionStats,
    bool? autoAcceptSameAccount,
    bool? launchAtStartup,
    List<TrustedController>? trustedControllers,
    String? signalServerUrl,
    String? deviceDisplayName,
    String? stunUrls,
    String? turnUrls,
    String? turnUsername,
    String? turnCredential,
  }) {
    return RemoteSettings(
      accent: accent ?? this.accent,
      quality: quality ?? this.quality,
      maxBitrateKbps: maxBitrateKbps ?? this.maxBitrateKbps,
      maxFps: maxFps ?? this.maxFps,
      adaptiveMedia: adaptiveMedia ?? this.adaptiveMedia,
      showSessionStats: showSessionStats ?? this.showSessionStats,
      autoAcceptSameAccount:
          autoAcceptSameAccount ?? this.autoAcceptSameAccount,
      launchAtStartup: launchAtStartup ?? this.launchAtStartup,
      trustedControllers: List.unmodifiable(
        trustedControllers ?? this.trustedControllers,
      ),
      signalServerUrl: signalServerUrl ?? this.signalServerUrl,
      deviceDisplayName: deviceDisplayName ?? this.deviceDisplayName,
      stunUrls: stunUrls ?? this.stunUrls,
      turnUrls: turnUrls ?? this.turnUrls,
      turnUsername: turnUsername ?? this.turnUsername,
      turnCredential: turnCredential ?? this.turnCredential,
    );
  }

  bool trustsController(String deviceId) {
    return trustedControllers.any(
      (controller) => controller.deviceId == deviceId,
    );
  }

  RemoteSettings withTrustedController(TrustedController controller) {
    if (trustsController(controller.deviceId)) return this;
    return copyWith(trustedControllers: [...trustedControllers, controller]);
  }

  RemoteSettings withoutTrustedController(String deviceId) {
    return copyWith(
      trustedControllers: [
        for (final controller in trustedControllers)
          if (controller.deviceId != deviceId) controller,
      ],
    );
  }

  static int _positiveInt(Object? value, int fallback) {
    final parsed = value is num ? value.toInt() : int.tryParse('$value');
    return parsed != null && parsed > 0 ? parsed : fallback;
  }
}

class AppSettingsController extends ChangeNotifier {
  AppSettingsController._(this._store, this._value);

  static const _storageKey = 'besiro.settings.v1';
  static const _legacyStorageKey = 'rc_remote.settings.v1';
  static AppSettingsController? _instance;

  final KeyValueStore _store;
  RemoteSettings _value;

  static AppSettingsController get instance {
    final value = _instance;
    if (value == null) {
      throw StateError('AppSettingsController has not been initialized.');
    }
    return value;
  }

  RemoteSettings get value => _value;

  static Future<void> initialize({KeyValueStore? store}) async {
    final resolvedStore = store ?? await AppStorage.instance;
    var encoded = await resolvedStore.getString(_storageKey);
    if (encoded == null) {
      encoded = await resolvedStore.getString(_legacyStorageKey);
      if (encoded != null) {
        await resolvedStore.setString(_storageKey, encoded);
        await resolvedStore.remove(_legacyStorageKey);
      }
    }
    var settings = const RemoteSettings();
    if (encoded != null) {
      try {
        final decoded = jsonDecode(encoded);
        if (decoded is Map<String, dynamic>) {
          settings = RemoteSettings.fromJson(decoded);
        }
      } on FormatException {
        // Ignore malformed local settings and keep safe defaults.
      }
    }
    _instance = AppSettingsController._(resolvedStore, settings);
  }

  Future<void> update(RemoteSettings settings) async {
    _value = settings;
    notifyListeners();
    await _store.setString(_storageKey, jsonEncode(settings.toJson()));
  }

  Future<void> reset() => update(const RemoteSettings());
}

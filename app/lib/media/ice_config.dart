import 'dart:io';

import '../settings/app_settings.dart';

List<Map<String, Object>> loadIceServers() {
  final servers = <Map<String, Object>>[];
  final settings = AppSettingsController.instance.value;
  final stunUrls = _splitUrls(
    settings.stunUrls.isNotEmpty
        ? settings.stunUrls
        : _environment('BESIRO_STUN_URLS', 'RC_STUN_URLS'),
  );
  if (stunUrls.isNotEmpty) {
    servers.add({'urls': stunUrls});
  }

  final turnUrls = _splitUrls(
    settings.turnUrls.isNotEmpty
        ? settings.turnUrls
        : _environment('BESIRO_TURN_URLS', 'RC_TURN_URLS'),
  );
  final username = settings.turnUsername.isNotEmpty
      ? settings.turnUsername
      : _environment('BESIRO_TURN_USERNAME', 'RC_TURN_USERNAME');
  final credential = settings.turnCredential.isNotEmpty
      ? settings.turnCredential
      : _environment('BESIRO_TURN_CREDENTIAL', 'RC_TURN_CREDENTIAL');
  if (turnUrls.isNotEmpty) {
    servers.add({
      'urls': turnUrls,
      if (username != null && username.isNotEmpty) 'username': username,
      if (credential != null && credential.isNotEmpty) 'credential': credential,
    });
  }
  return servers;
}

String? _environment(String name, String legacyName) =>
    Platform.environment[name] ?? Platform.environment[legacyName];

List<String> _splitUrls(String? value) {
  if (value == null || value.trim().isEmpty) return const [];
  return value
      .split(',')
      .map((item) => item.trim())
      .where((item) => item.isNotEmpty)
      .toList();
}

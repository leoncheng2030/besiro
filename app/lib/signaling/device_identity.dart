import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';

import '../settings/app_settings.dart';
import '../settings/local_store.dart';

class DeviceIdentity {
  const DeviceIdentity({
    required this.deviceId,
    required this.displayName,
    required this.publicKey,
    required this.privateKey,
    required this.token,
    required this.linkKey,
    required this.serverUrl,
  });

  final String deviceId;
  final String displayName;
  final String publicKey;
  final String privateKey;
  final String token;
  final String linkKey;
  final String serverUrl;
}

class DeviceIdentityStore {
  static const _deviceIdKey = 'besiro.identity.device_id';
  static const _displayNameKey = 'besiro.identity.display_name';
  static const _publicKeyKey = 'besiro.identity.public_key';
  static const _privateKeyKey = 'besiro.identity.private_key';
  static const _tokenKey = 'besiro.identity.token';
  static const _linkKeyKey = 'besiro.identity.link_key';
  static const _serverKey = 'besiro.identity.server';
  static const _ownerKey = 'besiro.identity.owner_user_id';
  static const _legacyKeys = {
    _deviceIdKey: 'rc.identity.device_id',
    _displayNameKey: 'rc.identity.display_name',
    _publicKeyKey: 'rc.identity.public_key',
    _privateKeyKey: 'rc.identity.private_key',
    _tokenKey: 'rc.identity.token',
    _linkKeyKey: 'rc.identity.link_key',
    _serverKey: 'rc.identity.server',
    _ownerKey: 'rc.identity.owner_user_id',
  };

  static Future<DeviceIdentity> loadOrRegister(
    RemoteSettings settings, {
    required String userAccessToken,
    required String userId,
  }) async {
    if (settings.signalServerUrl.trim().isEmpty) {
      throw const FormatException('请先配置信令服务器地址。');
    }
    final store = await AppStorage.instance;
    await _migrateLegacyKeys(store);
    final serverUrl = settings.signalServerUrl.trim().replaceAll(
      RegExp(r'/+$'),
      '',
    );
    var deviceId = await store.getString(_deviceIdKey);
    var publicKey = await store.getString(_publicKeyKey);
    var privateKey = await store.getString(_privateKeyKey);
    var linkKey = await store.getString(_linkKeyKey);
    final ownerUserId = await store.getString(_ownerKey);

    if (deviceId == null || publicKey == null || privateKey == null) {
      final keyPair = await Ed25519().newKeyPair();
      final public = await keyPair.extractPublicKey();
      final private = await keyPair.extractPrivateKeyBytes();
      publicKey = base64UrlEncode(public.bytes);
      privateKey = base64UrlEncode(private);
      await store.setString(_publicKeyKey, publicKey);
      await store.setString(_privateKeyKey, privateKey);
    }

    final displayName = settings.deviceDisplayName.isNotEmpty
        ? settings.deviceDisplayName
        : _defaultDisplayName();
    await store.setString(_displayNameKey, displayName);

    var token = await store.getString(_tokenKey);
    final tokenServer = await store.getString(_serverKey);
    final hasValidCredentials =
        token != null &&
        token.isNotEmpty &&
        tokenServer == serverUrl &&
        ownerUserId == userId &&
        deviceId != null &&
        RegExp(r'^\d{9}$').hasMatch(deviceId) &&
        linkKey != null &&
        RegExp(r'^[A-Za-z0-9]{8}$').hasMatch(linkKey);
    var needsEnrollment = !hasValidCredentials;
    if (hasValidCredentials) {
      needsEnrollment = !await _bindDevice(
        serverUrl: serverUrl,
        deviceId: deviceId,
        deviceToken: token,
        userAccessToken: userAccessToken,
      );
    }
    if (needsEnrollment) {
      final enrolled = await _enrollDevice(
        serverUrl: serverUrl,
        displayName: displayName,
        publicKey: publicKey,
        userAccessToken: userAccessToken,
      );
      deviceId = enrolled.deviceId;
      token = enrolled.token;
      linkKey = enrolled.linkKey;
      await store.setString(_deviceIdKey, deviceId);
      await store.setString(_tokenKey, token);
      await store.setString(_linkKeyKey, linkKey);
      await store.setString(_serverKey, serverUrl);
      await store.setString(_ownerKey, userId);
    }

    final resolvedDeviceId = deviceId;
    final resolvedToken = token;
    final resolvedLinkKey = linkKey;
    if (resolvedDeviceId == null ||
        resolvedToken == null ||
        resolvedLinkKey == null) {
      throw StateError('设备凭据初始化失败。');
    }

    return DeviceIdentity(
      deviceId: resolvedDeviceId,
      displayName: displayName,
      publicKey: publicKey,
      privateKey: privateKey,
      token: resolvedToken,
      linkKey: resolvedLinkKey,
      serverUrl: serverUrl,
    );
  }

  static Future<({String deviceId, String token, String linkKey})>
  _enrollDevice({
    required String serverUrl,
    required String displayName,
    required String publicKey,
    required String userAccessToken,
  }) async {
    final client = HttpClient();
    try {
      final request = await client
          .postUrl(Uri.parse('$serverUrl/v1/devices/enroll'))
          .timeout(const Duration(seconds: 10));
      request.headers.contentType = ContentType.json;
      request.headers.set(
        HttpHeaders.authorizationHeader,
        'Bearer $userAccessToken',
      );
      request.write(
        jsonEncode({'display_name': displayName, 'public_key': publicKey}),
      );
      final response = await request.close().timeout(
        const Duration(seconds: 10),
      );
      final body = await utf8.decoder.bind(response).join();
      if (response.statusCode != 200) {
        throw HttpException('设备自动注册失败 (${response.statusCode}): $body');
      }
      final value = jsonDecode(body);
      if (value is! Map<String, dynamic>) {
        throw const FormatException('服务器返回了无效的注册响应。');
      }
      final deviceId = value['device_id']?.toString() ?? '';
      final token = value['token']?.toString() ?? '';
      final linkKey = value['link_key']?.toString() ?? '';
      if (!RegExp(r'^\d{9}$').hasMatch(deviceId) ||
          !RegExp(r'^[A-Za-z0-9]{8}$').hasMatch(linkKey) ||
          token.isEmpty) {
        throw const FormatException('服务器返回的设备凭据格式不正确。');
      }
      return (deviceId: deviceId, token: token, linkKey: linkKey);
    } finally {
      client.close(force: true);
    }
  }

  static Future<bool> _bindDevice({
    required String serverUrl,
    required String deviceId,
    required String deviceToken,
    required String userAccessToken,
  }) async {
    final client = HttpClient();
    try {
      final request = await client
          .postUrl(Uri.parse('$serverUrl/v1/devices/bind'))
          .timeout(const Duration(seconds: 10));
      request.headers.contentType = ContentType.json;
      request.headers.set(
        HttpHeaders.authorizationHeader,
        'Bearer $userAccessToken',
      );
      request.write(
        jsonEncode({'device_id': deviceId, 'device_token': deviceToken}),
      );
      final response = await request.close().timeout(
        const Duration(seconds: 10),
      );
      final body = await utf8.decoder.bind(response).join();
      if (response.statusCode == 200) return true;
      if (response.statusCode == 401) return false;
      throw HttpException('设备绑定失败 (${response.statusCode}): $body');
    } finally {
      client.close(force: true);
    }
  }

  static String _defaultDisplayName() {
    final hostname = Platform.localHostname.trim();
    if (hostname.isNotEmpty && hostname.toLowerCase() != 'localhost') {
      return hostname;
    }
    return switch (Platform.operatingSystem) {
      'ohos' => '鸿蒙设备',
      'android' => '安卓设备',
      'windows' => 'Windows 电脑',
      _ => 'Besiro 设备',
    };
  }

  static Future<void> _migrateLegacyKeys(KeyValueStore store) async {
    for (final entry in _legacyKeys.entries) {
      if (await store.getString(entry.key) != null) continue;
      final legacyValue = await store.getString(entry.value);
      if (legacyValue != null) {
        await store.setString(entry.key, legacyValue);
      }
    }
  }
}

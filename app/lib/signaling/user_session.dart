import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../settings/app_settings.dart';
import '../settings/local_store.dart';

class UserProfile {
  const UserProfile({
    required this.userId,
    required this.username,
    required this.displayName,
  });

  factory UserProfile.fromJson(Map<String, dynamic> json) => UserProfile(
    userId: json['user_id']?.toString() ?? '',
    username: json['username']?.toString() ?? '',
    displayName: json['display_name']?.toString() ?? '',
  );

  final String userId;
  final String username;
  final String displayName;

  Map<String, dynamic> toJson() => {
    'user_id': userId,
    'username': username,
    'display_name': displayName,
  };
}

class UserSession {
  const UserSession({
    required this.accessToken,
    required this.expiresAt,
    required this.user,
  });

  factory UserSession.fromJson(Map<String, dynamic> json) {
    final rawUser = json['user'];
    if (rawUser is! Map) {
      throw const FormatException('Invalid user session response.');
    }
    return UserSession(
      accessToken: json['access_token']?.toString() ?? '',
      expiresAt: (json['expires_at'] as num?)?.toInt() ?? 0,
      user: UserProfile.fromJson(Map<String, dynamic>.from(rawUser)),
    );
  }

  final String accessToken;
  final int expiresAt;
  final UserProfile user;

  bool get isExpired =>
      expiresAt <=
      DateTime.now().millisecondsSinceEpoch ~/ Duration.millisecondsPerSecond;

  Map<String, dynamic> toJson() => {
    'access_token': accessToken,
    'expires_at': expiresAt,
    'user': user.toJson(),
  };
}

class UserSessionController extends ChangeNotifier {
  UserSessionController._(this._store, this._session);

  static const _sessionKey = 'besiro.auth.user_session';
  static const _legacySessionKey = 'rc.auth.user_session';
  static UserSessionController? _instance;

  final KeyValueStore _store;
  UserSession? _session;
  bool _busy = false;
  String? _error;

  static UserSessionController get instance {
    final value = _instance;
    if (value == null) {
      throw StateError('UserSessionController has not been initialized.');
    }
    return value;
  }

  UserSession? get session => _session;
  bool get isAuthenticated => _session != null && !_session!.isExpired;
  bool get busy => _busy;
  String? get error => _error;

  static Future<void> initialize({KeyValueStore? store}) async {
    final resolvedStore = store ?? await AppStorage.instance;
    UserSession? session;
    var encoded = await resolvedStore.getString(_sessionKey);
    if (encoded == null) {
      encoded = await resolvedStore.getString(_legacySessionKey);
      if (encoded != null) {
        await resolvedStore.setString(_sessionKey, encoded);
        await resolvedStore.remove(_legacySessionKey);
      }
    }
    if (encoded != null) {
      try {
        final decoded = jsonDecode(encoded);
        if (decoded is Map<String, dynamic>) {
          session = UserSession.fromJson(decoded);
          if (session.isExpired || session.accessToken.isEmpty) {
            session = null;
            await resolvedStore.remove(_sessionKey);
          }
        }
      } on FormatException {
        await resolvedStore.remove(_sessionKey);
      }
    }
    _instance = UserSessionController._(resolvedStore, session);
  }

  Future<bool> login(
    RemoteSettings settings,
    String username,
    String password,
  ) => _authenticate(
    settings: settings,
    path: '/v1/users/login',
    body: {'username': username.trim(), 'password': password},
  );

  Future<bool> register(
    RemoteSettings settings,
    String username,
    String password,
    String displayName,
  ) => _authenticate(
    settings: settings,
    path: '/v1/users/register',
    body: {
      'username': username.trim(),
      'password': password,
      'display_name': displayName.trim(),
    },
  );

  Future<bool> _authenticate({
    required RemoteSettings settings,
    required String path,
    required Map<String, Object?> body,
  }) async {
    _busy = true;
    _error = null;
    notifyListeners();
    final client = HttpClient();
    try {
      final baseUrl = settings.signalServerUrl.trim().replaceAll(
        RegExp(r'/+$'),
        '',
      );
      if (baseUrl.isEmpty) {
        throw const FormatException('请先配置信令服务器地址。');
      }
      final request = await client
          .postUrl(Uri.parse('$baseUrl$path'))
          .timeout(const Duration(seconds: 10));
      request.headers.contentType = ContentType.json;
      request.write(jsonEncode(body));
      final response = await request.close().timeout(
        const Duration(seconds: 15),
      );
      final responseBody = await utf8.decoder.bind(response).join();
      if (response.statusCode != 200) {
        throw HttpException(_errorMessage(responseBody, response.statusCode));
      }
      final decoded = jsonDecode(responseBody);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('服务器返回了无效的账号响应。');
      }
      final session = UserSession.fromJson(decoded);
      if (session.accessToken.isEmpty || session.user.userId.isEmpty) {
        throw const FormatException('服务器返回了无效的登录凭据。');
      }
      _session = session;
      await _store.setString(_sessionKey, jsonEncode(session.toJson()));
      return true;
    } on Object catch (error) {
      _error = error.toString();
      return false;
    } finally {
      client.close(force: true);
      _busy = false;
      notifyListeners();
    }
  }

  Future<void> logout() async {
    _session = null;
    _error = null;
    await _store.remove(_sessionKey);
    notifyListeners();
  }

  static String _errorMessage(String body, int statusCode) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) {
        final detail = decoded['detail']?.toString();
        if (detail != null && detail.isNotEmpty) return detail;
      }
    } on FormatException {
      // Fall through to a stable status message.
    }
    return '账号请求失败 ($statusCode)';
  }
}

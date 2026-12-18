import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

abstract interface class KeyValueStore {
  Future<String?> getString(String key);

  Future<void> setString(String key, String value);

  Future<void> remove(String key);
}

class FileKeyValueStore implements KeyValueStore {
  FileKeyValueStore._(this._file, this._legacyFile);

  static const _fileName = 'besiro_storage.json';
  static const _legacyFileName = 'rc_remote_storage.json';
  static const _legacyWindowsDirectory = 'RC Remote';

  final File _file;
  final File? _legacyFile;
  Map<String, String>? _values;

  static Future<FileKeyValueStore> open() async {
    final directory = await getApplicationSupportDirectory();
    await directory.create(recursive: true);
    final file = File(
      '${directory.path}${Platform.pathSeparator}$_fileName',
    );
    return FileKeyValueStore._(file, await _findLegacyFile(directory));
  }

  static Future<File?> _findLegacyFile(Directory directory) async {
    final sameDirectory = File(
      '${directory.path}${Platform.pathSeparator}$_legacyFileName',
    );
    if (await sameDirectory.exists()) return sameDirectory;
    if (Platform.isWindows && directory.parent.uri.pathSegments.length > 2) {
      final roaming = directory.parent.parent.path;
      final legacy = File(
        [
          roaming,
          _legacyWindowsDirectory,
          _legacyWindowsDirectory,
          _legacyFileName,
        ].join(Platform.pathSeparator),
      );
      if (await legacy.exists()) return legacy;
    }
    return null;
  }

  Future<Map<String, String>> _load() async {
    final cached = _values;
    if (cached != null) return cached;

    final values = <String, String>{};
    final source = await _file.exists() ? _file : _legacyFile;
    if (source != null && await source.exists()) {
      try {
        final decoded = jsonDecode(await source.readAsString());
        if (decoded is Map<String, dynamic>) {
          for (final entry in decoded.entries) {
            if (entry.value is String) {
              values[entry.key] = entry.value as String;
            }
          }
        }
      } on FormatException {
        // Keep defaults when the local file is malformed.
      } on FileSystemException {
        // Keep defaults when the local file cannot be read.
      }
    }
    return _values = values;
  }

  @override
  Future<String?> getString(String key) async => (await _load())[key];

  @override
  Future<void> setString(String key, String value) async {
    final values = await _load();
    values[key] = value;
    await _file.writeAsString(jsonEncode(values), flush: true);
  }

  @override
  Future<void> remove(String key) async {
    final values = await _load();
    if (values.remove(key) != null) {
      await _file.writeAsString(jsonEncode(values), flush: true);
    }
  }
}

class MemoryKeyValueStore implements KeyValueStore {
  final Map<String, String> _values = {};

  @override
  Future<String?> getString(String key) async => _values[key];

  @override
  Future<void> setString(String key, String value) async {
    _values[key] = value;
  }

  @override
  Future<void> remove(String key) async {
    _values.remove(key);
  }
}

class AppStorage {
  static KeyValueStore? _instance;
  static Future<KeyValueStore>? _pending;

  static Future<KeyValueStore> get instance async {
    final current = _instance;
    if (current != null) return current;
    final pending = _pending ??= FileKeyValueStore.open().then(
      (store) => _instance = store,
    );
    return pending;
  }

  @visibleForTesting
  static void overrideForTesting(KeyValueStore store) {
    _instance = store;
    _pending = null;
  }
}

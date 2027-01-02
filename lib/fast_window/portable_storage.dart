import 'dart:convert';
import 'dart:io';

import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:shared_preferences_platform_interface/types.dart';

import 'fs_atomic.dart';

/// 将 `path_provider` 全部桌面存储路径统一收口至便携 `user-data/` 目录内。
class PortablePathProviderPlatform extends PathProviderPlatform {
  PortablePathProviderPlatform(String userDataDir)
    : _userDataDir = normalizeDirPath(userDataDir);

  final String _userDataDir;

  String _ensureDir(String path) {
    Directory(path).createSync(recursive: true);
    return path;
  }

  String _child(String name) => joinPath(_userDataDir, name);

  @override
  Future<String?> getApplicationSupportPath() async => _ensureDir(_userDataDir);

  @override
  Future<String?> getApplicationCachePath() async =>
      _ensureDir(_child('cache'));

  @override
  Future<String?> getTemporaryPath() async => _ensureDir(_child('temp'));

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      _ensureDir(_child('documents'));

  @override
  Future<String?> getDownloadsPath() async => _ensureDir(_child('downloads'));

  @override
  Future<String?> getLibraryPath() async => _ensureDir(_child('library'));
}

/// 原子 JSON 偏好存储内核，由经典与异步 `SharedPreferences` 双接口共享。
///
/// 若偏好文件发生 JSON 损坏或非对象结构，采用“保留备份 + 诊断日志 + 干净恢复”策略：
/// 既不静默吞掉历史坏文件，也不因临时 UI 偏好损坏导致应用启动崩溃。
class _PortableJsonPrefsFile {
  _PortableJsonPrefsFile(String userDataDir)
    : file = File(
        joinPath(
          normalizeDirPath(userDataDir),
          PortableSharedPreferencesStore.fileName,
        ),
      );

  final File file;
  Map<String, Object>? _cache;

  Map<String, Object> load() {
    if (_cache != null) return _cache!;
    final loaded = <String, Object>{};
    if (file.existsSync()) {
      final raw = file.readAsStringSync().trim();
      if (raw.isNotEmpty) {
        try {
          final Object? decoded = jsonDecode(raw);
          if (decoded is! Map<String, dynamic>) {
            _quarantineCorruptFile('顶层不是 JSON 对象');
          } else {
            for (final entry in decoded.entries) {
              final Object? value = entry.value;
              if (value != null &&
                  (value is bool ||
                      value is int ||
                      value is double ||
                      value is String)) {
                loaded[entry.key] = value;
              } else if (value is List<Object?>) {
                loaded[entry.key] = value
                    .map((e) => e.toString())
                    .toList(growable: false);
              }
            }
          }
        } on FormatException catch (error) {
          _quarantineCorruptFile('JSON 语法错误: ${error.message}');
        }
      }
    }
    _cache = loaded;
    return loaded;
  }

  void flush(Map<String, Object> data) {
    final encoded = '${const JsonEncoder.withIndent('  ').convert(data)}\n';
    writeFileAtomicSync(file, encoded);
  }

  void _quarantineCorruptFile(String reason) {
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final backupPath = '${file.path}.corrupt.$stamp.bak';
    try {
      file.renameSync(backupPath);
      stderr.writeln(
        '[portable-storage] 检测到损坏偏好文件（$reason），已备份至 $backupPath 并按默认配置恢复',
      );
    } on FileSystemException catch (error) {
      stderr.writeln(
        '[portable-storage] 检测到损坏偏好文件（$reason），备份失败（${error.message}），按默认配置恢复',
      );
    }
  }
}

/// 将经典 `SharedPreferences` 原子落盘至 `<userDataDir>/shared_preferences.json`，避免写 `%APPDATA%`。
class PortableSharedPreferencesStore extends SharedPreferencesStorePlatform {
  PortableSharedPreferencesStore(String userDataDir)
    : _backing = _PortableJsonPrefsFile(userDataDir);

  PortableSharedPreferencesStore._withBacking(this._backing);

  static const String fileName = 'shared_preferences.json';
  static const String _defaultPrefix = 'flutter.';

  final _PortableJsonPrefsFile _backing;

  @override
  Future<bool> remove(String key) async {
    final data = _backing.load();
    data.remove(key);
    _backing.flush(data);
    return true;
  }

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    final data = _backing.load();
    if (valueType == 'StringList' && value is List<Object?>) {
      data[key] = value.map((e) => e.toString()).toList(growable: false);
    } else {
      data[key] = value;
    }
    _backing.flush(data);
    return true;
  }

  @override
  Future<bool> clear() => clearWithParameters(
    ClearParameters(filter: PreferencesFilter(prefix: _defaultPrefix)),
  );

  @override
  // ignore: deprecated_member_use
  Future<bool> clearWithPrefix(String prefix) => clearWithParameters(
    ClearParameters(filter: PreferencesFilter(prefix: prefix)),
  );

  @override
  Future<bool> clearWithParameters(ClearParameters parameters) async {
    final data = _backing.load();
    final filter = parameters.filter;
    data.removeWhere((key, _) {
      if (!key.startsWith(filter.prefix)) return false;
      if (filter.allowList != null && !filter.allowList!.contains(key)) {
        return false;
      }
      return true;
    });
    _backing.flush(data);
    return true;
  }

  @override
  Future<Map<String, Object>> getAll() => getAllWithParameters(
    GetAllParameters(filter: PreferencesFilter(prefix: _defaultPrefix)),
  );

  @override
  // ignore: deprecated_member_use
  Future<Map<String, Object>> getAllWithPrefix(String prefix) =>
      getAllWithParameters(
        GetAllParameters(filter: PreferencesFilter(prefix: prefix)),
      );

  @override
  Future<Map<String, Object>> getAllWithParameters(
    GetAllParameters parameters,
  ) async {
    final data = _backing.load();
    final filter = parameters.filter;
    final out = <String, Object>{};
    for (final entry in data.entries) {
      if (!entry.key.startsWith(filter.prefix)) continue;
      if (filter.allowList != null && !filter.allowList!.contains(entry.key)) {
        continue;
      }
      final value = entry.value;
      out[entry.key] = value is List<String> ? List<String>.from(value) : value;
    }
    return out;
  }
}

/// 将现代 `SharedPreferencesAsync` / `SharedPreferencesWithCache` 同样收口至 `<userDataDir>/shared_preferences.json`。
final class PortableSharedPreferencesAsyncStore
    extends SharedPreferencesAsyncPlatform {
  PortableSharedPreferencesAsyncStore(String userDataDir)
    : _backing = _PortableJsonPrefsFile(userDataDir);

  PortableSharedPreferencesAsyncStore._withBacking(this._backing);

  final _PortableJsonPrefsFile _backing;

  @override
  Future<void> setString(
    String key,
    String value,
    SharedPreferencesOptions options,
  ) async {
    final data = _backing.load();
    data[key] = value;
    _backing.flush(data);
  }

  @override
  Future<void> setBool(
    String key,
    bool value,
    SharedPreferencesOptions options,
  ) async {
    final data = _backing.load();
    data[key] = value;
    _backing.flush(data);
  }

  @override
  Future<void> setDouble(
    String key,
    double value,
    SharedPreferencesOptions options,
  ) async {
    final data = _backing.load();
    data[key] = value;
    _backing.flush(data);
  }

  @override
  Future<void> setInt(
    String key,
    int value,
    SharedPreferencesOptions options,
  ) async {
    final data = _backing.load();
    data[key] = value;
    _backing.flush(data);
  }

  @override
  Future<void> setStringList(
    String key,
    List<String> value,
    SharedPreferencesOptions options,
  ) async {
    final data = _backing.load();
    data[key] = List<String>.unmodifiable(value);
    _backing.flush(data);
  }

  @override
  Future<String?> getString(
    String key,
    SharedPreferencesOptions options,
  ) async => _backing.load()[key] as String?;

  @override
  Future<bool?> getBool(String key, SharedPreferencesOptions options) async =>
      _backing.load()[key] as bool?;

  @override
  Future<double?> getDouble(
    String key,
    SharedPreferencesOptions options,
  ) async => _backing.load()[key] as double?;

  @override
  Future<int?> getInt(String key, SharedPreferencesOptions options) async =>
      _backing.load()[key] as int?;

  @override
  Future<List<String>?> getStringList(
    String key,
    SharedPreferencesOptions options,
  ) async {
    final raw = _backing.load()[key];
    if (raw == null) return null;
    return List<String>.from(raw as List<String>);
  }

  @override
  Future<void> clear(
    ClearPreferencesParameters parameters,
    SharedPreferencesOptions options,
  ) async {
    final data = _backing.load();
    final allowList = parameters.filter.allowList;
    if (allowList == null) {
      data.clear();
    } else {
      data.removeWhere((key, _) => allowList.contains(key));
    }
    _backing.flush(data);
  }

  @override
  Future<Map<String, Object>> getPreferences(
    GetPreferencesParameters parameters,
    SharedPreferencesOptions options,
  ) async {
    final data = _backing.load();
    final allowList = parameters.filter.allowList;
    final out = <String, Object>{};
    for (final entry in data.entries) {
      if (allowList != null && !allowList.contains(entry.key)) continue;
      final value = entry.value;
      out[entry.key] = value is List<String> ? List<String>.from(value) : value;
    }
    return out;
  }

  @override
  Future<Set<String>> getKeys(
    GetPreferencesParameters parameters,
    SharedPreferencesOptions options,
  ) async {
    final prefs = await getPreferences(parameters, options);
    return prefs.keys.toSet();
  }
}

/// 在 Windows 桌面端初始化前注册全部便携存储实现，确保经典与异步 API 均零越界落入 `user-data/`。
void installPortableStorage(String userDataDir) {
  final normalized = normalizeDirPath(userDataDir);
  Directory(normalized).createSync(recursive: true);
  final backing = _PortableJsonPrefsFile(normalized);
  PathProviderPlatform.instance = PortablePathProviderPlatform(normalized);
  SharedPreferencesStorePlatform.instance =
      PortableSharedPreferencesStore._withBacking(backing);
  SharedPreferencesAsyncPlatform.instance =
      PortableSharedPreferencesAsyncStore._withBacking(backing);
}

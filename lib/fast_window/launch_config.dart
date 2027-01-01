import 'dart:convert';
import 'dart:io';

import 'fs_atomic.dart';

/// 非默认启动覆写的来源（优先级：`cli > env > launchFile`）。
enum LaunchOverrideSource {
  cli('CLI 参数'),
  env('环境变量'),
  launchFile('launch.local.json');

  const LaunchOverrideSource(this.displayLabel);

  final String displayLabel;
}

class LaunchOverrideEntry {
  const LaunchOverrideEntry({
    required this.key,
    required this.label,
    required this.value,
    required this.source,
  });

  final String key;
  final String label;
  final String value;
  final LaunchOverrideSource source;
}

class _ResolvedOverride<T> {
  const _ResolvedOverride(this.value, this.source);

  final T value;
  final LaunchOverrideSource source;
}

/// 启动配置与扁平便携目录布局解析。
///
/// - 默认实例根目录恒为程序本体所在目录（绝不按目录名跳级）。
/// - Flutter 引擎只读资源占用同级 `data/`，因此便携用户数据统一落于 `user-data/`。
/// - 显式传入的非法覆写值一律抛出 [FormatException] 快速失败，严禁静默回退默认目录。
class LaunchConfig {
  const LaunchConfig._({
    required this.exeDir,
    _ResolvedOverride<String>? instance,
    _ResolvedOverride<String>? dataDir,
  }) : _instance = instance,
       _dataDir = dataDir;

  const LaunchConfig.empty() : exeDir = '', _instance = null, _dataDir = null;

  static const String launchConfigFileName = 'launch.local.json';
  static const String userDataDirName = 'user-data';
  static const String cacheDirName = 'cache';
  static const String windowBoundsFileName = 'window-bounds.json';
  static const String singleInstanceFileName = 'single-instance.json';
  static const String envInstance = 'V5_REFERENCE_APP_FLUTTER_INSTANCE';
  static const String envDataDir = 'V5_REFERENCE_APP_FLUTTER_DATA_DIR';

  static const Set<String> _allowedFileKeys = {'instance', 'dataDir'};
  static final RegExp _validInstancePattern = RegExp(
    r'^[A-Za-z0-9][A-Za-z0-9._-]*$',
  );
  static final RegExp _windowsAbsPathPattern = RegExp(r'^[A-Za-z]:[\\/]');
  static final RegExp _windowsUncPathPattern = RegExp(
    r'^\\\\[^\\/\s]+\\[^\\/\s]+',
  );

  final String exeDir;
  final _ResolvedOverride<String>? _instance;
  final _ResolvedOverride<String>? _dataDir;

  String? get instance => _instance?.value;
  String? get dataDirOverride => _dataDir?.value;
  LaunchOverrideSource? get dataDirOverrideSource => _dataDir?.source;

  /// 默认实例根目录（程序本体所在目录）。
  String get defaultInstanceRoot => exeDir;

  /// 实际生效的实例根目录（显式覆写优先，否则锚定程序本体目录）。
  String get instanceRoot => dataDirOverride ?? exeDir;

  /// 实际生效的用户数据目录（`<instanceRoot>/user-data`）。
  String get userDataDir => joinPath(instanceRoot, userDataDirName);

  /// 真实默认用户数据目录（供设置页/状态展示与覆写对照）。
  String get defaultUserDataDir =>
      joinPath(defaultInstanceRoot, userDataDirName);

  /// 应用缓存目录（收口在 `user-data/cache`）。
  String get cacheDir => joinPath(userDataDir, cacheDirName);

  /// 窗口几何记忆文件路径（收口在 `<instanceRoot>/window-bounds.json`）。
  String get windowBoundsPath => joinPath(instanceRoot, windowBoundsFileName);

  String desktopIdentifier(String base) {
    final inst = instance;
    return inst == null ? base : '$base.$inst';
  }

  List<LaunchOverrideEntry> get activeOverrides {
    final out = <LaunchOverrideEntry>[];
    if (_instance != null) {
      out.add(
        LaunchOverrideEntry(
          key: 'instance',
          label: '实例标识',
          value: _instance.value,
          source: _instance.source,
        ),
      );
    }
    if (_dataDir != null) {
      out.add(
        LaunchOverrideEntry(
          key: 'dataDirOverride',
          label: '实例数据根目录',
          value: _dataDir.value,
          source: _dataDir.source,
        ),
      );
    }
    return out;
  }

  bool get hasOverrides => activeOverrides.isNotEmpty;

  /// 单实例状态文件路径：显式指定 `--data-dir` 隔离态时收口于实例根目录内，绝不越界写宿主机目录。
  String singleInstanceStatePath({
    required String desktopIdentifier,
    Map<String, String>? env,
  }) {
    if (dataDirOverride != null) {
      return joinPath(instanceRoot, singleInstanceFileName);
    }
    final environment = env ?? Platform.environment;
    final safeId = _safePathSegment(desktopIdentifier);
    if (Platform.isWindows) {
      final base = environment['LOCALAPPDATA'] ?? environment['APPDATA'];
      if (base != null && base.trim().isNotEmpty) {
        return joinPath(
          joinPath(
            joinPath(joinPath(base, 'FastWindow'), 'RegisteredApps'),
            safeId,
          ),
          singleInstanceFileName,
        );
      }
    }
    final xdg = environment['XDG_RUNTIME_DIR'];
    if (xdg != null && xdg.trim().isNotEmpty) {
      return joinPath(
        joinPath(
          joinPath(joinPath(xdg, 'fast-window'), 'registered-apps'),
          safeId,
        ),
        singleInstanceFileName,
      );
    }
    return joinPath(
      joinPath(
        joinPath(Directory.systemTemp.path, 'fast-window-registered-apps'),
        safeId,
      ),
      singleInstanceFileName,
    );
  }

  /// 从程序本体所在目录、环境变量与命令行参数解析启动配置。
  static LaunchConfig loadFromRuntime(List<String> cliArgs) {
    final exeDir = File(Platform.resolvedExecutable).parent.path;
    final fileConfig = loadFileFromDir(exeDir);
    return resolve(
      exeDir: exeDir,
      fileConfig: fileConfig,
      env: Platform.environment,
      cliArgs: cliArgs,
    );
  }

  static LaunchConfig loadFileFromDir(String dir) {
    final file = File(joinPath(dir, launchConfigFileName));
    if (!file.existsSync()) {
      return const LaunchConfig.empty();
    }
    final String raw;
    try {
      raw = file.readAsStringSync();
    } on FileSystemException catch (error) {
      throw FormatException('读取 $launchConfigFileName 失败: ${error.message}');
    }
    return parseJson(raw);
  }

  static LaunchConfig parseJson(String raw) {
    final clean = raw.startsWith('\uFEFF') ? raw.substring(1) : raw;
    final Object? decoded;
    try {
      decoded = jsonDecode(clean);
    } catch (error) {
      throw FormatException('启动配置 JSON 解析失败: $error');
    }
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('启动配置顶层必须是 JSON 对象');
    }
    for (final key in decoded.keys) {
      if (!_allowedFileKeys.contains(key)) {
        throw FormatException('启动配置包含不支持的字段: $key');
      }
    }
    _ResolvedOverride<String>? instance;
    final rawInstance = decoded['instance'];
    if (rawInstance != null) {
      if (rawInstance is! String) {
        throw const FormatException('instance 必须是字符串');
      }
      instance = _ResolvedOverride(
        _validateInstance(rawInstance, 'instance'),
        LaunchOverrideSource.launchFile,
      );
    }
    _ResolvedOverride<String>? dataDir;
    final rawDataDir = decoded['dataDir'];
    if (rawDataDir != null) {
      if (rawDataDir is! String) {
        throw const FormatException('dataDir 必须是字符串');
      }
      dataDir = _ResolvedOverride(
        _validateDataDir(rawDataDir, 'dataDir'),
        LaunchOverrideSource.launchFile,
      );
    }
    return LaunchConfig._(exeDir: '', instance: instance, dataDir: dataDir);
  }

  static LaunchConfig resolve({
    required String exeDir,
    required LaunchConfig fileConfig,
    required Map<String, String> env,
    required List<String> cliArgs,
  }) {
    String? envInst;
    final rawEnvInst = env[envInstance];
    if (rawEnvInst != null && rawEnvInst.trim().isNotEmpty) {
      envInst = _validateInstance(rawEnvInst, envInstance);
    }

    String? envDir;
    final rawEnvDir = env[envDataDir];
    if (rawEnvDir != null && rawEnvDir.trim().isNotEmpty) {
      envDir = _validateDataDir(rawEnvDir, envDataDir);
    }

    String? cliInst;
    String? cliDir;
    var i = 0;
    while (i < cliArgs.length) {
      final token = cliArgs[i];
      if (token.startsWith('--instance=')) {
        cliInst = _validateInstance(
          token.substring('--instance='.length),
          '--instance',
        );
      } else if (token == '--instance') {
        cliInst = _validateInstance(
          _nextValue(cliArgs, ++i, '--instance'),
          '--instance',
        );
      } else if (token.startsWith('--data-dir=')) {
        cliDir = _validateDataDir(
          token.substring('--data-dir='.length),
          '--data-dir',
        );
      } else if (token == '--data-dir') {
        cliDir = _validateDataDir(
          _nextValue(cliArgs, ++i, '--data-dir'),
          '--data-dir',
        );
      }
      i++;
    }

    return LaunchConfig._(
      exeDir: normalizeDirPath(exeDir),
      instance: _pick(cliInst, envInst, fileConfig._instance),
      dataDir: _pick(cliDir, envDir, fileConfig._dataDir),
    );
  }

  static _ResolvedOverride<T>? _pick<T>(
    T? cli,
    T? env,
    _ResolvedOverride<T>? file,
  ) {
    if (cli != null) return _ResolvedOverride(cli, LaunchOverrideSource.cli);
    if (env != null) return _ResolvedOverride(env, LaunchOverrideSource.env);
    return file;
  }

  static String _nextValue(List<String> args, int index, String flag) {
    if (index >= args.length) {
      throw FormatException('参数 $flag 缺少取值');
    }
    return args[index];
  }

  static String _validateInstance(String raw, String label) {
    final trimmed = raw.trim();
    if (!_validInstancePattern.hasMatch(trimmed)) {
      throw FormatException('$label "$raw" 不合法：只能以字母或数字开头，且仅允许字母、数字、点、下划线、连字符');
    }
    return trimmed;
  }

  static String _validateDataDir(String raw, String label) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty || !_isAbsolutePath(trimmed)) {
      throw FormatException('$label "$raw" 必须是绝对路径');
    }
    return normalizeDirPath(trimmed);
  }

  static bool isAbsolutePathForPlatform(String path, {bool? isWindows}) {
    final windows = isWindows ?? Platform.isWindows;
    if (windows) {
      return _windowsAbsPathPattern.hasMatch(path) ||
          _windowsUncPathPattern.hasMatch(path);
    }
    return path.startsWith('/');
  }

  static bool _isAbsolutePath(String path) => isAbsolutePathForPlatform(path);

  static String _safePathSegment(String input) {
    return input.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
  }
}

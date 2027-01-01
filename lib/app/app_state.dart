import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'theme_tokens.dart';

/// 应用顶层导航目的地（与 `fw-app.json` 宿主快捷命令保持单一事实源对齐）。
enum AppDestination {
  overview(
    commandId: 'open-overview',
    commandTitle: '打开概览页',
    navLabel: '概览',
    icon: Icons.dashboard_outlined,
    selectedIcon: Icons.dashboard,
  ),
  settings(
    commandId: 'open-settings',
    commandTitle: '打开设置页',
    navLabel: '设置',
    icon: Icons.tune_outlined,
    selectedIcon: Icons.tune,
  );

  const AppDestination({
    required this.commandId,
    required this.commandTitle,
    required this.navLabel,
    required this.icon,
    required this.selectedIcon,
  });

  final String commandId;
  final String commandTitle;
  final String navLabel;
  final IconData icon;
  final IconData selectedIcon;

  static AppDestination? fromCommandId(String commandId) {
    for (final item in values) {
      if (item.commandId == commandId) return item;
    }
    return null;
  }
}

/// 轻量键值持久化契约（Windows 端落盘至 `user-data/shared_preferences.json`，移动端走原生偏好）。
abstract class AppPreferencesStorage {
  Future<String?> readString(String key);
  Future<void> writeString(String key, String value);
}

class SharedPreferencesAppStorage implements AppPreferencesStorage {
  @override
  Future<String?> readString(String key) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(key);
  }

  @override
  Future<void> writeString(String key, String value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, value);
  }
}

/// 主题外观不可变配置快照，用于将 `MaterialApp` 主题重建与页面导航/备注更新隔离。
typedef AppThemeSettings = ({ThemeMode themeMode, AppAccentPreset accent});

/// 模板应用核心状态：负责导航切换、外观偏好与演示备注持久化。
class AppState extends ChangeNotifier {
  AppState({required AppPreferencesStorage storage}) : _storage = storage;

  static const String keyThemeMode = 'app.themeMode';
  static const String keyAccentPreset = 'app.accentPreset';
  static const String keyDemoNote = 'app.demoNote';

  final AppPreferencesStorage _storage;
  final ValueNotifier<AppThemeSettings> _themeNotifier =
      ValueNotifier<AppThemeSettings>((
        themeMode: ThemeMode.system,
        accent: AppAccentPreset.indigo,
      ));

  AppDestination _destination = AppDestination.overview;
  String _demoNote = '';
  String? _lastCommand;

  ValueListenable<AppThemeSettings> get themeListenable => _themeNotifier;
  AppDestination get destination => _destination;
  ThemeMode get themeMode => _themeNotifier.value.themeMode;
  AppAccentPreset get accent => _themeNotifier.value.accent;
  String get demoNote => _demoNote;
  String? get lastCommand => _lastCommand;

  Future<void> load() async {
    final rawTheme = await _storage.readString(keyThemeMode);
    final rawAccent = await _storage.readString(keyAccentPreset);
    final rawNote = await _storage.readString(keyDemoNote);

    _themeNotifier.value = (
      themeMode: _parseThemeMode(rawTheme),
      accent: AppAccentPreset.fromId(rawAccent),
    );
    _demoNote = rawNote ?? '';
    notifyListeners();
  }

  void setDestination(AppDestination next) {
    if (_destination == next) return;
    _destination = next;
    notifyListeners();
  }

  bool handleCommand(String commandId) {
    final target = AppDestination.fromCommandId(commandId);
    if (target == null) return false;
    _destination = target;
    _lastCommand = commandId;
    notifyListeners();
    return true;
  }

  Future<void> setThemeMode(ThemeMode next) async {
    if (themeMode == next) return;
    final previous = _themeNotifier.value;
    _themeNotifier.value = (themeMode: next, accent: previous.accent);
    notifyListeners();
    try {
      await _storage.writeString(keyThemeMode, _serializeThemeMode(next));
    } catch (_) {
      _themeNotifier.value = previous;
      notifyListeners();
      rethrow;
    }
  }

  Future<void> setAccent(AppAccentPreset next) async {
    if (accent == next) return;
    final previous = _themeNotifier.value;
    _themeNotifier.value = (themeMode: previous.themeMode, accent: next);
    notifyListeners();
    try {
      await _storage.writeString(keyAccentPreset, next.id);
    } catch (_) {
      _themeNotifier.value = previous;
      notifyListeners();
      rethrow;
    }
  }

  Future<void> setDemoNote(String next) async {
    final trimmed = next.trim();
    if (_demoNote == trimmed) return;
    final previous = _demoNote;
    _demoNote = trimmed;
    notifyListeners();
    try {
      await _storage.writeString(keyDemoNote, trimmed);
    } catch (_) {
      _demoNote = previous;
      notifyListeners();
      rethrow;
    }
  }

  @override
  void dispose() {
    _themeNotifier.dispose();
    super.dispose();
  }

  static ThemeMode _parseThemeMode(String? raw) {
    return switch (raw) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
  }

  static String _serializeThemeMode(ThemeMode mode) {
    return switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      ThemeMode.system => 'system',
    };
  }
}

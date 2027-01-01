import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Size;

import 'package:window_manager/window_manager.dart';

import 'control_server.dart';
import 'fw_args.dart';
import 'fw_shell_channel.dart';
import 'launch_config.dart';
import 'portable_storage.dart';
import 'single_instance.dart';
import 'window_bounds.dart';

const Duration kDefaultFocusHideDelay = Duration(milliseconds: 120);
const Duration kDefaultBoundsReportDelay = Duration(milliseconds: 350);
const Size kDefaultDesktopMinLogicalSize = Size(420, 520);
const int kDefaultFallbackPhysicalWidth = 1120;
const int kDefaultFallbackPhysicalHeight = 740;

typedef FwCommandHandler = FutureOr<void> Function(String command);

/// 抽象桌面窗口操作，确保全部双模策略与命令分发可在纯 Dart 单测中完整验证。
abstract class FwWindowDriver {
  Future<WindowBounds?> getPhysicalBounds();
  Future<void> setPhysicalBounds(WindowBounds next);
  Future<List<MonitorRect>> getMonitorRects();
  Future<void> hideOffscreenNoAnim();
  Future<void> showAndFocus({required bool maximize});
  Future<bool> isVisible();
  Future<bool> isFocused();
  Future<bool> isMinimized();
  Future<bool> isMaximized();
  Future<void> setAlwaysOnTop(bool value);
  Future<void> setSkipTaskbar(bool value);
  Future<void> installTray({
    required String tooltip,
    required String showLabel,
    required String quitLabel,
  });
  Future<void> removeTray();
  Future<void> destroyWindow();
  Future<void> writeStdoutLine(String line);
  Future<void> dispose() async {}
}

/// FastWindow 桌面壳运行时总协调器（纯 Dart，不耦合 `window_manager` 插件）。
class FwRuntimeCoordinator {
  FwRuntimeCoordinator({
    required this.appId,
    required this.appName,
    required this.baseDesktopIdentifier,
    required this.args,
    required this.config,
    required this.driver,
    this.availableCommands = const [],
    this.onCommand,
    this.focusHideDelay = kDefaultFocusHideDelay,
    this.boundsReportDelay = kDefaultBoundsReportDelay,
    SingleInstanceManager? existingSingleInstance,
    Future<void> Function()? onDisposeHook,
  }) : _singleInstance = existingSingleInstance,
       _onDisposeHook = onDisposeHook;

  final String appId;
  final String appName;
  final String baseDesktopIdentifier;
  final FwArgs args;
  final LaunchConfig config;
  final FwWindowDriver driver;
  final List<FwCommandDescriptor> availableCommands;
  final FwCommandHandler? onCommand;
  final Duration focusHideDelay;
  final Duration boundsReportDelay;
  final Future<void> Function()? _onDisposeHook;

  WindowBounds? _lastWindowBounds;
  PersistedWindowBounds? _lastPersistedBounds;
  bool _isMaximized = false;
  bool _pendingRestoreMaximized = false;
  bool _shuttingDown = false;
  bool _controlActionReceived = false;
  int _activeNativeDialogs = 0;
  int _boundsReportSeq = 0;
  Timer? _boundsTimer;
  Timer? _blurHideTimer;

  FwControlServer? _controlServer;
  SingleInstanceManager? _singleInstance;

  String get desktopIdentifier =>
      config.desktopIdentifier(baseDesktopIdentifier);
  bool get hasActiveNativeDialog => _activeNativeDialogs > 0;
  bool get autoHideOnBlur => args.launched && args.mode == 'default';

  Future<T> runWithNativeDialogGuard<T>(Future<T> Function() action) async {
    _activeNativeDialogs++;
    try {
      return await action();
    } finally {
      _activeNativeDialogs = _activeNativeDialogs > 0
          ? _activeNativeDialogs - 1
          : 0;
    }
  }

  Future<void> initializeWindowAndServers() async {
    try {
      if (args.action == 'close') {
        await requestShutdown();
        return;
      }

      if (args.launched) {
        await driver.setSkipTaskbar(true);
        if (args.mode == 'default' || args.mode == 'top') {
          await driver.setAlwaysOnTop(true);
        }
      } else {
        await driver.setSkipTaskbar(false);
        await driver.setAlwaysOnTop(false);
        final inst = config.instance;
        await driver.installTray(
          tooltip: inst == null ? appName : '$appName ($inst)',
          showLabel: inst == null ? '显示窗口' : '显示窗口 ($inst)',
          quitLabel: inst == null ? '退出' : '退出 ($inst)',
        );
      }

      final persisted = loadPersistedBoundsSync(config.windowBoundsPath);
      _lastPersistedBounds = persisted;
      final monitors = await driver.getMonitorRects();
      final plan = resolveStartupBounds(
        args: args,
        persisted: persisted,
        monitors: monitors,
      );
      final plannedBounds = plan.completeBounds;
      if (plannedBounds != null) {
        await driver.setPhysicalBounds(plannedBounds);
        _rememberBounds(plannedBounds);
      } else if (plan.hasPartialBounds) {
        final current = await driver.getPhysicalBounds();
        if (current != null) {
          final merged = WindowBounds(
            x: plan.x ?? current.x,
            y: plan.y ?? current.y,
            width: plan.width ?? current.width,
            height: plan.height ?? current.height,
          );
          if (merged.isValid) {
            await driver.setPhysicalBounds(merged);
            _rememberBounds(merged);
          }
        }
      }
      if (_lastWindowBounds == null) {
        // 在冷启动 hide 移出屏幕前，先在内存中记下初始屏内矩形（不落盘也不提前上报），
        // 防止首次 show 时因无坐标可恢复而停留在 (-10000, -10000) 屏外。
        await _rememberBoundsFromWindow();
        if (_lastWindowBounds == null && monitors.isNotEmpty) {
          final primary = monitors.first;
          final w = primary.width < kDefaultFallbackPhysicalWidth
              ? primary.width
              : kDefaultFallbackPhysicalWidth;
          final h = primary.height < kDefaultFallbackPhysicalHeight
              ? primary.height
              : kDefaultFallbackPhysicalHeight;
          final fallback = WindowBounds(
            x: primary.x + (primary.width > w ? (primary.width - w) ~/ 2 : 0),
            y: primary.y + (primary.height > h ? (primary.height - h) ~/ 2 : 0),
            width: w,
            height: h,
          );
          if (fallback.isValid) {
            _rememberBounds(fallback);
          }
        }
      }
      _pendingRestoreMaximized = plan.maximize;
      _isMaximized = plan.maximize;

      // 冷启动 hide 先于 fw-app-control-ready 执行（不发 bounds），防止宿主收到 ready 后立刻 show 被滞后 hide 覆盖。
      if (args.action == 'hide') {
        await driver.hideOffscreenNoAnim();
      }

      // 确保单实例服务在宣告 fw-app-control-ready 之前已就绪，消除早到 close 导致的状态文件残留。
      if (_singleInstance == null) {
        final single = SingleInstanceManager(
          appId: appId,
          desktopIdentifier: desktopIdentifier,
          stateFilePath: config.singleInstanceStatePath(
            desktopIdentifier: desktopIdentifier,
          ),
        );
        await single.startPrimary(onAction: applyControlAction);
        _singleInstance = single;
      }

      _controlServer = await FwControlServer.start(
        appId: appId,
        serverId: 'fw-control',
        tokenPrefix: '$appId-control',
        announceToStdout: true,
        stdoutWriter: driver.writeStdoutLine,
        availableCommands: availableCommands,
        onAction: applyControlAction,
      );

      await driver.writeStdoutLine(
        jsonEncode({
          'type': 'fw-app-commands',
          'commands': availableCommands.map((c) => c.toJson()).toList(),
        }),
      );

      final initialCommand = args.command?.trim();
      if (initialCommand != null &&
          initialCommand.isNotEmpty &&
          _isKnownCommand(initialCommand)) {
        await onCommand?.call(initialCommand);
      }

      if (args.action != 'hide' && !_shuttingDown && !_controlActionReceived) {
        await _showAndFocus();
        if (_lastWindowBounds == null) {
          await _rememberBoundsFromWindow();
        }
      }
    } catch (_) {
      await dispose();
      rethrow;
    }
  }

  Future<void> applyControlAction(String action, String? command) async {
    _controlActionReceived = true;
    final trimmedCommand = command?.trim();
    final hasCommand = trimmedCommand != null && trimmedCommand.isNotEmpty;
    if (hasCommand && !_isKnownCommand(trimmedCommand)) {
      throw FwControlActionException('未知应用命令: $trimmedCommand');
    }

    switch (action) {
      case 'show':
        if (hasCommand) {
          await onCommand?.call(trimmedCommand);
        }
        await _showAndFocus();
      case 'hide':
        await _hideWithoutAnimation();
      case 'toggle':
        if (hasCommand) {
          await onCommand?.call(trimmedCommand);
          await _showAndFocus();
        } else if (await driver.isVisible() && !await driver.isMinimized()) {
          await _hideWithoutAnimation();
        } else {
          await _showAndFocus();
        }
      case 'close':
        await requestShutdown();
      default:
        throw FwControlActionException('未知窗口指令: $action');
    }
  }

  bool _isKnownCommand(String commandId) {
    if (availableCommands.isEmpty) return true;
    return availableCommands.any((item) => item.id == commandId);
  }

  Future<void> showFromTray() => _showAndFocus();

  void handleWindowBlur() {
    if (!autoHideOnBlur || hasActiveNativeDialog || _shuttingDown) return;
    _blurHideTimer?.cancel();
    _blurHideTimer = Timer(focusHideDelay, () {
      unawaited(_hideIfStillUnfocused());
    });
  }

  Future<void> _hideIfStillUnfocused() async {
    if (_shuttingDown || hasActiveNativeDialog) return;
    if (!await driver.isVisible() || _shuttingDown) return;
    if (await driver.isFocused() || _shuttingDown || hasActiveNativeDialog) {
      return;
    }
    await _hideWithoutAnimation();
  }

  Future<void> handleWindowBoundsChanged() async {
    if (_shuttingDown) return;
    await _rememberBoundsFromWindow();
    final seq = ++_boundsReportSeq;
    _boundsTimer?.cancel();
    _boundsTimer = Timer(boundsReportDelay, () {
      unawaited(_flushBoundsChange(seq));
    });
  }

  Future<void> _flushBoundsChange(int seq) async {
    if (seq != _boundsReportSeq || _shuttingDown) return;
    await _rememberBoundsFromWindow();
    _persistRememberedBounds();
    if (args.launched) {
      await _reportRememberedBounds();
    }
  }

  Future<void> handleWindowCloseRequested() async {
    if (_shuttingDown) return;
    if (args.isStandalone) {
      await _hideToTray();
      return;
    }
    await requestShutdown();
  }

  Future<void> requestShutdown() async {
    if (_shuttingDown) return;
    _shuttingDown = true;
    if (await driver.isVisible()) {
      await _rememberBoundsFromWindow();
    }
    _persistRememberedBounds();
    if (args.launched) {
      await _reportRememberedBounds();
    }
    await dispose();
    await driver.destroyWindow();
  }

  Future<void> dispose() async {
    _boundsTimer?.cancel();
    _blurHideTimer?.cancel();
    final hook = _onDisposeHook;
    if (hook != null) {
      await hook();
    }
    await driver.removeTray();
    await _singleInstance?.dispose();
    _singleInstance = null;
    await _controlServer?.close();
    _controlServer = null;
    await driver.dispose();
  }

  Future<void> _hideToTray() async {
    _blurHideTimer?.cancel();
    await _rememberBoundsFromWindow();
    if (_isMaximized) {
      _pendingRestoreMaximized = true;
    }
    _persistRememberedBounds();
    await driver.hideOffscreenNoAnim();
  }

  Future<void> _hideWithoutAnimation() async {
    _blurHideTimer?.cancel();
    await _rememberBoundsFromWindow();
    if (_isMaximized) {
      _pendingRestoreMaximized = true;
    }
    _persistRememberedBounds();
    if (args.launched) {
      await _reportRememberedBounds();
    }
    await driver.hideOffscreenNoAnim();
  }

  Future<void> _showAndFocus() async {
    _blurHideTimer?.cancel();
    final bounds = _lastWindowBounds;
    final shouldMaximize = _pendingRestoreMaximized;
    _pendingRestoreMaximized = false;
    final alreadyMaximized = await driver.isMaximized();
    if (bounds != null && !(shouldMaximize && alreadyMaximized)) {
      await driver.setPhysicalBounds(bounds);
    }
    await driver.showAndFocus(maximize: shouldMaximize);
  }

  Future<void> _rememberBoundsFromWindow() async {
    if (await driver.isMinimized()) return;
    final maximized = await driver.isMaximized();
    _isMaximized = maximized;
    if (maximized) return;
    final current = await driver.getPhysicalBounds();
    if (current != null) {
      _rememberBounds(current);
    }
  }

  void _rememberBounds(WindowBounds bounds) {
    if (!bounds.isValid) return;
    _lastWindowBounds = bounds;
  }

  void _persistRememberedBounds() {
    final bounds = _lastWindowBounds;
    if (bounds == null || !bounds.isValid) return;
    final snapshot = PersistedWindowBounds(
      x: bounds.x,
      y: bounds.y,
      width: bounds.width,
      height: bounds.height,
      maximized: _isMaximized,
    );
    if (_lastPersistedBounds == snapshot) return;
    try {
      savePersistedBoundsSync(config.windowBoundsPath, snapshot);
      _lastPersistedBounds = snapshot;
    } on FileSystemException catch (error) {
      stderr.writeln('[fw-runtime] 写入窗口边界失败: ${error.message}');
    }
  }

  Future<void> _reportRememberedBounds() async {
    final bounds = _lastWindowBounds;
    if (bounds == null || !bounds.isValid) return;
    await driver.writeStdoutLine(
      jsonEncode({
        'type': 'fw-app-window-bounds',
        'windowBounds': bounds.toJson(),
      }),
    );
  }
}

class _WindowManagerBridge with WindowListener {
  _WindowManagerBridge(this._coordinator);

  final FwRuntimeCoordinator _coordinator;

  @override
  void onWindowBlur() => _coordinator.handleWindowBlur();

  @override
  void onWindowMove() => unawaited(_coordinator.handleWindowBoundsChanged());

  @override
  void onWindowResize() => unawaited(_coordinator.handleWindowBoundsChanged());

  @override
  void onWindowMaximize() =>
      unawaited(_coordinator.handleWindowBoundsChanged());

  @override
  void onWindowUnmaximize() =>
      unawaited(_coordinator.handleWindowBoundsChanged());

  @override
  void onWindowClose() => unawaited(_coordinator.handleWindowCloseRequested());
}

/// Windows 桌面端全局 FastWindow 运行时单例入口（移动端完全跳过，保持原生行为）。
class FwDesktopRuntime {
  static FwDesktopRuntime? _instance;
  static FwDesktopRuntime? get current => _instance;

  FwDesktopRuntime._({
    required this.appId,
    required this.appName,
    required this.baseDesktopIdentifier,
    required this.args,
    required this.config,
    required SingleInstanceManager earlySingleInstance,
    required List<(String, String?)> pendingForwardedActions,
  }) : _earlySingleInstance = earlySingleInstance,
       _pendingForwardedActions = pendingForwardedActions;

  final String appId;
  final String appName;
  final String baseDesktopIdentifier;
  final FwArgs args;
  final LaunchConfig config;
  SingleInstanceManager? _earlySingleInstance;
  final List<(String, String?)> _pendingForwardedActions;
  FwRuntimeCoordinator? _coordinator;

  FwRuntimeCoordinator? get coordinator => _coordinator;

  /// Windows 桌面端启动前准备：
  /// 1. 解析 `--fw-*` 与 `CLI > Env > launch.local.json > 默认值`（非法即退出，绝不静默回退）；
  /// 2. 立即探测并转发至已运行单实例，或尽早占位单实例服务以收窄并发双开窗口；
  /// 3. 将全仓 `path_provider` 与经典/异步 `SharedPreferences` 统一收口至 `<instanceRoot>/user-data/`。
  static Future<bool> bootstrapDesktop(
    List<String> cliArgs, {
    required String appId,
    required String appName,
    required String baseDesktopIdentifier,
  }) async {
    if (!Platform.isWindows) return true;

    final fwArgs = FwArgs.parse(cliArgs);
    final launchConfig = LaunchConfig.loadFromRuntime(cliArgs);
    final desktopId = launchConfig.desktopIdentifier(baseDesktopIdentifier);
    final single = SingleInstanceManager(
      appId: appId,
      desktopIdentifier: desktopId,
      stateFilePath: launchConfig.singleInstanceStatePath(
        desktopIdentifier: desktopId,
      ),
    );
    if (await single.forwardToExisting(fwArgs)) {
      return false;
    }
    if (fwArgs.action == 'close') {
      return false;
    }

    installPortableStorage(launchConfig.userDataDir);

    final pending = <(String, String?)>[];
    late final FwDesktopRuntime runtime;
    await single.startPrimary(
      onAction: (action, command) async {
        final coord = runtime._coordinator;
        if (coord != null) {
          await coord.applyControlAction(action, command);
        } else {
          pending.add((action, command));
        }
      },
    );

    runtime = FwDesktopRuntime._(
      appId: appId,
      appName: appName,
      baseDesktopIdentifier: baseDesktopIdentifier,
      args: fwArgs,
      config: launchConfig,
      earlySingleInstance: single,
      pendingForwardedActions: pending,
    );
    _instance = runtime;
    return true;
  }

  Future<void> attachWindow({
    List<FwCommandDescriptor> availableCommands = const [],
    FwCommandHandler? onCommand,
  }) async {
    if (!Platform.isWindows) return;
    await windowManager.ensureInitialized();
    await windowManager.setPreventClose(true);
    await windowManager.setMinimumSize(kDefaultDesktopMinLogicalSize);

    FwRuntimeCoordinator? holder;
    _WindowManagerBridge? bridge;
    final driver = WindowsFwWindowDriver(
      onTrayShow: () async => holder?.showFromTray(),
      onTrayQuit: () async => holder?.requestShutdown(),
    );
    final earlySingle = _earlySingleInstance;
    _earlySingleInstance = null;
    final coordinator = FwRuntimeCoordinator(
      appId: appId,
      appName: appName,
      baseDesktopIdentifier: baseDesktopIdentifier,
      args: args,
      config: config,
      driver: driver,
      availableCommands: availableCommands,
      onCommand: onCommand,
      existingSingleInstance: earlySingle,
      onDisposeHook: () async {
        final attached = bridge;
        if (attached != null) {
          bridge = null;
          windowManager.removeListener(attached);
        }
      },
    );
    holder = coordinator;
    _coordinator = coordinator;
    bridge = _WindowManagerBridge(coordinator);
    windowManager.addListener(bridge!);

    try {
      await coordinator.initializeWindowAndServers();
      if (_pendingForwardedActions.isNotEmpty) {
        final queued = List<(String, String?)>.from(_pendingForwardedActions);
        _pendingForwardedActions.clear();
        for (final (action, command) in queued) {
          await coordinator.applyControlAction(action, command);
        }
      }
    } catch (_) {
      await disposeAll();
      rethrow;
    }
  }

  Future<void> disposeAll() async {
    final coord = _coordinator;
    _coordinator = null;
    if (coord != null) {
      await coord.dispose();
    }
    final early = _earlySingleInstance;
    _earlySingleInstance = null;
    if (early != null) {
      await early.dispose();
    }
    if (_instance == this) {
      _instance = null;
    }
  }
}

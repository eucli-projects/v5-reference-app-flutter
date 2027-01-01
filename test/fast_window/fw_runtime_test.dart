import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:v5_reference_app_flutter/fast_window/control_server.dart';
import 'package:v5_reference_app_flutter/fast_window/fw_args.dart';
import 'package:v5_reference_app_flutter/fast_window/fw_runtime.dart';
import 'package:v5_reference_app_flutter/fast_window/launch_config.dart';
import 'package:v5_reference_app_flutter/fast_window/native_dialog_guard.dart';
import 'package:v5_reference_app_flutter/fast_window/window_bounds.dart';

class _FakeWindowDriver implements FwWindowDriver {
  WindowBounds? bounds = const WindowBounds(
    x: 120,
    y: 100,
    width: 1120,
    height: 740,
  );
  List<MonitorRect> monitors = const [
    MonitorRect(x: 0, y: 0, width: 1920, height: 1080),
  ];
  bool visible = false;
  bool focused = false;
  bool minimized = false;
  bool maximized = false;
  bool? alwaysOnTop;
  bool? skipTaskbar;
  bool trayInstalled = false;
  bool destroyed = false;
  bool disposed = false;
  bool throwOnWriteStdout = false;
  final List<String> stdoutLines = [];
  final List<WindowBounds> appliedBounds = [];
  final List<bool> showMaximizeCalls = [];

  @override
  Future<WindowBounds?> getPhysicalBounds() async => bounds;

  @override
  Future<void> setPhysicalBounds(WindowBounds next) async {
    bounds = next;
    appliedBounds.add(next);
  }

  @override
  Future<List<MonitorRect>> getMonitorRects() async => monitors;

  @override
  Future<void> hideOffscreenNoAnim() async {
    if (!maximized) {
      bounds = const WindowBounds(
        x: -10000,
        y: -10000,
        width: 1120,
        height: 740,
      );
    }
    visible = false;
    focused = false;
  }

  @override
  Future<void> showAndFocus({required bool maximize}) async {
    showMaximizeCalls.add(maximize);
    visible = true;
    focused = true;
    minimized = false;
    maximized = maximize;
  }

  @override
  Future<bool> isVisible() async => visible;

  @override
  Future<bool> isFocused() async => focused;

  @override
  Future<bool> isMinimized() async => minimized;

  @override
  Future<bool> isMaximized() async => maximized;

  @override
  Future<void> setAlwaysOnTop(bool value) async {
    alwaysOnTop = value;
  }

  @override
  Future<void> setSkipTaskbar(bool value) async {
    skipTaskbar = value;
  }

  @override
  Future<void> installTray({
    required String tooltip,
    required String showLabel,
    required String quitLabel,
  }) async {
    trayInstalled = true;
  }

  @override
  Future<void> removeTray() async {
    trayInstalled = false;
  }

  @override
  Future<void> destroyWindow() async {
    destroyed = true;
  }

  @override
  Future<void> writeStdoutLine(String line) async {
    if (throwOnWriteStdout) {
      throw const FileSystemException('stdout pipe broken');
    }
    stdoutLines.add(line);
  }

  @override
  Future<void> dispose() async {
    disposed = true;
  }
}

void main() {
  group('FwRuntimeCoordinator', () {
    late Directory tempDir;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('fw_runtime_test_');
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    LaunchConfig makeConfig() => LaunchConfig.resolve(
      exeDir: tempDir.path,
      fileConfig: const LaunchConfig.empty(),
      env: const {},
      cliArgs: ['--data-dir', tempDir.path, '--instance', 'unit'],
    );

    test(
      'cold-start hide captures valid onscreen bounds before hiding and restores on show',
      () async {
        final driver = _FakeWindowDriver();
        final commands = <String>[];
        final coordinator = FwRuntimeCoordinator(
          appId: 'v5-reference-app-flutter',
          appName: 'v5 Reference App Flutter',
          baseDesktopIdentifier: 'com.fastwindow.v5_reference_app_flutter',
          args: const FwArgs(
            launched: true,
            action: 'hide',
            mode: 'default',
            command: 'open-settings',
          ),
          config: makeConfig(),
          driver: driver,
          availableCommands: const [
            FwCommandDescriptor(id: 'open-overview', title: '打开概览页'),
            FwCommandDescriptor(id: 'open-settings', title: '打开设置页'),
          ],
          onCommand: commands.add,
          focusHideDelay: const Duration(milliseconds: 20),
          boundsReportDelay: const Duration(milliseconds: 20),
        );
        addTearDown(coordinator.dispose);

        await coordinator.initializeWindowAndServers();

        expect(driver.skipTaskbar, isTrue);
        expect(driver.alwaysOnTop, isTrue);
        expect(driver.visible, isFalse);
        expect(commands, ['open-settings']);

        expect(driver.stdoutLines.length, greaterThanOrEqualTo(2));
        final first = jsonDecode(driver.stdoutLines[0]) as Map<String, dynamic>;
        final second =
            jsonDecode(driver.stdoutLines[1]) as Map<String, dynamic>;
        expect(first['type'], 'fw-app-control-ready');
        expect(second['type'], 'fw-app-commands');

        await coordinator.applyControlAction('show', 'open-overview');
        expect(driver.visible, isTrue);
        expect(driver.bounds?.isValid, isTrue);
        expect(driver.bounds?.x, 120);
        expect(commands, ['open-settings', 'open-overview']);

        // toggle with command shows and dispatches instead of hiding
        await coordinator.applyControlAction('toggle', 'open-settings');
        expect(driver.visible, isTrue);
        expect(commands.last, 'open-settings');

        // minimized toggle restores instead of hiding
        driver.minimized = true;
        await coordinator.applyControlAction('toggle', null);
        expect(driver.visible, isTrue);
        expect(driver.minimized, isFalse);

        // Unknown command & unknown action fail fast
        await expectLater(
          coordinator.applyControlAction('show', 'no-such-cmd'),
          throwsA(isA<FwControlActionException>()),
        );
        await expectLater(
          coordinator.applyControlAction('bogus-action', null),
          throwsA(isA<FwControlActionException>()),
        );
      },
    );

    test(
      'host modes window/top/default, blur refocus cancel, and nested dialog guard unwinding',
      () async {
        // window mode: no alwaysOnTop, no autoHideOnBlur
        final winDriver = _FakeWindowDriver();
        final winCoord = FwRuntimeCoordinator(
          appId: 'v5-reference-app-flutter',
          appName: 'v5 Reference App Flutter',
          baseDesktopIdentifier: 'com.fastwindow.v5_reference_app_flutter',
          args: const FwArgs(launched: true, action: 'show', mode: 'window'),
          config: makeConfig(),
          driver: winDriver,
          focusHideDelay: const Duration(milliseconds: 15),
        );
        addTearDown(winCoord.dispose);
        await winCoord.initializeWindowAndServers();
        expect(winDriver.alwaysOnTop, isNull);
        expect(winCoord.autoHideOnBlur, isFalse);
        winDriver.focused = false;
        winCoord.handleWindowBlur();
        await Future<void>.delayed(const Duration(milliseconds: 35));
        expect(winDriver.visible, isTrue);

        // default mode: nested dialog guard + exception unwind + refocus cancel
        final defDriver = _FakeWindowDriver();
        final defCoord = FwRuntimeCoordinator(
          appId: 'v5-reference-app-flutter',
          appName: 'v5 Reference App Flutter',
          baseDesktopIdentifier: 'com.fastwindow.v5_reference_app_flutter',
          args: const FwArgs(launched: true, action: 'show', mode: 'default'),
          config: makeConfig(),
          driver: defDriver,
          focusHideDelay: const Duration(milliseconds: 25),
        );
        addTearDown(defCoord.dispose);
        await defCoord.initializeWindowAndServers();

        // Refocus before timer fires cancels auto-hide
        defDriver.focused = false;
        defCoord.handleWindowBlur();
        defDriver.focused = true;
        await Future<void>.delayed(const Duration(milliseconds: 45));
        expect(defDriver.visible, isTrue);

        // Nested guard with throwing inner dialog properly decrements counter
        await defCoord.runWithNativeDialogGuard(() async {
          expect(defCoord.hasActiveNativeDialog, isTrue);
          await expectLater(
            defCoord.runWithNativeDialogGuard<void>(
              () async => throw StateError('dialog error'),
            ),
            throwsStateError,
          );
          expect(defCoord.hasActiveNativeDialog, isTrue);
        });
        expect(defCoord.hasActiveNativeDialog, isFalse);

        // Standalone passthrough helper works when FwDesktopRuntime.current == null
        expect(await runWithFwNativeDialogGuard(() async => 'ok'), 'ok');

        // Unguarded blur hides cleanly
        defDriver.focused = false;
        defCoord.handleWindowBlur();
        await Future<void>.delayed(const Duration(milliseconds: 45));
        expect(defDriver.visible, isFalse);
      },
    );

    test(
      'handles partial bounds, monitor fallback, debounce reporting, maximized hide->show, action=close, and init rollback',
      () async {
        // 1. args.action == 'close' shuts down immediately without announcing ready
        final closeDriver = _FakeWindowDriver();
        final closeCoord = FwRuntimeCoordinator(
          appId: 'v5-reference-app-flutter',
          appName: 'v5 Reference App Flutter',
          baseDesktopIdentifier: 'com.fastwindow.v5_reference_app_flutter',
          args: const FwArgs(launched: true, action: 'close', mode: 'default'),
          config: makeConfig(),
          driver: closeDriver,
        );
        await closeCoord.initializeWindowAndServers();
        expect(closeDriver.destroyed, isTrue);
        expect(closeDriver.stdoutLines, isEmpty);

        // 2. Partial bounds + monitor fallback when getPhysicalBounds returns null + maximized restore
        final driver = _FakeWindowDriver()..bounds = null;
        final coord = FwRuntimeCoordinator(
          appId: 'v5-reference-app-flutter',
          appName: 'v5 Reference App Flutter',
          baseDesktopIdentifier: 'com.fastwindow.v5_reference_app_flutter',
          args: const FwArgs(launched: true, action: 'show', mode: 'top'),
          config: makeConfig(),
          driver: driver,
          boundsReportDelay: const Duration(milliseconds: 20),
        );
        addTearDown(coord.dispose);
        await coord.initializeWindowAndServers();
        expect(driver.alwaysOnTop, isTrue);
        expect(driver.bounds?.isValid, isTrue);

        // Debounced bounds reporting coalesces rapid moves
        driver.bounds = const WindowBounds(
          x: 200,
          y: 150,
          width: 900,
          height: 650,
        );
        await coord.handleWindowBoundsChanged();
        driver.bounds = const WindowBounds(
          x: 240,
          y: 160,
          width: 920,
          height: 660,
        );
        await coord.handleWindowBoundsChanged();
        await Future<void>.delayed(const Duration(milliseconds: 50));
        final boundsEvents = driver.stdoutLines
            .map((l) => jsonDecode(l) as Map<String, dynamic>)
            .where((e) => e['type'] == 'fw-app-window-bounds')
            .toList();
        expect(boundsEvents, hasLength(1));
        expect(
          (boundsEvents.first['windowBounds'] as Map<String, dynamic>)['x'],
          240,
        );

        // Maximized hide -> show preserves maximize without shrinking zoomed HWND
        driver.maximized = true;
        await coord.handleWindowBoundsChanged();
        final appliedBeforeShow = driver.appliedBounds.length;
        await coord.applyControlAction('hide', null);
        await coord.applyControlAction('show', null);
        expect(driver.showMaximizeCalls.last, isTrue);
        expect(driver.appliedBounds.length, appliedBeforeShow);

        // Hosted close destroys window
        await coord.handleWindowCloseRequested();
        expect(driver.destroyed, isTrue);

        // 3. Init failure rolls back & disposes driver/tray cleanly
        final failDriver = _FakeWindowDriver()..throwOnWriteStdout = true;
        final failCoord = FwRuntimeCoordinator(
          appId: 'v5-reference-app-flutter',
          appName: 'v5 Reference App Flutter',
          baseDesktopIdentifier: 'com.fastwindow.v5_reference_app_flutter',
          args: const FwArgs.defaults(),
          config: makeConfig(),
          driver: failDriver,
        );
        await expectLater(
          failCoord.initializeWindowAndServers(),
          throwsA(isA<FileSystemException>()),
        );
        expect(failDriver.trayInstalled, isFalse);
        expect(failDriver.disposed, isTrue);
      },
    );

    test(
      'standalone mode installs tray, hides to tray on close, and suppresses stdout bounds events',
      () async {
        final driver = _FakeWindowDriver();
        final coordinator = FwRuntimeCoordinator(
          appId: 'v5-reference-app-flutter',
          appName: 'v5 Reference App Flutter',
          baseDesktopIdentifier: 'com.fastwindow.v5_reference_app_flutter',
          args: const FwArgs.defaults(),
          config: makeConfig(),
          driver: driver,
          boundsReportDelay: const Duration(milliseconds: 15),
        );
        addTearDown(coordinator.dispose);

        await coordinator.initializeWindowAndServers();
        expect(driver.skipTaskbar, isFalse);
        expect(driver.alwaysOnTop, isFalse);
        expect(driver.trayInstalled, isTrue);
        expect(driver.visible, isTrue);

        driver.bounds = const WindowBounds(
          x: 300,
          y: 200,
          width: 1000,
          height: 700,
        );
        await coordinator.handleWindowBoundsChanged();
        await Future<void>.delayed(const Duration(milliseconds: 40));
        expect(
          driver.stdoutLines.where((l) => l.contains('fw-app-window-bounds')),
          isEmpty,
        );

        await coordinator.handleWindowCloseRequested();
        expect(driver.visible, isFalse);
        expect(driver.destroyed, isFalse);

        await coordinator.showFromTray();
        expect(driver.visible, isTrue);

        await coordinator.requestShutdown();
        expect(driver.destroyed, isTrue);
        expect(driver.trayInstalled, isFalse);
      },
    );
  });
}

import 'dart:io';

import 'package:flutter/material.dart';

import 'app/app.dart';
import 'app/app_identity.dart';
import 'app/app_state.dart';
import 'fast_window/control_server.dart';
import 'fast_window/fw_runtime.dart';

List<FwCommandDescriptor> _buildCommandDescriptors() => AppDestination.values
    .map(
      (item) =>
          FwCommandDescriptor(id: item.commandId, title: item.commandTitle),
    )
    .toList(growable: false);

AppRuntimeInfo _buildRuntimeInfo(FwDesktopRuntime? desktopRuntime) {
  if (desktopRuntime != null) {
    final summary = desktopRuntime.args.launched
        ? 'Windows · FastWindow 宿主模式（${desktopRuntime.args.mode}）'
        : 'Windows · 独立托盘模式';
    return AppRuntimeInfo(
      modeSummary: summary,
      launchConfig: desktopRuntime.config,
    );
  }
  if (Platform.isAndroid) {
    return const AppRuntimeInfo.mobile(modeSummary: 'Android · 原生移动模式');
  }
  if (Platform.isIOS) {
    return const AppRuntimeInfo.mobile(modeSummary: 'iOS · 原生移动模式');
  }
  return AppRuntimeInfo(modeSummary: '${Platform.operatingSystem} · 标准模式');
}

Future<Never> _failDesktopStartup(String message, int exitCode) async {
  await FwDesktopRuntime.current?.disposeAll();
  stderr.writeln(message);
  await stderr.flush();
  exit(exitCode);
}

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();

  if (Platform.isWindows) {
    try {
      final shouldContinue = await FwDesktopRuntime.bootstrapDesktop(
        args,
        appId: AppIdentity.appId,
        appName: AppIdentity.appName,
        baseDesktopIdentifier: AppIdentity.baseDesktopIdentifier,
      );
      if (!shouldContinue) {
        exit(0);
      }
    } on FormatException catch (error) {
      await _failDesktopStartup('启动配置非法: ${error.message}', 2);
    } catch (error) {
      await _failDesktopStartup('桌面运行时初始化失败: $error', 1);
    }
  }

  final desktopRuntime = FwDesktopRuntime.current;
  final appState = AppState(storage: SharedPreferencesAppStorage());
  try {
    await appState.load();
  } catch (error) {
    if (Platform.isWindows) {
      await _failDesktopStartup('加载应用配置失败: $error', 1);
    }
    // 移动端容错：不因首帧前读取异常卡死启动画面。
    stderr.writeln('加载应用配置失败: $error');
  }

  // 在首帧挂载前预应用冷启动 --fw-command，消除窗口首次显示时的页面闪烁。
  final initialCommand = desktopRuntime?.args.command?.trim();
  if (initialCommand != null && initialCommand.isNotEmpty) {
    appState.handleCommand(initialCommand);
  }

  runApp(
    ReferenceApp(
      state: appState,
      runtimeInfo: _buildRuntimeInfo(desktopRuntime),
    ),
  );

  if (desktopRuntime != null) {
    try {
      await desktopRuntime.attachWindow(
        availableCommands: _buildCommandDescriptors(),
        onCommand: appState.handleCommand,
      );
    } catch (error) {
      await _failDesktopStartup('桌面窗口附着失败: $error', 1);
    }
  }
}

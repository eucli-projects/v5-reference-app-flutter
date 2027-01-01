import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import 'fw_runtime.dart';
import 'window_bounds.dart';

/// 与 Windows 原生 `windows/runner/fw_shell.cpp` 通信的桌面壳适配驱动。
class WindowsFwWindowDriver implements FwWindowDriver {
  WindowsFwWindowDriver({
    required Future<void> Function() onTrayShow,
    required Future<void> Function() onTrayQuit,
    MethodChannel? channel,
  }) : _onTrayShow = onTrayShow,
       _onTrayQuit = onTrayQuit,
       _channel = channel ?? defaultChannel {
    _channel.setMethodCallHandler(_handleNativeCall);
  }

  static const String channelName =
      'com.fastwindow.v5_reference_app_flutter/shell';
  static const MethodChannel defaultChannel = MethodChannel(channelName);

  final MethodChannel _channel;
  final Future<void> Function() _onTrayShow;
  final Future<void> Function() _onTrayQuit;

  Future<void> _handleNativeCall(MethodCall call) async {
    switch (call.method) {
      case 'onTrayShow':
        await _onTrayShow();
      case 'onTrayQuit':
        await _onTrayQuit();
    }
  }

  @override
  Future<WindowBounds?> getPhysicalBounds() async {
    final raw = await _channel.invokeMapMethod<String, dynamic>(
      'getPhysicalBounds',
    );
    if (raw == null) return null;
    final x = raw['x'];
    final y = raw['y'];
    final width = raw['width'];
    final height = raw['height'];
    if (x is! int || y is! int || width is! int || height is! int) return null;
    return WindowBounds(x: x, y: y, width: width, height: height);
  }

  @override
  Future<void> setPhysicalBounds(WindowBounds next) async {
    await _channel.invokeMethod<void>('setPhysicalBounds', next.toJson());
  }

  @override
  Future<List<MonitorRect>> getMonitorRects() async {
    final rawList = await _channel.invokeListMethod<Object?>('getMonitorRects');
    if (rawList == null) return const [];
    final out = <MonitorRect>[];
    for (final item in rawList) {
      if (item is Map<Object?, Object?>) {
        final x = item['x'];
        final y = item['y'];
        final width = item['width'];
        final height = item['height'];
        if (x is int &&
            y is int &&
            width is int &&
            height is int &&
            width > 0 &&
            height > 0) {
          out.add(MonitorRect(x: x, y: y, width: width, height: height));
        }
      }
    }
    return out;
  }

  @override
  Future<void> hideOffscreenNoAnim() async {
    await _channel.invokeMethod<void>('hideOffscreenNoAnim');
  }

  @override
  Future<void> showAndFocus({required bool maximize}) async {
    await _channel.invokeMethod<void>('showAndFocus', {'maximize': maximize});
  }

  @override
  Future<bool> isVisible() async {
    return (await _channel.invokeMethod<bool>('isVisible')) ?? false;
  }

  @override
  Future<bool> isFocused() async {
    return (await _channel.invokeMethod<bool>('isFocused')) ?? false;
  }

  @override
  Future<bool> isMinimized() async {
    return (await _channel.invokeMethod<bool>('isMinimized')) ?? false;
  }

  @override
  Future<bool> isMaximized() async {
    return (await _channel.invokeMethod<bool>('isMaximized')) ?? false;
  }

  @override
  Future<void> setAlwaysOnTop(bool value) async {
    await _channel.invokeMethod<void>('setAlwaysOnTop', {'value': value});
  }

  @override
  Future<void> setSkipTaskbar(bool value) async {
    await _channel.invokeMethod<void>('setSkipTaskbar', {'value': value});
  }

  @override
  Future<void> installTray({
    required String tooltip,
    required String showLabel,
    required String quitLabel,
  }) async {
    await _channel.invokeMethod<void>('installTray', {
      'tooltip': tooltip,
      'showLabel': showLabel,
      'quitLabel': quitLabel,
    });
  }

  @override
  Future<void> removeTray() async {
    await _channel.invokeMethod<void>('removeTray');
  }

  @override
  Future<void> destroyWindow() async {
    await _channel.invokeMethod<void>('destroyWindow');
  }

  @override
  Future<void> writeStdoutLine(String line) async {
    // 同步经 Win32 STD_OUTPUT_HANDLE 管道直写，规避 GUI 子系统 CRT 缓冲吞输出。
    try {
      await _channel.invokeMethod<void>('writeStdoutLine', {'line': line});
    } on MissingPluginException {
      try {
        stdout.writeln(line);
        await stdout.flush();
      } on StdoutException {
        // GUI process without attached stdout stream.
      }
    }
  }

  @override
  Future<void> dispose() async {
    _channel.setMethodCallHandler(null);
  }
}

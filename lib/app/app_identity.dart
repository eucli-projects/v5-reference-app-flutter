import '../fast_window/launch_config.dart';

/// 应用身份单一事实源（与 `fw-app.json`、`windows/CMakeLists.txt` 及平台清单保持同步）。
abstract final class AppIdentity {
  static const String appId = 'v5-reference-app-flutter';
  static const String appName = 'v5 Reference App Flutter';
  static const String baseDesktopIdentifier =
      'com.fastwindow.v5_reference_app_flutter';
}

/// 注入到界面层的运行环境只读快照，隔离平台探测与全局桌面单例依赖。
class AppRuntimeInfo {
  const AppRuntimeInfo({required this.modeSummary, this.launchConfig});

  const AppRuntimeInfo.mobile({String modeSummary = '原生移动模式'})
    : this(modeSummary: modeSummary);

  final String modeSummary;
  final LaunchConfig? launchConfig;
}

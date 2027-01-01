import 'package:flutter/material.dart';

import 'app_identity.dart';
import 'app_shell.dart';
import 'app_state.dart';
import 'theme_tokens.dart';

/// 模板根应用组件：仅在主题或强调色变化时重建 `MaterialApp`，避免导航或笔记更新引发整树重算主题。
class ReferenceApp extends StatelessWidget {
  const ReferenceApp({
    super.key,
    required this.state,
    this.runtimeInfo = const AppRuntimeInfo.mobile(),
  });

  final AppState state;
  final AppRuntimeInfo runtimeInfo;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<AppThemeSettings>(
      valueListenable: state.themeListenable,
      builder: (context, themeSettings, _) => MaterialApp(
        title: AppIdentity.appName,
        debugShowCheckedModeBanner: false,
        themeMode: themeSettings.themeMode,
        theme: buildAppTheme(
          brightness: Brightness.light,
          accent: themeSettings.accent,
        ),
        darkTheme: buildAppTheme(
          brightness: Brightness.dark,
          accent: themeSettings.accent,
        ),
        home: AppShell(state: state, runtimeInfo: runtimeInfo),
      ),
    );
  }
}

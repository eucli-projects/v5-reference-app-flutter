import 'package:flutter/material.dart';

import '../features/overview_page.dart';
import '../features/settings_page.dart';
import 'app_identity.dart';
import 'app_state.dart';
import 'override_badge.dart';
import 'theme_tokens.dart';

/// 响应式跨端外壳：桌面宽屏使用左侧 NavigationRail，移动窄屏自动切换底部 NavigationBar。
class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.state, required this.runtimeInfo});

  final AppState state;
  final AppRuntimeInfo runtimeInfo;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        final selectedIndex = state.destination.index;
        final body = switch (state.destination) {
          AppDestination.overview => OverviewPage(
            state: state,
            runtimeInfo: runtimeInfo,
          ),
          AppDestination.settings => SettingsPage(
            state: state,
            runtimeInfo: runtimeInfo,
          ),
        };

        return LayoutBuilder(
          builder: (context, constraints) {
            final useRail = constraints.maxWidth >= AppBreakpoints.rail;
            return Scaffold(
              appBar: AppBar(
                title: const Text(AppIdentity.appName),
                actions: [FwOverrideBadge(config: runtimeInfo.launchConfig)],
              ),
              body: useRail
                  ? Row(
                      children: [
                        SafeArea(
                          right: false,
                          child: NavigationRail(
                            key: const Key('app-navigation-rail'),
                            selectedIndex: selectedIndex,
                            onDestinationSelected: (index) => state
                                .setDestination(AppDestination.values[index]),
                            destinations: [
                              for (final item in AppDestination.values)
                                NavigationRailDestination(
                                  icon: Icon(item.icon),
                                  selectedIcon: Icon(item.selectedIcon),
                                  label: Text(item.navLabel),
                                ),
                            ],
                          ),
                        ),
                        const VerticalDivider(
                          width: AppLayout.hairline,
                          thickness: AppLayout.hairline,
                        ),
                        Expanded(child: body),
                      ],
                    )
                  : body,
              bottomNavigationBar: useRail
                  ? null
                  : NavigationBar(
                      key: const Key('app-navigation-bar'),
                      selectedIndex: selectedIndex,
                      onDestinationSelected: (index) =>
                          state.setDestination(AppDestination.values[index]),
                      destinations: [
                        for (final item in AppDestination.values)
                          NavigationDestination(
                            icon: Icon(item.icon),
                            selectedIcon: Icon(item.selectedIcon),
                            label: item.navLabel,
                          ),
                      ],
                    ),
            );
          },
        );
      },
    );
  }
}

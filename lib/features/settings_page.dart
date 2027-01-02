import 'dart:async';

import 'package:flutter/material.dart';

import '../app/app_identity.dart';
import '../app/app_state.dart';
import '../app/theme_tokens.dart';

/// 设置页：主题明暗、主题强调色与运行隔离路径核查。
class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.state,
    required this.runtimeInfo,
  });

  final AppState state;
  final AppRuntimeInfo runtimeInfo;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  String? _persistError;

  Future<void> _updateThemeMode(ThemeMode next) async {
    setState(() {
      _persistError = null;
    });
    try {
      await widget.state.setThemeMode(next);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _persistError = '保存外观设置失败: $error';
      });
    }
  }

  Future<void> _updateAccent(AppAccentPreset next) async {
    setState(() {
      _persistError = null;
    });
    try {
      await widget.state.setAccent(next);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _persistError = '保存强调色失败: $error';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final config = widget.runtimeInfo.launchConfig;

    return ListView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: AppBreakpoints.maxContentWidth,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('外观与运行设置', style: theme.textTheme.headlineSmall),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  '集中式 Material 3 设计令牌配置与便携数据目录对照。',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('外观模式', style: theme.textTheme.titleMedium),
                        const SizedBox(height: AppSpacing.sm),
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final compact =
                                constraints.maxWidth <
                                AppBreakpoints.compactInfoRow;
                            return SegmentedButton<ThemeMode>(
                              key: const Key('settings-theme-mode'),
                              showSelectedIcon: !compact,
                              segments: [
                                ButtonSegment<ThemeMode>(
                                  value: ThemeMode.system,
                                  label: const Text('跟随系统'),
                                  icon: compact
                                      ? null
                                      : const Icon(
                                          Icons.brightness_auto_outlined,
                                        ),
                                ),
                                ButtonSegment<ThemeMode>(
                                  value: ThemeMode.light,
                                  label: const Text('浅色'),
                                  icon: compact
                                      ? null
                                      : const Icon(Icons.light_mode_outlined),
                                ),
                                ButtonSegment<ThemeMode>(
                                  value: ThemeMode.dark,
                                  label: const Text('深色'),
                                  icon: compact
                                      ? null
                                      : const Icon(Icons.dark_mode_outlined),
                                ),
                              ],
                              selected: {widget.state.themeMode},
                              onSelectionChanged: (selection) {
                                if (selection.isNotEmpty) {
                                  unawaited(_updateThemeMode(selection.first));
                                }
                              },
                            );
                          },
                        ),
                        const SizedBox(height: AppSpacing.lg),
                        Text('强调色预设', style: theme.textTheme.titleMedium),
                        const SizedBox(height: AppSpacing.sm),
                        Wrap(
                          spacing: AppSpacing.sm,
                          runSpacing: AppSpacing.sm,
                          children: [
                            for (final preset in AppAccentPreset.values)
                              ChoiceChip(
                                key: Key('settings-accent-${preset.id}'),
                                label: Text(preset.label),
                                selected: widget.state.accent == preset,
                                onSelected: (selected) {
                                  if (selected) {
                                    unawaited(_updateAccent(preset));
                                  }
                                },
                              ),
                          ],
                        ),
                        if (_persistError != null) ...[
                          const SizedBox(height: AppSpacing.md),
                          Text(
                            _persistError!,
                            key: const Key('settings-persist-error'),
                            style: theme.textTheme.labelLarge?.copyWith(
                              color: theme.colorScheme.error,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('实例与数据目录', style: theme.textTheme.titleMedium),
                        const SizedBox(height: AppSpacing.sm),
                        if (config == null)
                          Text(
                            '当前为原生移动运行模式，由系统管理应用沙箱偏好存储。',
                            style: theme.textTheme.bodyMedium,
                          )
                        else ...[
                          _PathDetail(
                            label: '生效用户数据目录',
                            value: config.userDataDir,
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          _PathDetail(
                            label: '默认便携数据目录',
                            value: config.defaultUserDataDir,
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          _PathDetail(
                            label: '当前实例状态',
                            value: config.hasOverrides
                                ? '已启用非默认启动覆写（共 ${config.activeOverrides.length} 项）'
                                : '默认正式实例',
                          ),
                          for (final item in config.activeOverrides) ...[
                            const SizedBox(height: AppSpacing.sm),
                            _PathDetail(
                              key: Key('settings-override-${item.key}'),
                              label:
                                  '${item.label}（来源：${item.source.displayLabel}）',
                              value: item.value,
                            ),
                          ],
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _PathDetail extends StatelessWidget {
  const _PathDetail({super.key, required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: theme.textTheme.labelMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        SelectableText(value, style: theme.textTheme.bodySmall),
      ],
    );
  }
}

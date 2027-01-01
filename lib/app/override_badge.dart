import 'dart:async';

import 'package:flutter/material.dart';

import '../fast_window/launch_config.dart';
import 'theme_tokens.dart';

/// 非默认启动覆写可见性徽章（遵循「唯一正式本体与可配置调试范式」规则 4）。
///
/// 正常默认启动时不渲染任何元素；存在 `--instance` / `--data-dir` 等覆写时在顶栏显著标示，
/// 点击后展示全部生效覆写值、来源与真实默认 `user-data/` 目录。
class FwOverrideBadge extends StatelessWidget {
  const FwOverrideBadge({super.key, this.config});

  final LaunchConfig? config;

  @override
  Widget build(BuildContext context) {
    final activeConfig = config;
    if (activeConfig == null || !activeConfig.hasOverrides) {
      return const SizedBox.shrink();
    }
    final inst = activeConfig.instance;
    final label = inst != null ? '隔离实例: $inst' : '自定义数据目录';
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final borderRadius = BorderRadius.circular(AppRadii.badge);

    return Padding(
      padding: const EdgeInsetsDirectional.only(end: AppSpacing.section),
      child: Tooltip(
        message: '查看当前非默认启动覆写详情',
        child: Semantics(
          button: true,
          label: label,
          child: Material(
            color: scheme.tertiaryContainer,
            borderRadius: borderRadius,
            child: InkWell(
              key: const Key('fw-override-badge'),
              borderRadius: borderRadius,
              onTap: () => _showOverrideDialog(context, activeConfig),
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: AppLayout.overrideBadgeMaxWidth,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.section,
                    vertical: AppSpacing.xs,
                  ),
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: scheme.onTertiaryContainer,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _showOverrideDialog(BuildContext context, LaunchConfig activeConfig) {
    final textTheme = Theme.of(context).textTheme;
    final maxDialogHeight =
        MediaQuery.sizeOf(context).height *
        AppLayout.overrideDialogMaxHeightFactor;
    unawaited(
      showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Row(
            children: [
              const Expanded(child: Text('当前生效的非默认启动覆写')),
              IconButton(
                key: const Key('fw-override-dialog-close'),
                tooltip: '关闭',
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.of(dialogContext).pop(),
              ),
            ],
          ),
          content: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: AppLayout.overrideDialogMaxWidth,
              maxHeight: maxDialogHeight,
            ),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final item in activeConfig.activeOverrides)
                    Padding(
                      padding: const EdgeInsets.only(
                        bottom: AppSpacing.section,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${item.label}（来源：${item.source.displayLabel}）',
                            style: textTheme.labelLarge,
                          ),
                          const SizedBox(height: AppSpacing.xs),
                          SelectableText(
                            item.value,
                            style: textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  Text('当前生效用户数据目录', style: textTheme.labelLarge),
                  const SizedBox(height: AppSpacing.xs),
                  SelectableText(
                    activeConfig.userDataDir,
                    style: textTheme.bodySmall,
                  ),
                  const SizedBox(height: AppSpacing.section),
                  Text('默认便携用户数据目录', style: textTheme.labelLarge),
                  const SizedBox(height: AppSpacing.xs),
                  SelectableText(
                    activeConfig.defaultUserDataDir,
                    style: textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../app/app_identity.dart';
import '../app/app_state.dart';
import '../app/theme_tokens.dart';

/// 概览页：展示当前运行形态、便携存储落点与无业务持久化演练。
class OverviewPage extends StatefulWidget {
  const OverviewPage({
    super.key,
    required this.state,
    required this.runtimeInfo,
  });

  final AppState state;
  final AppRuntimeInfo runtimeInfo;

  @override
  State<OverviewPage> createState() => _OverviewPageState();
}

class _OverviewPageState extends State<OverviewPage> {
  late final TextEditingController _noteController;
  late String _lastSyncedNote;
  bool _savedFeedback = false;
  String? _saveError;

  @override
  void initState() {
    super.initState();
    _lastSyncedNote = widget.state.demoNote;
    _noteController = TextEditingController(text: _lastSyncedNote);
    widget.state.addListener(_syncNoteFromState);
  }

  @override
  void didUpdateWidget(covariant OverviewPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state != widget.state) {
      oldWidget.state.removeListener(_syncNoteFromState);
      widget.state.addListener(_syncNoteFromState);
      _applySyncedNote(widget.state.demoNote);
    }
  }

  @override
  void dispose() {
    widget.state.removeListener(_syncNoteFromState);
    _noteController.dispose();
    super.dispose();
  }

  void _syncNoteFromState() {
    final nextNote = widget.state.demoNote;
    if (nextNote == _lastSyncedNote) return;
    _applySyncedNote(nextNote);
  }

  void _applySyncedNote(String nextNote) {
    _lastSyncedNote = nextNote;
    if (_noteController.text != nextNote) {
      _noteController.value = TextEditingValue(
        text: nextNote,
        selection: TextSelection.collapsed(offset: nextNote.length),
      );
    }
  }

  Future<void> _saveNote() async {
    setState(() {
      _saveError = null;
    });
    try {
      await widget.state.setDemoNote(_noteController.text);
      if (!mounted) return;
      _applySyncedNote(widget.state.demoNote);
      setState(() {
        _savedFeedback = true;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _savedFeedback = false;
        _saveError = '保存失败: $error';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final config = widget.runtimeInfo.launchConfig;
    final lastCommand = widget.state.lastCommand;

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
                Text('运行概览', style: theme.textTheme.headlineSmall),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  '官方跨端标准骨架 + Windows 便携桌面壳，移动端零侵入原生运行。',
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
                        Text('运行环境', style: theme.textTheme.titleMedium),
                        const SizedBox(height: AppSpacing.sm),
                        _InfoRow(
                          label: '当前模式',
                          value: widget.runtimeInfo.modeSummary,
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        const _InfoRow(label: '应用标识', value: AppIdentity.appId),
                        const SizedBox(height: AppSpacing.xs),
                        _InfoRow(
                          label: '当前数据目录',
                          value: config?.userDataDir ?? '系统原生应用偏好目录',
                        ),
                        if (lastCommand != null) ...[
                          const SizedBox(height: AppSpacing.xs),
                          _InfoRow(
                            key: const Key('overview-last-command'),
                            label: '最近宿主命令',
                            value: lastCommand,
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
                        Text('便携持久化演练', style: theme.textTheme.titleMedium),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          '此处保存的备注会原子写入 Windows 侧便携 JSON 配置，或在移动端写入系统原生偏好存储。',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        TextField(
                          key: const Key('overview-demo-note-input'),
                          controller: _noteController,
                          maxLines: 3,
                          decoration: const InputDecoration(
                            labelText: '演示备注',
                            hintText: '输入任意文本后点击保存，重启应用验证持久化效果',
                          ),
                          onChanged: (_) {
                            if (_savedFeedback || _saveError != null) {
                              setState(() {
                                _savedFeedback = false;
                                _saveError = null;
                              });
                            }
                          },
                        ),
                        const SizedBox(height: AppSpacing.md),
                        Wrap(
                          spacing: AppSpacing.md,
                          runSpacing: AppSpacing.sm,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            FilledButton.icon(
                              key: const Key('overview-demo-note-save'),
                              onPressed: _saveNote,
                              icon: const Icon(Icons.save_outlined),
                              label: const Text('保存备注'),
                            ),
                            if (_savedFeedback)
                              Text(
                                '已保存',
                                key: const Key('overview-demo-note-saved'),
                                style: theme.textTheme.labelLarge?.copyWith(
                                  color: theme.colorScheme.primary,
                                ),
                              ),
                            if (_saveError != null)
                              Text(
                                _saveError!,
                                key: const Key('overview-demo-note-error'),
                                style: theme.textTheme.labelLarge?.copyWith(
                                  color: theme.colorScheme.error,
                                ),
                              ),
                          ],
                        ),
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

class _InfoRow extends StatelessWidget {
  const _InfoRow({super.key, required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final labelStyle = theme.textTheme.labelMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        );
        if (constraints.maxWidth < AppBreakpoints.compactInfoRow) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: labelStyle),
              const SizedBox(height: AppSpacing.xs),
              SelectableText(value, style: theme.textTheme.bodyMedium),
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: AppLayout.infoLabelWidth,
              child: Text(label, style: labelStyle),
            ),
            Expanded(
              child: SelectableText(value, style: theme.textTheme.bodyMedium),
            ),
          ],
        );
      },
    );
  }
}

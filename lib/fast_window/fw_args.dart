/// FastWindow 宿主启动参数解析结果。
///
/// 由宿主拉起时携带 `--fw-launched` 及窗口动作、模式与初始几何参数；
/// 独立启动时 `launched == false`。
class FwArgs {
  const FwArgs({
    required this.launched,
    required this.action,
    required this.mode,
    this.command,
    this.x,
    this.y,
    this.width,
    this.height,
  });

  const FwArgs.defaults()
    : launched = false,
      action = 'toggle',
      mode = 'default',
      command = null,
      x = null,
      y = null,
      width = null,
      height = null;

  static const Set<String> _validActions = {'toggle', 'show', 'hide', 'close'};
  static const Set<String> _validModes = {'default', 'window', 'top'};

  final bool launched;
  final String action;
  final String mode;
  final String? command;
  final int? x;
  final int? y;
  final int? width;
  final int? height;

  bool get isStandalone => !launched;

  static FwArgs parse(List<String> args) {
    var launched = false;
    var action = 'toggle';
    var mode = 'default';
    String? command;
    int? x;
    int? y;
    int? width;
    int? height;

    var i = 0;
    while (i < args.length) {
      switch (args[i]) {
        case '--fw-launched':
          launched = true;
        case '--fw-action':
          if (i + 1 < args.length && _validActions.contains(args[i + 1])) {
            action = args[++i];
          }
        case '--fw-mode':
          if (i + 1 < args.length && _validModes.contains(args[i + 1])) {
            mode = args[++i];
          }
        case '--fw-command':
          if (i + 1 < args.length) {
            final raw = args[i + 1].trim();
            if (raw.isNotEmpty && !raw.startsWith('--')) {
              command = raw;
              i++;
            }
          }
        case '--fw-x':
          if (i + 1 < args.length) {
            final parsed = int.tryParse(args[i + 1]);
            if (parsed != null) {
              x = parsed;
              i++;
            }
          }
        case '--fw-y':
          if (i + 1 < args.length) {
            final parsed = int.tryParse(args[i + 1]);
            if (parsed != null) {
              y = parsed;
              i++;
            }
          }
        case '--fw-width':
          if (i + 1 < args.length) {
            final parsed = int.tryParse(args[i + 1]);
            if (parsed != null && parsed > 0) {
              width = parsed;
              i++;
            }
          }
        case '--fw-height':
          if (i + 1 < args.length) {
            final parsed = int.tryParse(args[i + 1]);
            if (parsed != null && parsed > 0) {
              height = parsed;
              i++;
            }
          }
      }
      i++;
    }

    return FwArgs(
      launched: launched,
      action: action,
      mode: mode,
      command: command,
      x: x,
      y: y,
      width: width,
      height: height,
    );
  }
}

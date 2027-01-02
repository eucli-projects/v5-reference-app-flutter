import 'fw_runtime.dart';

/// 在原生系统弹窗（如系统认证框、文件选择器）期间抑制 FastWindow 宿主模式失焦自动隐藏。
///
/// 移动端或独立模式未接入宿主协调器时直接透传执行，保持跨端 API 一致。
Future<T> runWithFwNativeDialogGuard<T>(Future<T> Function() action) {
  final coordinator = FwDesktopRuntime.current?.coordinator;
  if (coordinator == null) return action();
  return coordinator.runWithNativeDialogGuard(action);
}

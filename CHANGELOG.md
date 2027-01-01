# Changelog

本仓库遵循三段式语义化版本规范（`MAJOR.MINOR.PATCH`），每次发版同步打对应 `vX.Y.Z` Git 标签并在本文件记录面向下游 Flutter 应用模板的变更摘要。

## [0.1.0] - 2027-01-01

- 基于官方 Flutter 跨端脚手架（Windows / Android / iOS）初始化 `v5-reference-app-flutter` 参考模板仓，移动端保持零侵入原生运行。
- 接入 FastWindow v5 Windows 桌面壳（双模启动、COM `ITaskbarList` 任务栏控制、原生系统托盘、回环控制服务、标准输出汇报、混合 DPI 与多屏防越界窗口记忆、单实例保护与二次启动转发、宿主快捷命令路由，以及覆盖经典与异步 `SharedPreferences` 双接口的便携 `user-data/` 自隔离）。
- 实现零业务依赖的极简响应式参考界面（集中式 Material 3 设计令牌、宽窄屏自适应导航、明暗与强调色切换、持久化演示备注、便携数据目录对照、顶栏与设置页非默认覆写可见性）。
- 内置零第三方依赖一键模板初始化与全端 SVG 图标同步工具链（`scripts/init-from-template.mjs`、`scripts/sync-app-icons.mjs`），支持从单个 `assets/icon.svg` 自动生成 Windows / Android / iOS 全套应用图标。
- 叠加 `eucli-repo-base@0.1.0` 与 `eucli-test-base@0.10.1` 纯 Go 测试治理底座，定型云端三层共享构建缓存门禁（`verify-build-cache`）、设计令牌门禁（`verify-visual-tokens`）、路径归口门禁（`verify-path-centralization`）、Dart 严格分析与超时基线、真机双开隔离验收与三层云端发版链路。

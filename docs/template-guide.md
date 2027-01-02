> 归属：[文档总索引](README.md)

# 模板复制与接入指南

本仓库是零具体业务的 FastWindow v5 跨端 Flutter 参考母版（对外印记见根目录 `eucli-templates.json`）。基于本模板创建新应用时，复制整仓后**优先直接使用仓内自带的一键初始化与全端图标生成工具**，无需手工逐文件搜改。

## 一、一键初始化与全端 SVG 图标工具（推荐）

仓库内置两枚零第三方依赖的 Node 自动化脚本（同步登记于 `eucli-run.json`）：

- **`scripts/init-from-template.mjs`**（`init-from-template`）：一键将刚复制的模板副本改写为新应用，自动处理全仓 6 类命名变体、迁移 Android `MainActivity.kt` 包目录、改写 `eucli-templates.json` 上游印记与版本清单，并强制要求传入新图标 SVG 代码生成全端图标（内置防重复覆写守卫与残留标识自检）。
- **`scripts/sync-app-icons.mjs`**（`sync-icons`）：独立图标同步工具；随时传入新 SVG（或省略参数直接读取当前 `assets/icon.svg`），一键重新生成 Windows `.ico`、Android `mipmap-*` 与 iOS `AppIcon.appiconset` 全套图标。

### 使用示例

```powershell
# 1. 先用 --dry-run 预演改动清单与图标输出（零写盘）
node scripts/init-from-template.mjs `
  --id aurora-pilot `
  --name "Aurora Pilot" `
  --description "跨端桌面与移动参考工具" `
  --svg '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64"><rect x="6" y="6" width="52" height="52" rx="14" fill="#0F4C81"/></svg>' `
  --dry-run

# 2. 确认无误后去掉 --dry-run 正式执行（支持 --svg / --svg-file / --svg-stdin）
node scripts/init-from-template.mjs `
  --id aurora-pilot `
  --name "Aurora Pilot" `
  --svg-file ./my-icon.svg

# 3. 后续在下游应用内单独更换图标（可选 --platform windows|android|ios|all）
node scripts/sync-app-icons.mjs --svg-file ./new-icon.svg
```

### 一键初始化参数说明

| 参数 | 必填 | 默认派生规则 / 说明 |
| --- | --- | --- |
| `--id <kebab-id>` | 是 | 新应用 ID（小写短横线，如 `aurora-pilot`），不可沿用模板名 |
| `--name <displayName>` | 是 | 应用显示名称，写入 `fw-app.json`、窗口标题、Windows `Runner.rc`、Android 与 iOS 展示名 |
| `--svg` / `--svg-file` / `--svg-stdin` | 是（三选一） | 新应用图标 SVG 代码（禁止 `<script>` / `on*=` / `javascript:` / `<foreignObject>`），写入 `assets/icon.svg` 并生成 Windows / Android / iOS 全套图标 |
| `--description <text>` | 否 | 默认 `<name>（FastWindow v5 跨端 Flutter 应用）` |
| `--dart-package <snake>` | 否 | 默认将 `--id` 短横线转下划线，同步 `pubspec.yaml`、`BINARY_NAME`、Dart `package:` 导入与 `fw-app.build.json` |
| `--identifier <revDns>` | 否 | 桌面/Android 反域名标识（默认 `com.fastwindow.<dartPackage>`），同步迁移 Android Kotlin 目录 |
| `--ios-identifier <id>` | 否 | iOS Bundle ID（默认 `com.fastwindow.<lowerCamelId>`） |
| `--env-prefix <UPPER>` | 否 | 环境变量前缀（默认 `<DART_PACKAGE_UPPER>`） |
| `--version <x.y.z>` | 否 | 初始三段式版本号（默认 `0.1.0`） |
| `--target-dir <dir>` | 否 | 目标模板副本目录（默认当前仓库根） |
| `--dry-run` | 否 | 仅校验参数与预览改动清单，不写盘 |

## 二、复制时自动处理的必改项（手工核对清单）

| 维度 | 替换位置 |
| --- | --- |
| 应用身份与 Dart 包名 | `fw-app.json`、`pubspec.yaml`、`lib/app/app_identity.dart`、`test/**/*.dart` |
| 环境变量与原生通道 | `lib/fast_window/launch_config.dart`、`lib/fast_window/fw_shell_channel.dart`、`windows/runner/fw_shell.{h,cpp}` |
| Windows 原生工程 | `windows/CMakeLists.txt`、`windows/runner/main.cpp`、`windows/runner/Runner.rc`、`fw-app.build.json` |
| Android / iOS 工程 | `android/app/build.gradle.kts`、`android/app/src/main/AndroidManifest.xml`、`MainActivity.kt` 目录与包名、`ios/Runner/Info.plist`、`ios/Runner.xcodeproj/project.pbxproj` |
| 全端应用图标 | `assets/icon.svg`、`windows/runner/resources/app_icon.ico`、Android `mipmap-*`、iOS `AppIcon.appiconset` |
| 版本与模板印记 | `release.json`、`pubspec.yaml`、`eucli-templates.json`（移除 `self`，在 `templates` 记录上游版本）、`CHANGELOG.md` |
| 治理与 CI 配置 | `.dev-tools/go.mod`、`.dev-tools/.golangci.yml`、`.dev-tools/general-verification-tools/verify-app-isolation/run.mjs`、`.github/workflows/ci.yml` 产物名 |

## 三、建议完整保留的标准机制

1. **双端无侵入隔离**：保留 `Platform.isWindows` 边界与 `ISO-04` 分层隔离，确保 Android / iOS 原生构建零桌面壳耦合。
2. **全量便携 `user-data/` 与 `data` 豁免**：保留 `fw-app.json` 中对 Flutter 引擎只读资源目录 `data` 的 `reservedNameExemptions` 声明，以及同时收口经典与异步 `SharedPreferences` 的便携存储机制。
3. **集中式设计令牌与路径归口门禁**：保留 `lib/app/theme_tokens.dart`、`verify-visual-tokens`、`verify-path-centralization` 与 `analysis_options.yaml` 严格分析配置。
4. **宿主快捷命令单一事实源**：新增宿主快捷命令时同步维护 `fw-app.json` 的 `commands` 与 `AppDestination`，由跨文件 SSOT 单测与实机 `verify-app-isolation` 双重守护。
5. **三层共享云端缓存与门禁**：保留 `windows/CMakeLists.txt` 的内容不变不覆写 `Directory.Build.targets`、`CMAKE_DISABLE_FIND_PACKAGE_JNI` 与 `native_assets.json` 排除，保持 `ci.yml` / `release.yml` 与 `verify-build-cache` 门禁一致。

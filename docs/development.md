> 归属：[文档总索引](README.md)

# 开发、构建与测试

## 一、跨端共存架构

本模板同时包含 `windows`、`android` 与 `ios` 三端官方工程骨架：

- **Windows 桌面端**：启用 `lib/fast_window/` 与 `windows/runner/fw_shell.cpp` 原生壳桥接，支持 FastWindow 宿主模式（`--fw-launched`）与独立托盘模式，所有用户数据默认收口在程序本体同级 `user-data/`（因为 Flutter 引擎只读资源固定占用 `data/`）。经典 `SharedPreferences` 与现代 `SharedPreferencesAsync` / `SharedPreferencesWithCache` 双接口均统一收口至 `<instanceRoot>/user-data/shared_preferences.json`。
- **Android / iOS 移动端**：所有桌面壳初始化严格位于 `Platform.isWindows` 守卫内，移动端完全跳过桌面壳逻辑，走官方原生 Flutter 应用生命周期与系统偏好存储，与桌面端共享同一套界面与状态模块。

## 二、扁平便携目录与非默认覆写可见性

Windows 端正式包解压后呈扁平目录布局：

- `v5_reference_app_flutter.exe`、`flutter_windows.dll`、Windows 插件 DLL、`data/`、`assets/icon.svg`、`fw-app.json`（只读程序本体，升级时事务性覆盖）。
- `user-data/`、`window-bounds.json`（运行期动态写入，升级时完整保留）。

支持按 `CLI > Env > launch.local.json > 默认值` 优先级传入 `--instance` 与 `--data-dir` 覆写（详见 [启动配置](../launch/README.md)）：

- 存在任意非默认覆写时，应用顶栏自动展示可点击状态徽章，同时设置页直接列出全部生效覆写项、来源及真实默认 `user-data/` 路径。
- 任何显式非法值（相对路径、越界实例名、未知 JSON 键）在启动最早期直接写诊断信息到 `stderr` 并退出非零码，绝不静默回退默认目录。

## 三、统一动作清单（`eucli-run.json`）

通过 `go -C .dev-tools run ./cmd/run-actions --root .. --list` 查看全部动作，高频入口如下：

| 动作 | 干嘛的 |
| --- | --- |
| `verify-static` | 并发执行 Go/Dart 静态分析与格式化、密钥扫描、文档门禁、版本/SSOT、缓存互通、视觉令牌、路径归口与体系元自检 |
| `verify-unit` | 执行全部 Flutter 单测/组件测试、Node 打包/初始化/图标测试与 `.dev-tools` 全套 Go 单测 |
| `verify-fast` | 本地日常快检（`verify-static` + `verify-unit`） |
| `stage-app` / `stage-app-dev` | 构建并扁平装配 Windows Release / Debug 到 `dist-app/` |
| `package` | 校验版本一致性、增量构建 Windows Release 并产出固定时间戳可复现 ZIP（`.tmp/dist-v5-apps/`） |
| `atom-verify-app-isolation` | 拉起真实 `v5_reference_app_flutter.exe` 双实例校验隔离、托盘、重启持久化、宿主命令与优雅关机 |
| `verify-instances` / `verify-all` | 重型验证默认经 `ci-route` 路由至云端 CI（提供 `verify-instances-local` / `verify-all-local` 本机兜底） |
| `version-check` / `version-dry` | 校验跨清单版本一致或预演升版 |
| `init-from-template` / `sync-icons` | 一键初始化模板副本或同步全端 SVG 图标 |
| `testdata-list` | 列出内置测试数据生成器预设 |
| `ci-status` / `ci-watch` | 查看或跟踪 GitHub Actions 云端流水线状态 |

## 四、云端 CI、共享构建缓存与三层发版流

- **分支与 PR 流程**：不在 `main` 直接开发；在 `worktrees/<branch>` 开特性分支，开发期间自主推送分支提 PR 触发云端 CI，通过后再按规范合并回 `main`。
- **文档门禁**（`.github/workflows/doc-check.yml`）：薄复用 `eucli-projects/eucli-doc-manager` 严格校验一跳文档树。
- **日常验证与构建**（`.github/workflows/ci.yml`）：在 `windows-latest` 执行 `verify-static`、`verify-unit`、`package` 与 `verify-instances-local`，纯 Markdown 改动通过 `paths-ignore` 跳过重型构建。
- **三层共享云端缓存**：`ci.yml` 与 `release.yml` 共享完全一致的三层缓存（Flutter SDK + Pub、Go 构建缓存、绑定 Flutter 版本 + MSVC 工具链指纹 + 锁文件与全部 Windows CMake 清单的原生增量构建缓存），并由 `verify-build-cache` 静态门禁强守护零漂移。
- **云端发版**（`.github/workflows/release.yml`）：通过 `workflow_dispatch` 手动触发（默认 `dry_run: true`），执行 `verify-static`、`verify-unit` 与 `package` 后，薄委托给 `eucli-projects/fast-window-release-workflows` 完成商店包组装、离线校验、GitHub Release 上传与索引目录更新。

> 归属：[应用级黑盒验证插件目录](../README.md)

# `verify-app-isolation`：真实桌面双开隔离与控制协议自检

通过独立复制装配目录并注入哨兵环境变量，同机并发拉起真实 `v5_reference_app_flutter.exe` 验证 FastWindow v5 桌面契约、`user-data/` 扁平便携隔离、宿主快捷命令分发、单实例转发、参数覆盖优先级与进程树零泄漏。

## 用法

```powershell
node .dev-tools/general-verification-tools/verify-app-isolation/run.mjs [--app-dir <dir>] [--build-if-missing] [--help]
```

## 覆盖场景

1. **非法覆写快速失败**：校验非法 `--data-dir`、`--instance`、`V5_REFERENCE_APP_FLUTTER_DATA_DIR` 与损坏 `launch.local.json` 均非零退出、输出明确诊断且零目录污染。
2. **双实例并发自隔离与命令协议**：同时拉起 `iso-alpha` 与 `iso-beta` 两份真实 `v5_reference_app_flutter.exe`，断言独立端口与令牌、跨实例/缺令牌 `401`、未知动作/未知命令 `400`、`describeCapabilities` 与 `describeHostShortcuts` 返回 `open-overview`/`open-settings`、携带合法 `command` 触发 `show` 返回 `200`、`<isoRoot>/user-data/` 与 `single-instance.json` 独立落盘、哨兵 `APPDATA`/`LOCALAPPDATA`/`HOME`/`XDG_*` 全空。
3. **单实例二次启动转发**：向已运行实例重复发起启动进程，验证二次进程携带命令转发后迅速退出 `0` 且主实例保持存活。
4. **参数覆盖优先级**：真机验证 `CLI > Env > launch.local.json` 优先级，被覆盖的低优先级目录绝不被创建。
5. **优雅退出与零泄漏**：校验 `POST /control {"action":"close"}` 先返回 HTTP `200` 再优雅退出 `0` 并清理 `single-instance.json`。

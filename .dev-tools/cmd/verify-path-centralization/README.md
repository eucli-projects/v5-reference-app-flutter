> 归属：[开发工具总索引](../../README.md)

# `verify-path-centralization`：路径与文件名函数化归口门禁

递归扫描 `lib/**/*.dart`（排除路径权威源 `lib/fast_window/launch_config.dart` 与 `lib/fast_window/portable_storage.dart`），拦截其余源码中散落手拼核心持久化文件名或目录串（`user-data`、`window-bounds.json`、`single-instance.json`、`launch.local.json`、`shared_preferences.json`）。

## 怎么跑

```powershell
go -C .dev-tools run ./cmd/verify-path-centralization --root ..
```

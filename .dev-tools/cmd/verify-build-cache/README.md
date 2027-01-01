> 归属：[开发工具总索引](../../README.md)

# `verify-build-cache`：云端构建缓存配置与同仓互通门禁

静态校验 `.github/workflows/ci.yml`、`.github/workflows/release.yml` 及同目录全部工作流的云端构建缓存策略（剥离 YAML 注释后按步骤结构解析）：

- `CACHE-01`：日常 CI 与发版流必须共享完全一致的 Flutter 版本、Flutter SDK/Pub 缓存配置、Go 构建缓存键/路径/回退键与 Windows 原生构建缓存键/路径顺序；
- `CACHE-02`：缓存键严禁混入 `github.job` / `github.workflow` 导致跨流脱靶；
- `CACHE-03`：Go 缓存键必须绑定 `steps.setup-go.outputs.go-version`；Windows 原生构建缓存键必须覆盖 Flutter 版本、MSVC 工具链指纹、`**/pubspec.lock` 与全部 Windows CMake 清单，且 `path` 必须采用 `windows/flutter/ephemeral/*` 配合 `!windows/flutter/ephemeral/.plugin_symlinks`（禁止裸写父目录使排除失效）；
- `CACHE-04`：全目录工作流禁止旧版 `actions/cache@v1~v4`（含 `restore`/`save`）、顶层/job 级 `runner.*` env 与未加引号的尾部冒号 `cache-key`/`pub-cache-key`；
- `CACHE-05`：禁止在 `subosito/flutter-action` 内置缓存外额外覆写 `PUB_CACHE` 造成双轨失配。

## 怎么跑

```powershell
go -C .dev-tools run ./cmd/verify-build-cache --root ..
```

> 归属：[仓库总入口](../README.md)

# `.dev-tools`：开发工具与治理隔离区

本目录为独立的纯标准库 Go 模块（零第三方依赖），与产品源码及正式发版链路物理隔离。产品代码禁止导入本目录；同级 `cmd/*` 工具禁止互相导入，公共能力全部沉淀在 [common/](common/README.md)。

## 目录导航

| 模块 / 命令 | 干嘛的 | 什么时候用 |
| --- | --- | --- |
| [common/](common/README.md) | 零依赖公共底座（自隔离、进程树、造数引擎、CI 路由、动作调度与预览原语） | 新增或扩展验证原子与业务造数主题时 |
| [cmd/run-actions/](cmd/run-actions/README.md) | 跨平台读取 `eucli-run.json` 顺序或有界并行编排薄封装动作 | 本地或云端 CI 触发组合验证入口时 |
| [cmd/ci-route/](cmd/ci-route/README.md) | 将重型验证默认路由到云端 CI 并保留离线本地兜底 | 触发 `verify-all` / `verify-instances` 时 |
| [cmd/eucli-testdata/](cmd/eucli-testdata/README.md) | **推荐日常开发与排障使用**：测试数据即代码命令行工具（`list` / `generate` / `clean`） | 日常开发、联调、压测与复现缺陷外部目录注入隔离数据时 |
| [cmd/verify-doc-check/](cmd/verify-doc-check/README.md) | `edm` 严格一跳文档体检原子与双项负向反证 | 验证文档树零死链与一跳直达时 |
| [cmd/verify-secret-scan/](cmd/verify-secret-scan/README.md) | `gitleaks` 三模式脱敏密钥扫描原子与陷阱反证 | 验证工作区、暂存区与全历史零凭据泄露时 |
| [cmd/verify-static-lint/](cmd/verify-static-lint/README.md) | `gofmt` + `go vet` + `golangci-lint` 静态代码检查原子 | 验证编译、类型与广义 Lint 基线时 |
| [cmd/verify-ssot/](cmd/verify-ssot/README.md) | 跨清单版本一致性基线原子（支持 `eucli-templates.json` / `release.json` / `pubspec.yaml`） | 校验多清单版本单一事实源并核查跨边界一致性时 |
| [cmd/verify-lint-baseline/](cmd/verify-lint-baseline/README.md) | 递归多栈（Dart/Rust/TS/Python）严格 Lint 配置基线原子 | 核对多栈严格 Lint 配置与子模块覆盖时 |
| [cmd/verify-timeout-baseline/](cmd/verify-timeout-baseline/README.md) | 全仓 Go、JS/TS 与 Dart 防硬编码超时基线原子（`AP-01`） | 拦截裸写硬编码超时字面量并核查超时活性管理时 |
| [cmd/verify-build-cache/](cmd/verify-build-cache/README.md) | 云端构建缓存配置与 CI/发版互通静态门禁原子 | 核对日常 CI 与发版流 Flutter/Go/Windows 原生构建缓存互通时 |
| [cmd/verify-visual-tokens/](cmd/verify-visual-tokens/README.md) | Dart 视觉色号与间距设计令牌化静态门禁原子 | 拦截令牌定义文件外裸写色号与固定间距/圆角/尺寸字面量时 |
| [cmd/verify-path-centralization/](cmd/verify-path-centralization/README.md) | Dart 路径与文件名归口静态门禁原子 | 拦截路径权威模块外手拼核心持久化文件名或目录串时 |
| [cmd/verify-test-system/](cmd/verify-test-system/README.md) | 测试与治理体系合规元自检原子（含 `ISO-04`、`CI-01/02` 与 `SIZE-01`） | 校验仓库测试体系自身是否遵守全部硬规范时 |
| [cmd/verify-isolation/](cmd/verify-isolation/README.md) | 自隔离会话、并发、锁/端口冲突与进程树清零验收原子 | 校验隔离底座与零污染承诺时 |
| [cmd/verify-testdata/](cmd/verify-testdata/README.md) | 造数目录与确定性/增量/守卫/回收验收及模板基线定制引导原子 | 校验测试数据生成器契约并在快检/全检中提醒接入真实业务造数主题时 |
| [cmd/verify-repro-build/](cmd/verify-repro-build/README.md) | 双目录独立缓存逐字节 SHA-256 可复现构建验收原子 | 校验构建参数可复现性与工作区零污染时 |
| [cmd/verify-benchmark/](cmd/verify-benchmark/README.md) | 预热多轮中位数/P95 与基线回归性能验收原子 | 验证绝对耗时上限或防止性能静默退化时 |
| [general-verification-tools/](general-verification-tools/README.md) | 面向真实桌面产物的应用级黑盒验证原子目录（含 `verify-app-isolation`） | 执行真实桌面双开隔离与控制协议验收时 |

## 下游业务按仓定制占位入口

以下 6 颗入口面向下游业务应用，通过 `verify-placeholders` 接入 `verify-instances-local`；运行即打印适用条件、补全方向与丢弃说明（均支持 `--json`）：

| 占位入口 | 对应场景 |
| --- | --- |
| [cmd/verify-functional/](cmd/verify-functional/README.md) | 功能正确性验证 |
| [cmd/verify-service-auth/](cmd/verify-service-auth/README.md) | 服务启动与鉴权访问隔离 |
| [cmd/verify-data-migration/](cmd/verify-data-migration/README.md) | 数据迁移与故障恢复安全 |
| [cmd/verify-extension-install/](cmd/verify-extension-install/README.md) | 扩展安装、更新与破包拦截 |
| [cmd/verify-subprocess-safety/](cmd/verify-subprocess-safety/README.md) | 子进程限流与进程树安全终止 |
| [cmd/verify-security-policy/](cmd/verify-security-policy/README.md) | 安全策略判定验证 |

## 自测

```text
go -C .dev-tools test -count=1 ./...
```

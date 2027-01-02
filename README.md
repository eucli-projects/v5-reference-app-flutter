# v5-reference-app-flutter

FastWindow v5 跨端 Flutter 参考应用模板（官方 Flutter 跨端标准骨架 + Windows FastWindow v5 扁平便携桌面壳 + Android / iOS 原生零侵入共存），完整叠加 `eucli-repo-base@0.1.0` 与 `eucli-test-base@0.10.1` 治理底座。

**职责边界**
- 负责：提供不含业务包袱的跨端 Flutter 模板应用（集中式 Material 3 设计令牌、宽窄屏自适应壳、覆盖经典与异步双接口的便携 `user-data/` 持久化、Windows 双模壳与宿主快捷命令分发、一键改名初始化与全端图标生成工具、严格 Lint / 令牌 / 路径 / 缓存互通 / 单测 / 双开实机隔离门禁、三层共享云端构建缓存与三层云端发版链路），作为新建或接入 FastWindow Flutter 应用的标准母版。
- 不负责：承载具体业务功能、后端侧车进程或重型嵌入式数据库；移动端（Android / iOS）保持纯粹官方原生体验，绝不强行耦合桌面壳协议。

## 场景速查（先用现成工具，不另起炉灶）

- **一键复制改名并生成全端图标**：复制本仓后直接运行 **`scripts/init-from-template.mjs`**（`init-from-template`），传入新应用 ID、显示名称与 SVG 代码，一步完成跨端身份改名、Kotlin 包目录迁移、模板印记切换与 Windows / Android / iOS 全套图标生成；后续单独换图标可用 **`scripts/sync-app-icons.mjs`**（`sync-icons`）。详见 [模板复制与接入指南](docs/template-guide.md)。
- **造测试数据**：优先用 [eucli-testdata](.dev-tools/cmd/eucli-testdata/README.md)，按预设外部目录生成隔离测试数据。
- **改动验收**：统一经 [run-actions](.dev-tools/cmd/run-actions/README.md) 驱动 `eucli-run.json` 动作（快检 `verify-fast`、构建打包 `package`、真机双开隔离 `atom-verify-app-isolation`，重型验收 `verify-instances` / `verify-all` 默认经 [ci-route](.dev-tools/cmd/ci-route/README.md) 走云端 CI）。

## 完整总目录

### 一、开发、模板接入、版本与本机配置（[文档总索引](docs/README.md)）

| 章节 | 干嘛的 | 什么时候翻阅 |
| --- | --- | --- |
| [开发、构建与测试](docs/development.md) | 跨端结构（Windows / Android / iOS 共存）、便携 `user-data/` 与覆写可见性、`eucli-run` 动作、三层共享云端缓存与发版流 | 初次接手、本地开发、跑验证、提 PR 或触发云端发布时 |
| [模板复制与接入指南](docs/template-guide.md) | 一键初始化与全端 SVG 图标工具（`scripts/init-from-template.mjs`、`scripts/sync-app-icons.mjs`）用法、必改项清单与保留机制 | 复制新建独立应用、更换全端图标或对齐下游 Flutter 仓时 |
| [版本变更记录](CHANGELOG.md) | 按三段式语义化版本记录本模板仓与上游底座对齐的历次变更摘要 | 核对模板版本与差量同步下游仓库时 |
| [开发配置 (`dev/`)](dev/README.md) | 本机 Windows 装配目录与发版 ZIP 输出目录严格覆盖规则 | 需要把构建/打包输出改到自定义目录时 |
| [启动配置 (`launch/`)](launch/README.md) | 多实例自隔离参数（CLI / 环境变量 / `launch.local.json`）与优先级契约 | 多分支并行调试或执行隔离实机验收时 |

### 二、纯 Go 治理底座（[开发工具总索引](.dev-tools/README.md)）

| 工具 / 模块 | 干嘛的 | 什么时候翻阅 |
| --- | --- | --- |
| [共享支撑底座 (`common/`)](.dev-tools/common/README.md) | 纯标准库 Go 公共底座（`toolutil`/`localinst`/`testdatagen`/`ciroute`/`actionrunner`/`preview`） | 维护或新增验证原子与造数主题时 |
| [跨平台动作执行器 (`run-actions`)](.dev-tools/cmd/run-actions/README.md) | 读取 `eucli-run.json` 顺序或并行编排薄封装动作并透传退出码 | 本地或云端 CI 触发组合验证动作时 |
| [云端 CI 路由器 (`ci-route`)](.dev-tools/cmd/ci-route/README.md) | 重型验证默认云端 CI 路由器（保留 `*-local` 本机兜底） | 理解或排查 `verify-all` / `verify-instances` 路由行为时 |
| [测试数据生成器 (`eucli-testdata`)](.dev-tools/cmd/eucli-testdata/README.md) | 纯标准库 Go 确定性测试数据生成器与安全回收工具 | 铺设隔离测试数据或扩展造数主题时 |

### 三、基础底座与已定型验证原子（`eucli-test-base@0.10.1`）

| 验证原子 | 干嘛的 | 覆盖边界 |
| --- | --- | --- |
| [verify-static-lint](.dev-tools/cmd/verify-static-lint/README.md) | Go 静态门禁原子 | `.dev-tools` 的 `gofmt`、`go build`、`go vet`、`golangci-lint`（14 项 v2 基线 + `depguard` + `forbidigo`） |
| [verify-secret-scan](.dev-tools/cmd/verify-secret-scan/README.md) | 静态密钥扫描原子 | 工作区、暂存区与全量历史 `gitleaks` 脱敏扫描及陷阱反证 |
| [verify-doc-check](.dev-tools/cmd/verify-doc-check/README.md) | 静态文档体检原子 | `edm` 严格模式死链、野文档、根 `README.md` 一跳硬门禁与负向反证 |
| [verify-ssot](.dev-tools/cmd/verify-ssot/README.md) | 单一事实源基线原子 | 自动校验 `eucli-templates.json`、`release.json`、`pubspec.yaml` 等根清单版本一致性 |
| [verify-lint-baseline](.dev-tools/cmd/verify-lint-baseline/README.md) | 多栈严格 Lint 基线原子 | 递归核查 Dart (`analysis_options.yaml`) 与 Rust/TS/Python 严格 Lint 配置基线 |
| [verify-timeout-baseline](.dev-tools/cmd/verify-timeout-baseline/README.md) | 防硬编码超时反模式原子 | 扫描非测试 Go、JS/TS 与 Dart 源码裸写硬编码超时字面量（`AP-01`） |
| [verify-build-cache](.dev-tools/cmd/verify-build-cache/README.md) | 云端构建缓存互通门禁原子 | 校验日常 CI 与发版流 Flutter/Go/Windows 原生构建缓存键、步骤 ID、路径顺序与 YAML 合规性 |
| [verify-visual-tokens](.dev-tools/cmd/verify-visual-tokens/README.md) | 视觉设计令牌静态门禁原子 | 扫描 `lib/**/*.dart` 拦截令牌文件之外裸写色号与固定间距/圆角/尺寸字面量 |
| [verify-path-centralization](.dev-tools/cmd/verify-path-centralization/README.md) | 路径与文件名归口门禁原子 | 扫描 `lib/**/*.dart` 拦截路径权威模块之外手拼持久化文件名与数据目录串 |
| [verify-test-system](.dev-tools/cmd/verify-test-system/README.md) | 测试体系合规元自检原子 | 校验同级与 Dart 分层隔离（`ISO-04`）、零豁免单文件行数上限（1000 行）、模板印记、工作流防撞与文档卫生 |
| [verify-isolation](.dev-tools/cmd/verify-isolation/README.md) | 底座自隔离与进程树自检原子 | 并发隔离、锁/端口冲突拒绝、参数优先级与进程树清零 |
| [verify-testdata](.dev-tools/cmd/verify-testdata/README.md) | 造数契约自检原子 | 确定性指纹、`--append` 防重保旧、受保护路径守卫与安全回收 |
| [verify-repro-build](.dev-tools/cmd/verify-repro-build/README.md) | 可复现构建验收原子 | 双独立缓存 SHA-256 逐字节一致校验 |
| [verify-benchmark](.dev-tools/cmd/verify-benchmark/README.md) | 性能基准与基线回归原子 | 预热 + 多轮采样中位数/P95 与基线回归退化双重门禁 |

### 四、下游业务按仓定制占位入口（`verify-placeholders`）

| 占位入口 | 对应主题 | 什么时候翻阅 |
| --- | --- | --- |
| [verify-functional](.dev-tools/cmd/verify-functional/README.md) | 功能正确性验证 | 下游业务应用落地核心业务契约与回归测试时 |
| [verify-service-auth](.dev-tools/cmd/verify-service-auth/README.md) | 服务启动与鉴权访问隔离 | 应用扩展常驻服务端或额外本地鉴权入口时 |
| [verify-data-migration](.dev-tools/cmd/verify-data-migration/README.md) | 数据迁移与故障恢复安全 | 应用引入多版本数据迁移与备份回滚验收时 |
| [verify-extension-install](.dev-tools/cmd/verify-extension-install/README.md) | 扩展安装、更新与破包拦截 | 应用新增动态插件或扩展装载能力时 |
| [verify-subprocess-safety](.dev-tools/cmd/verify-subprocess-safety/README.md) | 子进程限流与进程树安全终止 | 业务代码派生外部子进程需验限流与防洪时 |
| [verify-security-policy](.dev-tools/cmd/verify-security-policy/README.md) | 安全策略判定验证 | 业务包含命令分析、路径守卫或权限引擎时 |

### 五、应用级黑盒实机插件（[应用验证插件目录](.dev-tools/general-verification-tools/README.md)）

| 验证原子 | 干嘛的 | 覆盖边界 |
| --- | --- | --- |
| [verify-app-isolation](.dev-tools/general-verification-tools/verify-app-isolation/README.md) | 真实桌面双开隔离与控制协议自检 | 并发拉起真实 `v5_reference_app_flutter.exe` 验收双开隔离、独立托盘、重启持久化、`user-data/`、宿主命令、单实例转发与零泄漏 |

> 归属：[仓库总入口](../README.md)

# dev：本机构建与打包输出目录配置

用于按需覆写本地 Windows 装配目录与成品 ZIP 输出目录，避免与本机工作区路径冲突。

- `dev.example.json`：示例配置（入库）。
- `dev.local.json`：本机覆盖配置（不入库，也不进入任何发版包），支持 `outputs.packageStageDir` 与 `outputs.packageOutDir`（可选说明键 `$comment`）。

任何非法配置（JSON 语法错误、顶层非对象、存在未知字段、字段类型错误或空白字符串）都会在构建与打包早期直接报错快速失败，绝不静默忽略。

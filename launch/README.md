> 归属：[仓库总入口](../README.md)

# launch：启动配置与多实例自隔离参数

让多个 `v5_reference_app_flutter.exe` 实例在同一台 Windows 机器上互不踩踏地并行运行。所有非默认覆写都会在应用顶栏以可点击徽章显式标明取值、来源与真实默认 `user-data/` 目录。

## 文件

- `launch.example.json`：示例模板（入库）。
- `launch.local.json`：本机生效文件（放在程序本体同级目录，不入库，不进正式发版包）。

## 参数化自隔离（优先级：`CLI > Env > launch.local.json > 默认值`）

| 能力 | CLI 参数 | 环境变量 | `launch.local.json` 键 | 默认值 / 说明 |
| --- | --- | --- | --- | --- |
| 实例名 | `--instance <name>` | `V5_REFERENCE_APP_FLUTTER_INSTANCE` | `instance` | 无；指定后区分桌面标识与独立托盘 |
| 实例根目录 | `--data-dir <abs-path>` | `V5_REFERENCE_APP_FLUTTER_DATA_DIR` | `dataDir` | 程序本体所在目录（扁平便携布局）；指定后 `user-data/`、`window-bounds.json` 与 `single-instance.json` 全部收口于此目录内 |

任何显式传入的非法值（如相对路径、非法实例名、未知 JSON 字段）都会在启动早期直接报错退出，绝不静默回退读写默认目录。

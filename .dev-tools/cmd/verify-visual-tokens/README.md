> 归属：[开发工具总索引](../../README.md)

# `verify-visual-tokens`：视觉色号与间距设计令牌化门禁

递归扫描 `lib/**/*.dart`（排除集中定义源 `lib/app/theme_tokens.dart`），强制拦截裸写色号与魔法间距/圆角/尺寸字面量：

- `TOK-01`：禁止 `Color(0x...)`、`Color.fromARGB(...)`、`Color.fromRGBO(...)` 与 `Colors.*`。
- `TOK-02`：禁止在 `EdgeInsets.*`、`EdgeInsetsDirectional.*`、`BorderRadius.circular`、`SizedBox(width:/height:)` 中裸写数字字面量，统一引用 `AppSpacing` / `AppRadii` / `AppLayout`。

## 怎么跑

```powershell
go -C .dev-tools run ./cmd/verify-visual-tokens --root ..
```

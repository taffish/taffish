# han 基础库

TAFFISH 使用 `vendor/han/` 中的 Common Lisp 基础库处理宿主适配、进程监管、参数解析、路径、JSON、摘要计算和归档读取。

当前源码收录 [Han Lisp v0.5.1](https://github.com/HermitHan/han-lisp/releases/tag/v0.5.1) 的全部 764 个文件，固定到提交 [`585923c43dfae5aab1ad21668eb2ac1b575439e3`](https://github.com/HermitHan/han-lisp/commit/585923c43dfae5aab1ad21668eb2ac1b575439e3)。[ASDF 系统](../../../../vendor/han/han.asd)选择运行时组件，源码快照还包含测试、文档和 [MIT 许可](../../../../vendor/han/LICENSE)。

本次引入所用的 `han-lisp-0.5.1.tar.gz` 归档 SHA-256 为 `51806f4b56018834451b46998b2744c0952e75c4187df9ae03164f6429f7ebe9`。

## 升级到 Han 0.5

整体替换快照，核对文件内容和权限模式。请在新的 Lisp 进程中确认 ASDF 选中了仓库内的副本，再重建三个命令。Han 0.5.1 沿用 0.5.0 的调用方式。从 0.4 升级时，参数规格的内部布局有变化，也要重新构建参数声明。详见 [Han 迁移说明](../../../../vendor/han/docs/upgrade-0.5.zh-CN.md)和 [TAFFISH 构建步骤](../build-from-source.md)。

共享安装切换版本或回退前，先停止写入，核对历史文件和锁路径。见[安装器升级检查](../../../../install/README-CN.md#升级和移除)。

## 作用

TAFFISH 需要在不同系统上稳定处理路径、环境变量、外部命令、JSON、参数规格和测试。这些能力如果散落在 `taffish-core` 与 `taf-core` 中，会让业务逻辑很快变得难以维护。

`han` 的存在意义就是把这些通用能力集中起来，让上层代码可以依赖稳定接口，而不是反复处理底层细节。

## 系统位置

```text
vendor/han
  -> taffish-core
  -> taf-core
  -> taffish-mcp
```

`han` 位于 TAFFISH 依赖链最底部。它不应该依赖 `taffish-core` 或 `taf-core`。如果 `han` 开始知道 TAF 语言或 hub 概念，说明边界已经被污染。

## 子系统

| 子系统 | 路径 | 作用 |
| --- | --- | --- |
| `han.test` | `test/` | 简单测试框架或测试辅助。 |
| `han.host` | `host/` | 宿主实现差异、参数、平台相关实现。 |
| [`han.process`](../../../../vendor/han/docs/user/process.zh-CN.md) | `process/` | 监管直接子进程，限制输出、处理取消，或启动后台程序。 |
| [`han.digest`](../../../../vendor/han/docs/user/digest.zh-CN.md) | `digest/` | 为文件、流和字节向量计算 SHA-256 和 ZIP 兼容的 CRC-32。 |
| [`han.deflate`](../../../../vendor/han/docs/user/deflate.zh-CN.md) | `deflate/` | 按输出上限解码原始 DEFLATE 数据。 |
| [`han.zip`](../../../../vendor/han/docs/user/zip.zh-CN.md) | `zip/` | 只读访问包含 STORE 或 DEFLATE 成员的经典 ZIP 归档。 |
| `han.source` | `source/` | 字符源抽象。 |
| `han.os` | `os/` | IO、环境变量、shell 命令运行等 OS 能力。 |
| `han.path` | `path/` | 路径处理与规范化。 |
| `han.json` | `json/` | JSON 编码和解码。 |
| `han.args` | `args/` | 命令行参数规格、词法、绑定和查询。 |

## han.args 的特殊地位

`han.args` 是 TAFFISH 参数系统的基础。TAF 的 `ARGS` 块最终会被 parser 转换为 `han.args` 可理解的参数规格。binder 再使用 `han.args` 把外部输入绑定到程序结果。

这意味着：

1. TAF 参数语法的高级语义不应该散落在 CLI 层。
2. 参数默认值、required、flag、repeat 等规则应尽量保持在 `han.args` 的契约内。
3. 如果修改 `han.args` 返回结构，必须检查 `taffish-core/parser.lisp`、`taffish-core/input.lisp` 和 `taffish-core/binder.lisp`。

## han.host 的作用

`han.host` 负责隔离 Common Lisp 实现差异。随仓库分发的库包含 SBCL、LispWorks、macOS/Linux 上的 Unicode ECL 和 64 位 Clozure CL 后端。TAFFISH 0.13.0 的 macOS arm64 官方构建使用关闭 core 压缩支持的 SBCL，Linux x86_64 使用 LispWorks；CCL 和 ECL 继续用于开发与兼容性测试。具体装配条件见 [han.asd](../../../../vendor/han/han.asd)。

如果某个上层模块需要判断 Lisp 实现，优先考虑是否应该把判断下沉到 `han.host`。

## 修改指南

修改 `han` 时要比修改上层代码更谨慎，因为它的影响面更大：

1. 不要引入对 TAFFISH 业务概念的依赖。
2. 保持返回值简单、明确、可组合。
3. 错误信息可以帮助定位底层问题，但不要假设调用者一定是 `taf` 或 `taffish`。
4. 修改 `han.args`、`han.json`、`han.path` 后，应检查所有直接调用点。

## 细化文档

- [ASDF 与包边界](system-map.md)
- [han.args 总览](args-overview.md)
- [han.args 输入词法](args-lexer.md)
- [han.args 参数规格](args-spec.md)
- [han.args 绑定与查询](args-bind-query.md)
- [han.source 字符源](source.md)
- [han.path 路径工具](path.md)
- [han.json JSON 工具](json.md)
- [han.os OS 工具](os.md)
- [han.host 宿主适配层](host.md)
- [han.test 测试工具](test.md)

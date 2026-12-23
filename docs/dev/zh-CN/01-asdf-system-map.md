# ASDF 系统与模块地图

[主系统](../../../taffish.asd) `taffish` 和[开发系统](../../../taffish.dev.asd) `taffish.dev` 均要求 Han Lisp 0.5.1 或更高版本。当前源码随附 [Han Lisp 0.5.1](han/README.md)。

## 主系统加载顺序

`taffish.asd` 使用 `:serial t`。这意味着模块按文件顺序加载，后面的文件可以依赖前面的定义。这个顺序本身就是一条依赖链，不应随意调整。

当前顺序可以分为五组，再加上面向 AI 的 MCP 层：

```text
taffish-i18n
  package
  locale
  render
  catalog
  builtin

taffish-core
  package
  model
  lexer
  parser
  input
  binder
  emitter/model
  emitter/registry
  emitter/builtins/taf-app
  emitter/builtins/taffish
  emitter/builtins/shell
  emitter/builtins/container
  flow
  compiler
  main

taf-core
  package
  version
  display
  progress
  project/i18n
  project/common
  project/digest
  project/interface-reader
  project/interface-metadata
  project/interface-io
  project/interface-form-rules
  project/interface-bind-values
  project/interface-bind-conditions
  project/interface-bind-plan
  project/interface-profile
  project/interface-v1
  project/interface-v1-form
  project/interface-bind
  project/new
  project/check
  project/compile
  project/build
  project/run
  project/publish
  hub/i18n
  hub/catalog-common
  hub/info
  hub/catalog-manifest
  hub/catalog-verify
  hub/catalog-fetch
  hub/catalog-cache
  hub/catalog-history
  hub/catalog-object
  hub/update
  hub/search
  hub/install-interface-store
  hub/install-interface
  hub/install
  hub/uninstall
  hub/list
  hub/which
  hub/diagnostics
  hub/repair
  hub/upgrade
  hub/interface-upgrade
  hub/installed-view
  hub/interface-status
  hub/flow-help
  hub/invocation
  system/home
  system/config
  system/history-i18n
  system/history
  system/doctor-i18n
  system/doctor

taffish-cli
  package
  i18n
  run
  main

taf-cli
  package
  i18n
  run
  main

docs/standards/en
  taf-language-spec.md
  taffish-project-spec.md
  argument-passing.md
  generated-shell-contract.md
  runtime-container-spec.md

taffish-mcp
  package
  mode
  protocol
  reference
  i18n
  compiler
  app
  project
  tools
  interface
  runner-policy
  runner-oci
  runner
  invocation
  resources
  prompts
  server
  main
```

MCP 在编译时内嵌上方五份英文规范。源码构建时保留这些输入。Common Lisp [MCP 执行模块](taffish-mcp/usage.md)编入 `taffish-mcp`，通过 [han.process](../../../vendor/han/docs/user/process.zh-CN.md) 监管进程、启动后台任务。执行能力默认关闭。

查看 `help-v1` 静态检查时，从 `interface-v1` 和 `interface-v1-form` 入手。它们复用先加载的 `interface-bind-*` 模块判定示例。`interface-bind` 提供调用规划入口，另行检查包装器能否正确传参。

## 开发系统

`taffish.dev.asd` 保持生产模块的加载顺序，在相应模块中加入测试。`taffish-mcp` 的专项测试包括 `reference-test`、`interface-test`、`invocation-test` 和 `runner-test`。正式二进制不含测试定义。

Hub 测试还包括 `catalog-manifest-test`、`catalog-verify-test`、`catalog-fetch-test`、
`catalog-test`、`catalog-history-test`、`install-interface-store-test`、
`install-interface-test`、`interface-upgrade-test` 和 `interface-status-test`。
生产系统先加载项目的 interface 检查器，再加载 Hub，让 `taf check`、参数库校验和安装后检查共用同一套 CWL 规则。

共享的 `display` 和 `progress` helper 也有仅开发系统加载的测试文件。
`progress` 依赖已有显示宽度 helper，必须在需要报告人类状态的 project、Hub 命令实现之前加载。

生产 component 新增、删除或调整顺序时，必须同步修改 `taffish.asd` 与 `taffish.dev.asd`。
开发系统可以追加测试，但不能悄悄定义只在测试加载后才存在的业务行为。

## 加载顺序背后的意义

`taffish-i18n` 在 `han` 之后、语言与业务层之前加载，提供面向用户的文本显示接口，不依赖 `taf-core`。
随后 `taffish-core` 负责从 TAF 源码到 shell 的完整编译过程，`taffish-cli` 提供编译器的命令行入口。

`taf-core` 将编译能力接入项目、Hub 和运行环境。`taffish-core/flow` 从 TAF 源码读取内联调用和重定向，`taf-core/hub/flow-help` 根据已核验的本地安装逐步查询子步骤帮助。`taf-cli` 负责分发用户命令。`taffish-mcp` 复用核心 API 完成查询与预览，审批和隔离运行由执行器负责。

## han 系统

`vendor/han/han.asd` 定义了内置基础库。它当前被拆为：

```text
test
host
process
digest
deflate
zip
source
os
path
json
args
```

`han` 的定位不是 TAFFISH 业务逻辑，而是 TAFFISH 需要的一组稳定底座。比如参数规格解析放在 `han.args`，JSON 解析放在 `han.json`，路径处理放在 `han.path`，这样 `taffish-core` 和 `taf-core` 不需要重复实现这些基础能力。

## 包和系统的关系

TAFFISH 的包边界大体和系统边界一致：

| 包 | 主要目录 | 说明 |
| --- | --- | --- |
| `taffish.i18n` | `taffish-i18n/` | 共享的人类语言解析、catalog 与安全回退。 |
| `taffish.core` | `taffish-core/` | TAF 编译器核心 API。 |
| `taffish.cli` | `taffish-cli/` | `taffish` 命令实现。 |
| `taf.core` | `taf-core/` | `taf` 命令背后的核心业务 API。 |
| `taf.cli` | `taf-cli/` | `taf` 命令实现。 |
| `taffish.mcp` | `taffish-mcp/` | 面向 AI 客户端的 MCP stdio server。 |
| `han.*` | `vendor/han/` | 基础库子包。 |

如果新增文件，优先判断它属于哪个包的职责，而不是先判断它放在哪个目录。目录只是包和系统边界的落地形式。

## 修改 ASDF 的检查点

修改 `taffish.asd`、`taffish.dev.asd` 或 `vendor/han/han.asd` 前，应检查：

1. 新文件是否真的需要公开给系统加载。
2. 它依赖的结构、函数、宏是否已经在它之前加载。
3. 是否引入了反向依赖，例如 `taffish-core` 调用 `taf-core`。
4. 是否需要更新对应 package 的 `:export`。
5. 是否需要更新本文档和对应模块文档。

最常见的风险是把“上层命令行为”放进“下层语言核心”。例如 hub、install、project metadata 这些概念属于 `taf-core`，不应该污染 `taffish-core`。

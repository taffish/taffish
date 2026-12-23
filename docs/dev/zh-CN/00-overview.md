# 总体架构

TAFFISH 是一个面向生物信息学命令行工具与轻量流程的 shell-native 可复现执行与交付层。
它的本地参考实现定义 TAF 描述语言，将其稳定编译为 POSIX shell 脚本，并通过 `taf`
管理项目、Hub 消费、安装、运行和诊断。TAFFISH 不是通用 workflow engine。

## 命令与协议入口

当前仓库中有两个主要命令入口，以及一个面向 AI 的协议入口：

| 入口 | Lisp 包 | 面向对象 | 核心职责 |
| --- | --- | --- | --- |
| `taffish` | `taffish.cli` | TAF 编译器用户和底层调试者 | 读取 `.taf`，执行词法、语法、绑定、发射，输出 shell。 |
| `taf` | `taf.cli` | 普通用户、taf-app 作者、hub 使用者 | 创建项目、检查项目、构建、运行、发布、安装、搜索和诊断。 |
| `taffish-mcp` | `taffish.mcp` | MCP 兼容 AI 客户端 | 查询已安装 App 的参数说明，检查 Flow 子步骤，验证和编译 TAF，预览调用并查看运行结果。 |

随包的 [Reproducible Bioinformatics Skill](../../../skills/reproducible-bioinformatics/SKILL.md) 指导 AI 助手查询公开 Hub、核对本地环境。助手可使用已有的 MCP 连接，或在获准使用本地 Shell 后通过 Skill 启动 `taffish-mcp`。请[分别核对每条连接的模式](taffish-mcp/usage.md)。

默认的 `classic` 模式开放管理工具，关闭执行功能。助手进行改动前须获得授权。在 `execute` 模式下配置执行器后，每个符合条件的计划仍须人工单独批准，才能在隔离容器中运行。

## 核心链路

TAF 源码从文本到 shell 的链路如下：

```text
.taf source
  -> lex-taf
  -> parse-taf
  -> normalize-input-args / normalize-input-context
  -> bind-taf
  -> compile-taf-result
  -> emitter
  -> shell script
```

这条链路由 `taffish-core` 负责。每一步都应该尽量保持单向、显式和可调试：

| 阶段 | 主要文件 | 输入 | 输出 | 关键责任 |
| --- | --- | --- | --- | --- |
| 模型 | `model.lisp` | 无 | 条件、token、line、program、result 等结构 | 定义跨阶段共享的数据结构。 |
| 词法 | `lexer.lisp` | 文本流或字符串 | `taf-line` 列表 | 把 TAF 文本切成带位置的逻辑行。 |
| 语法 | `parser.lisp` | `taf-line` 列表 | `taf-program` | 识别 ARGS、RUN、子标签和参数规格。 |
| 输入 | `input.lisp` | 外部参数和上下文 | 规范化输入结构 | 把 CLI、容器、路径、CPU 等环境信息统一起来。 |
| 绑定 | `binder.lisp` | program、args、context | `taf-result` | 把参数和内置变量绑定到可编译结果。 |
| 发射 | `emitter/*` 与 `emitter/builtins/*` | 编译块 | shell 片段 | 按标签把 TAF 块转换为 shell。 |
| 编译 | `compiler.lisp` | program 或 result | shell 字符串 | 组织 prelude、block、finalize。 |

## 上层工作流

`taf-core` 建立在 `taffish-core` 之上，负责把语言编译器变成一个可使用的项目系统：

```text
taf new
  -> 创建项目，生成英文 help-v1 模板 docs/interface.cwl

taf check / publish
  -> 在本地检查项目元数据、入口、依赖和已有参数描述
  -> 发布要求发行提交中包含状态为 ready 的 help-v1 描述

taf compile / build / run
  -> 编译 TAF、构建包装命令或运行项目

taf update
  -> 刷新本地 Hub 索引，核验可选的参数库清单

taf install / taf install --repair
  -> 按索引对该 App 完整包装版本的推荐选择参数资料
  -> 核验随包描述，或按需获取指定的单件 ZIP
  -> interface 为 null、推荐未确认或存在冲突时，不采用新资料
  -> 缺少 interface 字段的旧记录和私有安装只检查随包描述

taf upgrade --interfaces
  -> 预演一个确切版本或全部已安装版本的资料更新
  -> 加 --yes 应用更新，无需重建 App

taf info / search / outdated / upgrade / prune / list / which / uninstall
  -> 查询 Hub 索引或管理已安装的 App 和版本

taf config / history / doctor
  -> 管理配置、查看历史和诊断安装环境

taffish-mcp
  -> 查询已安装 App 的选项，静态分析 Flow 子步骤
  -> 验证、编译或预览调用，不执行程序
  -> 在 execute 模式下将符合条件的计划送审并查询回执
```

## 目录总览

| 路径 | 作用 |
| --- | --- |
| `taffish.asd` | TAFFISH 主 ASDF 系统定义，决定加载顺序和模块边界。 |
| `load-taffish.dev.lisp` | 开发加载入口。 |
| [`load-taffish.lisp`](../../../load-taffish.lisp) | 从源码运行命令，或[将可执行文件构建到 `target/`](build-from-source.md#构建到-target)。 |
| [`scripts/build-from-source.sh`](../../../scripts/build-from-source.sh) 和 [`scripts/build-from-source.lisp`](../../../scripts/build-from-source.lisp) | Shell 脚本负责暂存和检查可执行文件，Lisp 适配器加载仓库内的系统并构建各个程序。 |
| `vendor/han/` | 内置基础库，提供跨平台与通用解析能力。 |
| `taffish-i18n/` | 共享的 CLI 人类语言选择、catalog 和安全回退。 |
| `taffish-core/` | TAF 语言核心。 |
| `taffish-cli/` | `taffish` 命令入口。 |
| `taf-core/` | `taf` 的项目、hub、系统能力。 |
| `taf-cli/` | `taf` 命令入口。 |
| `taffish-mcp/` | 面向 AI 客户端的 MCP stdio server。 |
| `skills/reproducible-bioinformatics/` | AI 助手使用的任务指南、参考资料、交接模板和辅助脚本。 |
| `install/` | 平台包安装脚本，以及打包脚本和安装器生成器共用的 [Skill 文件清单](../../../install/skill-files.txt)。 |
| `completion/` | shell 补全。 |
| `vim-highlight/` | TAF 语法高亮。 |

## 当前设计的核心判断

TAFFISH 的核心价值来自三件事的组合：

1. TAF 语言把工具、流程、参数和容器运行方式描述成一个可编译对象。
2. 编译结果是 shell，因此系统边界清楚，运行时依赖轻，可移植性强。
3. `taf` 和 hub 机制把单个 TAF 程序提升为可发现、可安装、可复现的应用生态。

维护代码时要保护这三个性质。任何改动如果让 `.taf` 变得难以静态检查、让输出 shell 变得不透明，或者让 hub 中的 app 难以长期维护，都应该谨慎评估。

当前稳定编译主路径是 `parse-taf -> bind-taf -> compile-taf-result`。`compile-taf-program` 是内部保留函数，不导出、未实现，调用方不应把它当成公开入口。

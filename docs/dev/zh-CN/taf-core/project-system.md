# taf-core 项目系统

项目系统位于 `taf-core/project/`，负责 taf-app 从创建到检查、编译、构建、运行、发布的本地工作流。

## 作用

项目系统把单个 `.taf` 文件放进一个可维护的应用项目中。它通过 `taffish.toml` 描述项目元数据，再调用 `taffish-core` 完成编译。

## 核心文件

| 文件 | 作用 |
| --- | --- |
| `i18n.lisp` | 注册 project 人类消息并渲染本地化状态/错误，不改变 project 数据。 |
| `common.lisp` | 项目通用常量、路径、helper。 |
| `digest.lisp` | 封装 [`han.digest`](../../../../vendor/han/docs/user/digest.zh-CN.md) 的文件和 UTF-8 字符串摘要，供项目及 Hub 身份检查使用。 |
| `new.lisp` | 创建 taf-app 项目骨架。 |
| `check.lisp` | 检查 `taffish.toml` 和入口文件。存在 `docs/interface.cwl` 时，使用 `han.digest:sha256-octets` 计算原始字节的摘要。 |
| `interface-reader.lisp` | 严格解码 UTF-8，拒绝重复的 JSON 键，按需保留数值原文。MCP 执行器也使用 `decode-utf8-octets`。 |
| `interface-metadata.lisp`、`interface-io.lisp` | 检查 CWL 元数据和输入输出声明。 |
| `interface-profile.lisp`、`interface-v1.lisp`、`interface-v1-form.lisp` | 选择 profile，核实身份，检查已冻结的 `help-v1` 字段、用法和完整示例。 |
| `interface-form.lisp`、`interface-form-rules.lisp` | 按原规则检查旧表单，提供共用的引用、条件表达式和示例值校验。 |
| `interface-bind-values.lisp`、`interface-bind-conditions.lisp`、`interface-bind-plan.lisp`、`interface-bind.lisp` | 判定一次调用，规划可支持的封装命令参数，不执行。见 [Core API](../api/taf-core-api.md#interface-api)。 |
| `compile.lisp` | 编译项目 TAF。 |
| `build.lisp` | 构建可分发产物。 |
| `run.lisp` | 在项目上下文中运行。 |
| `publish.lisp` | 发布相关逻辑。 |

## taffish.toml 的角色

`taffish.toml` 是 taf-app 项目的核心元数据文件。`project/check.lisp` 会读取它并检查：

1. package 名称。
2. kind，例如 tool 或 flow。
3. release 是否为正整数。
4. main 是否指向 `.taf` 入口。
5. 依赖字段是否合法。

当前实现包含一个小型 TOML 解析器，重点支持 TAFFISH 项目需要的子集。维护时不要假设它是完整 TOML 实现。

## 与 taffish-core 的关系

项目系统不应该自己实现 TAF 编译。它应当：

1. 读取项目元数据。
2. 定位入口 `.taf`。
3. 准备必要上下文。
4. 调用 `taffish-core` 编译。
5. 把结果放到项目或目标目录中。

如果项目系统开始直接解析 TAF 语法，说明职责越界。

## 修改指南

修改项目系统时应同步检查：

1. 新项目骨架是否仍能通过 `project-check`。
2. `taffish.toml` 的字段变化是否影响已有 taf-app。
3. build 或 publish 产物是否仍能被 hub index 描述。
4. README、completion 和 CLI help 是否需要更新。
5. 英文/中文人类输出变化时，生成 shell、project metadata、history 与 publish state 是否仍
   保持语言不变。

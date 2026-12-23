# project/check

`project/check.lisp` 是 TAFFISH 项目契约的中心。它读取 `taffish.toml`，检查项目文件和主 TAF，并返回标准 project plist。

## 作用

`%read-checked-project` 检查项目结构、`taffish.toml`、帮助文件和主 TAF。编译、构建、`taf run` 的编译步骤及安装时的源码构建都使用这个读取函数。缺少参数描述的旧 App 仍可构建。

`taf check` 调用 `project-check`，还会读取 `docs/interface.cwl`，离线按项目身份及文件声明的 profile 进行静态检查。缺少文件或使用合法模板可通过本地检查。描述无效或含不支持的能力时会报错。

`help-v1` 检查覆盖英文分段标题、声明类型、引用、证据、覆盖范围、规则及示例输入。完整示例复用调用判定器检查。示例的资源提示仅说明预期输入，检查时不打开资源。条件未决不能证明硬规则满足。文字准确性、工具实际行为和文件副作用须另行核验。

解码后的 `taffish:profile` 必须精确等于 `help-v1`。其他字符串在 `/taffish:profile` 处报错，模板也一样。`taf publish` 要求 `help-v1` 下有效的 `ready` 描述，须与包名、命令、仓库及完整包装版本匹配。预演阶段检查工作树，正式发布前核对候选 Git 提交里的描述。允许部分覆盖。[App 参数描述](../../../standards/zh-CN/taffish-project-spec.md#app-参数描述)

## TOML 子集

当前实现包含一个小型 TOML parser，支持 TAFFISH 需要的子集：

1. section。
2. key/value。
3. quoted string。
4. string array。
5. boolean。
6. 非负数字形式的 integer。

它不是完整 TOML 实现。维护时不要把它当成通用 TOML parser。

## 必需 section 和字段

`project-check` 会读取：

| section | 字段 | 要求 |
| --- | --- | --- |
| `[package]` | `name` | 非空，符合项目命名规则。 |
| `[package]` | `kind` | `tool` 或 `flow`。 |
| `[package]` | `version` | 非空且不含空白。 |
| `[package]` | `release` | 正整数。 |
| `[package]` | `main` | 项目相对路径，必须是 `.taf`。 |
| `[repository]` | `url` | Git 仓库 URL。执行 `taf publish` 时才要求 GitHub 地址。 |
| `[command]` | `name` | 必须以 `taf-` 开头。 |
| `[runtime]` | `pipe` | boolean。 |
| `[runtime]` | `command_mode` | boolean。 |

许可证、容器镜像、Dockerfile、构建平台、`[meta]` 和 `[upstream]` 均可选。
一旦在 `[container]` 中声明 `image` 或 `dockerfile`，就必须提供 `[smoke]`。
Flow 必须在 `[dependencies]` 中声明引用的命令及其指定的版本。

## 可选生态元数据

`project-check` 当前保持 `[meta]` 和 `[upstream]` 可选。它不要求这些 section
存在，也不会因为缺少它们而让本地项目报错。如果这些 section 存在，它们仍然需要
使用受限 TOML 子集。

`project-check` 当前不会把 `[meta]` 和 `[upstream]` 字段解释或规范化到返回的
project plist 中。Hub/index producer 负责消费这些生态元数据，例如
`[upstream].repository`、兼容别名 `[upstream].repo`、`[upstream].license`，
以及 `[upstream].citation`、`[upstream].doi`、`[upstream].pmid` 这类学术归属字段。

这个边界是刻意的：

1. 本地私有 app 和实验项目应该保持轻量。
2. 公开 Hub/index producer 可以施加更严格的收录规则。
3. 官方生态元数据要求应可以演进，但不破坏旧的本地项目。

## 主 TAF 检查

`%check-taf-main-file` 会确认 main 文件存在，并调用：

```lisp
taffish.core:parse-taf
```

这意味着 `taf check` 会做 TAF 静态语法检查，但不会绑定真实参数或执行。

## flow 依赖检查

对于 flow 项目，`project-check` 会扫描 `<taffish>` block 中的：

```text
[[taf: ...]]
```

并要求 `taffish.toml` 的 `[dependencies]` 声明这些依赖。

依赖发现与编译器共享私有源码边界扫描器。调用内被引号包裹的 `]]` 不会提前结束
调用，参数 token 或默认值中的标记不会产生依赖。扫描复用已解析的源码 token，
不绑定实际输入、不求值默认值，也不推断动态传入的命令名。依赖版本校验保持不变。

完整源码注释行不会产生依赖，包括带缩进的注释以及含空内容或未闭合内联样式标记的
注释，与 emitter 行为一致。字面的 `taf-*` 命令名接受 SPACE/TAB 分隔。此扫描不实现
普通代码后尾部注释或动态命令名的一般 shell 解析。

如果 inline 依赖是精确 artifact 名，例如带 `-v...-r...` 的形式，则 dependencies 必须包含对应版本。否则可以使用已有声明或 `latest` 语义。

缺失依赖时，错误信息会提示运行 `taf build` 同步。

## container image 检查

如果 `[container].image` 存在，`project-check` 会检查：

1. image tag 必须等于 `<version>-r<release>`。
2. main TAF 中必须有静态 container tag 使用该 image。
3. main TAF 中静态 container image 必须和 `taffish.toml` 一致。

这保证项目元数据、容器镜像和 TAF 入口不会相互漂移。

## smoke 元数据检查

如果项目声明了 `[container].image` 或 `[container].dockerfile`，`project-check`
会要求存在 `[smoke]`，并检查：

1. `backend` 若存在，必须是 `docker`、`podman` 或 `apptainer`。
2. `timeout` 若存在，必须是正整数。
3. `exist` 和 `test` 若存在，必须是字符串数组。
4. `exist` 和 `test` 至少有一个非空。

这个检查是声明式的，不运行容器。真正的 smoke 执行属于 Hub/index 自动化，
因为那里可以测试最终发布的镜像，并记录 digest/platform 元数据。

## 输出 project plist

`project-check` 返回 plist，重要字段包括：

| 字段 | 含义 |
| --- | --- |
| `:root-dir` | 项目根目录。 |
| `:toml-file` | `taffish.toml` 路径。 |
| `:name` | package name。 |
| `:kind` | `:tool` 或 `:flow`。 |
| `:version` | package version。 |
| `:release` | release integer。 |
| `:repository-url` | 项目的 Git 仓库 URL。 |
| `:command-name` | 逻辑命令名。 |
| `:main-path` | main 相对路径。 |
| `:main-file` | main 绝对路径。 |
| `:help-file` | `docs/help.md`。 |
| `:interface-status` | `:missing`、`:template` 或 `:ready`。 |
| `:interface-profile`、`:interface-revision`、`:interface-sha256` | 文件存在时返回 profile、描述修订号及原始字节的 SHA-256。 |
| `:interface-entry-coverage`、`:interface-stale-translations`、`:interface-binding-notes` | 入口清点范围与两个保留的结果字段。过期译文计数为 `0`，绑定备注为 `nil`。 |
| `:target-dir` | target 目录。 |
| `:runtime-pipe` | 项目声明的管道支持情况。 |
| `:runtime-command-mode` | 项目声明的命令模式支持情况。编译器依据 TAF 块和参数选择模式。 |
| `:container-image` | image。 |
| `:dependencies` | 规范化依赖。 |
| `:smoke` | 规范化 smoke 元数据 plist 或 nil。 |
| `:dockerfile` | Dockerfile 相对路径。 |
| `:container-build-platforms` | build platforms。 |

## 修改指南

修改 `project-check` 时要非常谨慎，因为它定义项目标准：

1. 新增 `taffish.toml` 字段时，要决定是否必需、是否兼容旧项目。
2. 改变 dependencies 规则时，要同步 `project-build` 的自动同步逻辑。
3. 改变 container image 规则时，要同步 `taf new` 和 hub index。
4. 错误信息应给出用户可执行的修复方向。

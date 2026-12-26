# taffish-mcp

使用前先看[客户端配置、调用示例和本地审批](usage.md)。

`taffish-mcp` 通过 stdio 为 AI 客户端提供结构化工具、资源和提示，支持查看 TAFFISH
状态、编写项目、编译和规划调用。运行计划需要配置内置执行器并逐次批准。

## 系统位置

`taffish-mcp` 在 `taffish-core`、`taffish-cli`、`taf-core` 和 `taf-cli` 之后加载。这是有意设计：

1. `taffish-core` 负责语言编译。
2. `taf-core` 负责项目、Hub、config、history 和 install 逻辑。
3. `taffish-mcp` 把已有安全能力转换成 MCP JSON-RPC tools/resources/prompts。

它不应该变成项目系统、Hub 系统或编译器的第二套实现。如果某条规则属于 TAFFISH 本身，它应该放在 `taffish-core` 或 `taf-core`；MCP 只负责调用它并整理结果。

## 编译边界

源码、文件、项目及已安装 app 的编译共享核心内联边界规则，见
[参数替换、转发与展示](../../../standards/zh-CN/argument-passing.md)。编译器在内部保留
源码及片段元信息。摘要中包含 `[[taf:` 的源码行只表示潜在调用，依赖解析需另行核对。
MCP 编译不会执行生成的 shell 或子 app。

## 人类 CLI Help 与机器语言边界

`taffish-mcp -h`、`taffish-mcp --help` 和 `taffish-mcp help` 属于人类 CLI 表面，
与 `taf`、`taffish` 一样遵循 `taf config language` 和 `TAFFISH_LANGUAGE`，并内置
英文、中文 help。

不带 help 参数启动 `taffish-mcp` 时会直接进入 stdio server，不建立人类语言上下文。
MCP tool/resource/prompt 名、description、schema、结构化结果和面向 AI 的 help 始终保持
稳定英文机器接口。

## 进程错误与中断

server 已处理的请求级失败继续返回 JSON-RPC error 或 tool error result，不会因此自动
终止 session。逃逸出 server 的致命启动或传输错误使用 `[TAFFISH-MCP-ERROR]` 前缀
写入 stderr，并以状态码 1 退出。报告无法写出时仍以失败退出，不向 stdout 发送备用文本。

外部中断与请求错误不同。SBCL 的 SIGINT 使用简短 stderr 诊断并退出 1；LispWorks
保留原生的 `<executable> : Interrupted - quitting` 固定 stdout 提示并退出 1，这是正常
protocol-only stdout 的已知例外。全局信号处理器和 SIGTERM 行为不变。边界范围及限制见
[han.host](../han/host.md)。

## 能力发现和离线帮助

旧客户端沿用 `initialize` 握手，默认版本为 `2025-11-25`。`2026-07-28` 路径使用
`server/discover`，并在每次请求的 `params._meta` 中携带协议版本和客户端能力。
通过 `tools/list` 查看当前模式可用的工具。实际调用也必须遵守相同限制。

给 `taffish_get_help` 传入 `topic: "reference"` 可列出内置英文规范。选择
`language`、`arguments`、`project-spec`、`flow`、`shell` 或 `containers`，
可再指定章节。续读时将返回的 `nextOffset` 作为 `offset`。改动规范后重新构建，
并在源码目录外验证离线读取。

## 已安装 App 的 interface

`taffish_get_app_interface` 调用 `taf.core:installed-interface-view` 核对安装收据、
版本化启动器、冻结快照、当前启用的描述及来源。无需 Index 或参数库 ZIP 即可离线
查询。随包描述、参数库补齐的描述和私有项目随包描述使用同一查询入口。

1. `target` 填包名、命令名或精确产物名。保持同一 `scope`（默认 `user`）。
   精确查询时，可将 `taffish_locate_app` 返回的 `artifact_name` 用作 `target`，
   省略 `version`。使用包名时，[版本选择器](../../../standards/zh-CN/mcp-interface-spec.md#阅读-app-和项目摘要)
   需包含打包修订号。若版本 ID 为 `v1.2.3-r1`，传入 `vv1.2.3-r1`。
   用定位结果的 `version_id` 或参数描述中的 `app.version` 核对原始版本 ID。
2. 从 `entries` 选择 `entry`。用 `scenario` 查看示例、条件和预期结果，用
   `parameter` 查看单个参数的完整说明。`query` 可筛选入口或所选入口的参数。
3. 保存 `appRef` 供规划使用。后续查询和 App 规划都传回 `interfaceSha256`，支持时
   一并传回同一次本地查询返回的 `provenanceSha256`。即使正文未变，第二项可选摘要
   也能固定来源和审核依据。任一摘要变化时重新查询，已有计划须重新生成，执行前重新送审。
4. 同一查询翻页时，保持服务进程和选择条件不变。将 `nextOffset` 作为 `offset`、
   `nextCursor` 作为 `cursor` 传回，可同时回传配对的 `queryId`。改变选择时移除
   `queryId`、`cursor` 和 `offset`。每页行数上限 `limit` 默认 10，范围 1–30。

定位返回 `business-error` 时，请阅读错误消息。参数描述查询失败时，请核对
[`status` 和 `reason`](../../../standards/zh-CN/mcp-interface-spec.md#已安装的-interface-和调用计划)。
`unavailable/not-installed` 表示当前范围内未找到匹配的安装。
`invalid/installation` 表示安装证据不一致。
`unavailable/inspection-failed` 表示检查未能完成。请保留已独立核实的启动器信息，
核对访问权限后再试。

返回的文字和示例路径都按不可信数据处理。分别查看覆盖范围、验证记录、原生规则
和场景规则。仅凭展示分组无法判断必填项。即使 CWL `outputs` 为空，也可能有流输出
或其他副作用。证据缺失、歧义或损坏时查看原因并参考原有帮助，禁止猜测执行绑定。

上下文较短时，客户端可以只展示[当前任务](usage.md#三种用法)所需的工具，并保留任务
切换入口。保留必填字段，优先传递 `structuredContent`。筛选工具不改变服务端权限。

## 安全边界

由服务进程的 `TAFFISH_MCP_MODE` 选择模式。未知值按 `readonly` 处理。
工具不能自行开启执行或批准计划。

| 模式 | 除查看、编译和规划之外的能力 |
| --- | --- |
| `classic`（默认） | 保留既有本地管理工具。更新索引、创建及构建项目会写入文件。安装和卸载默认 dry-run。 |
| `readonly` | 无。 |
| `execute` | `TAFFISH_MCP_RUNNER` 以绝对路径指向本程序时，可查计划摘要、送审、启动已批计划和查询回执。管理工具仍禁用。 |

`taffish_update_index` 在调用方显式传入 `syncInterfaceCatalog: true` 时也缓存 v2 小清单。此操作不改已安装的 App。
授权执行安装时可按需获取所选 ZIP。单独更新说明（`taf upgrade --interfaces`）和修复均由 CLI 另行授权处理。

`taffish_plan_invocation` 生成预览。`kind: "app"` 使用 `appRef`、`scope`、
`interfaceSha256`、`entry`、`scenario` 和带类型的 `values`。支持时一并传入
同一次查询返回的 `provenanceSha256`。选择 `file` 或
`project` 时分别使用 `path` 或 `startDir`，声明输入文件、预期输出文件和 stdin
来源。运行本地代码还需要单独启用 `TAFFISH_MCP_ALLOW_CODE=1`。申请执行前核对
准确目标、输入、输出和限制。

通过 `taffish_get_version` 的 `includeIdentity=true` 对照本机文件和收据。模式只描述当前连接，参见[双连接配置](usage.md#在同一对话准备和运行)。所有模式均可用 `taffish_plan_install` 和 `taffish_plan_uninstall` 预演，两个工具没有写入选项。

[内置执行器](../../../../taffish-mcp/runner.lisp)使用同一个可执行文件和本机 Docker 或 Linux Podman，每份计划固定一个本地镜像。先用 `taffish_check_execution` 预检，再确认具体计划的 `executionEligible`。核对[有效资源限额](usage.md#设定资源预算)和 `taffish_get_plan_summary`。将原始 `planId` 和 `requestKey` 传给 `taffish_request_run_review` 送审。经用户在独立终端批准后，用同一对标识调用 `taffish_start_approved_run`。兼容入口 `taffish_run_plan` 仍可处理两个阶段。断开重连后先用 `taffish_get_run_result` 查回执并核对产物。

编译工具仍不执行返回的 shell。工具接口始终不提供直接 `taf run`、`taf publish`、
镜像构建和推送、任意宿主机 shell 执行。

Smoke 和 trust 元数据只作为数据暴露给 AI 检查。MCP 不会运行 smoke command，
也不会拉取镜像或启动容器来验证它们。

`taffish_check_environment` 是 `taf.core:system-doctor` 的只读投影，返回 home、
config、index、PATH、completion、Vim/Neovim、Apptainer SIF cache 和有时间上限
backend probe 的 additive diagnostic schema。它的 input schema 明确不包含
init、fix、force 或 repair 操作，也不会修改配置或权限、启动服务、拉取镜像或
运行容器。

可选 `check` 为 `environment`（默认）、`index` 或 `hub`。
`targets: ["APP", "taf-APP-v1.4.0-r1"]` 仅与 `check: "hub"` 搭配使用。
index/hub 检查完全离线，不探测后端。即使 `exit_code` 为 1，返回诊断结果仍表示
工具调用成功；应读取 `diagnostic_status`、每项 `inspection.state` 和问题代码，
不能只检查 `isError`。参数无效仍返回工具错误。不新增工具名或自动修复能力。
旧 manifest 缺失只是未验证证据，不等于损坏；不安全链接/未知格式保持 unknown。
人类语言配置不会翻译机器字段。
`hub_command` 是无版本命令入口的独立警告，不代表对应 `hub_installation`
的产物损坏。应分别读取两类检查，不把缺少证据解释成正常或损坏。

默认人类 Hub 摘要不限制 MCP 的证据：结构化检查和 issues 完整保留，机器字段与类型稳定。
共享只读扫描使用批量探测加速，不引入持久验证缓存或减少摘要校验；MCP 不输出人类 TTY/
日志进度。CLI/core 的 `install --repair` 刻意不暴露给 MCP：不新增 repair tool、参数或
执行入口，既有 install tool 也不是 repair 入口；classic 模式保留原有写入控制。

Package 维护工具以 planner 为核心。`taffish_check_outdated`、
`taffish_plan_install_all`、`taffish_plan_upgrade` 和 `taffish_plan_prune`
调用的仍然是 CLI 使用的 `taf-core` 维护 API，但在 MCP 中始终保持 dry-run
语义。它们可以读取本地 index 和 install metadata，但不能安装、升级、清理、
删除文件或运行容器。

这些 planner 以 index.latest 为在线目标，使用统一版本比较器判断本地优先级，
包括混合数字后缀；不会自动降级。prune 计划要求同源 latest 已安装且验证有效，
缺少目标或受到保护的版本不会进入删除列表。工具名称、参数 schema 与 dry-run
安全边界保持不变。

增量 `validation`/`validations` 字段将文件证据与版本状态分开。
旧的未验证安装不阻断普通计划；选中安装为 invalid/unknown 时汇总明确的处理建议，
在写入型计划应用前阻断。prune 保护包含未验证证据的整个包。

对于暴露 `containerBackend` 的 compile 工具，有效 backend 的优先级是：

1. 显式 MCP tool 参数 `containerBackend`。
2. MCP server 进程环境中的 `TAFFISH_CONTAINER_BACKEND=apptainer|podman|docker`。
3. 自动后端选择。

本次编译中，候选含 `container` 的标签（包括 `<docker/container:...>`）都受此设置影响。
仅列出具体后端的标签保留声明顺序。编译工具不会执行 shell 或启动容器。详见[后端选择](../../../standards/zh-CN/runtime-container-spec.md#后端选择)。

MCP compile 工具也会继承 MCP server 进程中的本机 runtime arg 环境变量：

1. `TAFFISH_DOCKER_RUN_ARGS`
2. `TAFFISH_PODMAN_RUN_ARGS`
3. `TAFFISH_APPTAINER_RUN_ARGS`

这些变量只影响生成的 shell，不授予执行权限。

## 主要文件

| 文件 | 职责 |
| --- | --- |
| `package.lisp` | 包导出。 |
| `protocol.lisp` | MCP JSON-RPC framing、response helper、JSON 转换、version/help 文本。 |
| `i18n.lisp` | 只为人类 CLI 入口提供内置英/中文 help。 |
| `mode.lisp` | 进程级能力选择与工具调用限制。 |
| `reference.lisp` | 构建时嵌入规范并按主题和章节查询。 |
| `interface.lisp` | 已安装 interface 的只读查询和分页。 |
| `runner-policy.lisp` | 检查工作目录、输入文件、容器引擎和固定镜像，记录执行快照。 |
| `runner-oci.lisp` | 准备输入、监管隔离容器、收集声明的输出并清理运行环境。 |
| `runner.lisp` | 管理冻结计划、独立审批、单次执行和回执。 |
| `invocation.lisp` | 调用预览、计划身份、提交和结果查询。 |
| `compiler.lisp` | 基于 `taffish-core` 的 source/file 验证、编译和摘要。 |
| `app.lisp` | 已安装 taf-app 的解析、检查、用法摘要和安全 app invocation compile。 |
| `project.lisp` | 当前项目检查、用法摘要、check、compile 和安全 build helper。 |
| `tools.lisp` | MCP tool 注册和分发。 |
| `resources.lisp` | MCP resources，包括帮助、tool 模型、当前项目文件和维护者指引。 |
| `prompts.lisp` | 引导 AI 客户端走安全流程的 MCP prompts。 |
| `server.lisp` | stdio JSON-RPC server loop。 |
| `main.lisp` | `taffish-mcp` CLI 入口。 |

## Tool 设计

Tool 名字统一使用稳定的 `taffish_` 前缀。名字应该足够短，方便 AI 理解；也要足够明确，能看出所属领域：

1. `taffish_compile_source` 等 source/file tool 是编译器 helper。
2. `taffish_inspect_app`、`taffish_summarize_app_usage`、`taffish_compile_app_invocation` 是 taf-app helper。检查/摘要结果应在可用时暴露 smoke/trust 元数据。
3. `taffish_check_project`、`taffish_inspect_project`、`taffish_compile_project` 是当前项目 helper。项目检查/摘要结果应在可用时暴露 smoke/trust 元数据。
4. Hub/system helper 提供安全查询和 dry-run 操作。
5. `taffish_check_outdated`、`taffish_plan_install_all`、
   `taffish_plan_upgrade` 和 `taffish_plan_prune` 是 package 维护 planner；
   MCP 应先用它们生成计划，再建议用户执行有副作用的 CLI 命令。
6. `taffish_check_environment` 复用 core doctor result，只暴露只读结构化诊断，
   不能获得 init/repair 输入。
7. 用 `taffish_get_app_interface` 查询已安装 App 的参数，用 `taffish_plan_invocation` 预览调用。只有配置好执行器的 `execute` 连接才提供[送审、启动和回执工具](../../../standards/zh-CN/mcp-interface-spec.md#受控执行)。每个符合条件的计划都须经人工单独批准后才能执行。

错误结果应尽量使用结构化输出：

```json
{
  "ok": false,
  "error": {
    "kind": "business-error",
    "message": "human-readable error"
  }
}
```

这很重要，因为 MCP 客户端不应该通过解析英文文本来判断发生了什么。

## Resources 和 Prompts

Resources 是 AI 在选择工具前可以读取的参考材料，应该保持简洁、可操作。Prompts 应编码推荐工作流，而不是长篇说明文。

好的 resource 应说明：

1. 有哪些工具。
2. 哪个工具适合哪个安全任务。
3. 当前项目包含什么。
4. 哪些事不应该通过 MCP 做。

不好的 resource 会重复全部源码，或者引导 AI 绕开 TAFFISH 命令。

## 修改指南

修改 `taffish-mcp` 时，应检查：

1. 新 tool 是否和已有 tool 重复。
2. 工具列表和调用是否都将执行限制在独立批准的计划内，并排除发布、镜像构建和任意宿主机 shell。
3. 是否调用已有 `taffish-core` / `taf-core` 逻辑，而不是重新实现。
4. 返回 JSON 是否保持数组为数组、对象为对象。
5. 错误结果是否有足够结构，方便 AI 客户端处理。
6. resources/prompts 是否说明了推荐安全流程，但不过度占用上下文。
7. 维护 planner 是否仍为 dry-run，既有写工具是否保留显式控制，repair 是否仍未暴露。

## 人类命令状态提示

CLI 阶段提示不进入 MCP stdout 或 stderr。工具保留已有静默 core 调用及结果 schema，
不新增进度工具或通知。人类显示合同见[命令状态与进度](../taf-core/command-progress.md)。

CLI 的 `taf install --all-installed --repair` 单独预览本地全部已安装版本的修复；
它不是 MCP 工具或参数，不扩张 AI 写权限。MCP 维护计划继续使用 index.latest 语义。
doctor 保持只读，人类摘要的调整不裁剪其完整结构化诊断。

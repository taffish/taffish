# TAFFISH MCP 接口规范

本页定义客户端接入本源码版本时使用的 `taffish-mcp` stdio 契约。

## 范围

`taffish-mcp` 可以通过工具、资源和提示提供以下能力。

1. 版本和帮助元数据。
2. source/file 的验证、摘要和编译到 shell。
3. 已安装 taf-app 的查找、检查、用法摘要、trust/smoke 元数据暴露和 invocation compile。
4. 当前项目的 check、inspection、用法摘要、trust/smoke 元数据暴露、compile、项目创建和本地 command wrapper 构建。
5. Hub search/info/list/which/update 操作。
6. config、environment 和 history 查询操作。
7. 默认 dry-run、允许显式实施本地变更的 install/uninstall helper。
8. 离线查询已安装 App 的描述，并根据带类型的输入预览调用。
9. 显式启用后提交逐次批准的隔离计划，并查询运行回执。

工具接口不提供以下操作。

1. 任意宿主机 shell 执行。
2. 直接调用 `taf run`。
3. `taf publish`。
4. 容器镜像 build、push 或 registry mutation。
5. 任意文件编辑，或在管理工具规定的写入范围以外静默覆盖文件。

## 传输

通过 stdio 传输按行分隔的 JSON-RPC 2.0 消息。既有 `initialize` 路径支持协商
`2025-11-25`（默认）、`2025-06-18`、`2025-03-26` 或 `2024-11-05`。
`2026-07-28` 使用 `server/discover`，每次请求在 `params._meta` 中传入
`io.modelcontextprotocol/protocolVersion` 与
`io.modelcontextprotocol/clientCapabilities`。此路径逐条发送请求，拒绝批处理。
新版[服务发现、列表及资源读取](https://modelcontextprotocol.io/specification/2026-07-28/server/utilities/caching)的完成响应返回
`ttlMs=0` 和 `cacheScope=private`，旧协议响应保持原样。
通知不得触发工具调用。携带匹配 `requestId` 的 `notifications/cancelled`
可以请求取消正在运行的任务，最终状态以回执为准。

`stdout` 保留给 MCP 协议消息。诊断日志应写入 `stderr`，避免破坏 JSON-RPC framing。

## Tool 命名

工具名称必须使用 `taffish_` 前缀。

名称应该清楚且稳定。如果 tool 被重命名，旧名称应保留为 alias 直到文档化的移除点，或者这次变化应被视为 MCP 接口破坏性变更。

推荐领域：

| 领域 | 示例 |
| --- | --- |
| compiler | `taffish_validate_source`、`taffish_compile_file` |
| taf-app | `taffish_inspect_app`、`taffish_compile_app_invocation` |
| invocation | `taffish_get_app_interface`、`taffish_plan_invocation`、`taffish_get_plan_summary`、`taffish_request_run_review`、`taffish_start_approved_run`、`taffish_run_plan`、`taffish_get_run_result` |
| project | `taffish_check_project`、`taffish_compile_project` |
| Hub | `taffish_search_apps`、`taffish_install_app` |
| system | `taffish_check_environment`、`taffish_get_config` |

## 检索本地 Index

先检查 `taffish_search_apps` 的输入声明是否包含 `compact`。支持时可先传
`{"query":"example","compact":true}`。候选顺序与 `taf search` 相同。
命中不能证明 App 已安装或支持某个选项。把索引文字当作资料处理。

- 精简页返回 `query`、`scope`、`total`、`limit`、`offset`、`nextOffset` 和
  `matches`。默认每页 5 条，显式传入的精简页 `limit` 必须是正整数。
  空页使用 `matches: []`。
- 每条含 `name`、`version_id`、`kind`、`command`、`matched_fields` 和
  `summary`。版本、类型、命令或摘要缺失时对应值为 null。
  `matched_fields` 只列命中的元数据字段，可以为空。摘要超过 160 个字符时，
  在该上限内以省略号结尾。名称和版本 ID 始终完整。
- 继续翻页时，保持查询词、范围及 `compact: true`，把 `nextOffset` 复制到
  `offset`，遇到 null 停止。偏移量是从 0 开始的记录数，与 Interface 游标无关。
  Index 更新后从头查起。
- 省略 `compact` 或传 false 时保留完整响应及原记录，默认上限 20 条。
  两种形式均接受非负整数 `offset`，默认 0。旧服务可能忽略未知输入，
  依赖短页前需确认服务能力。

给 `taffish_get_app_info` 传 `compact: true`，可获取 `scope` 和
`taf info --compact` 的各字段，包括 `name`、`command`、`kind`、`version_id`、
`summary`、`latest`、`selector` 和 `versions`。实际选中的 `version_id` 可能不同于
推荐的 `latest`。按包名查询时，`version` 要含 `-rN`。用
`taf info PACKAGE UPSTREAM --compact --json` 精确匹配上游版本，取包装号数值最大的一版。
保留 `version_id` 核对身份。在同一范围内，将返回的 [`selector`](hub-index-spec.md#version-id)
填入 `version` 或作为 `taf install` 的版本参数。

搜索结果的 `matched_fields` 命中不能证明某个词是关键词数组中的精确成员。
若所选记录的 `meta.keywords` 是全字符串数组，且该数组经 Han 紧凑 JSON 编码后
不超过 1024 个 UTF-8 字节，MCP 精简信息保留原数组，包括空数组。字段缺失、
格式异常或超限时省略 `meta`，成员关系仍未知。省略 `compact` 可核对完整记录中的
`record.meta.keywords` 和已有的 Interface 推荐信息。

`taffish_list_apps` 的 `local` 模式（默认）列出本地安装，`online` 模式列出本地
Index。传 `compact: true` 返回 `mode`、`scope`、`total`、`limit`、`offset`、
`nextOffset` 和 `items` 数组，默认每页 5 行。要分页读取完整记录，从
`offset: 0` 和正整数 `limit` 开始。像搜索一样按行续读，保持模式和范围一致。
未启用精简且未显式传偏移量时，保留原有返回结构和空值。

## 本地写操作与 Dry-Run 默认值

服务进程通过 `TAFFISH_MCP_MODE` 选择模式。工具发现与实际调用必须执行同样的
限制。客户端不能通过工具参数切换模式。

| 模式 | 下表中的管理工具 | 检查、编译和规划 | 运行与结果查询 |
| --- | --- | --- | --- |
| `classic`（默认） | 开放 | 开放 | 禁用 |
| `readonly` 或未知值 | 禁用 | 开放 | 禁用 |
| `execute` | 禁用 | 开放 | 需要配置内置执行器 |

支持覆盖目录的工具仅在 `classic` 模式展示并接受对应的目录参数。

`taffish_list_history` 读取个人历史，可能包含系统安装的 App 的运行记录。读取前须获得许可。
省略 `scope` 或传入 `user`。工具会在读取日志前拒绝 `scope=system` 和 `systemHome`。
仅 `classic` 支持用 `userHome` 指定个人目录。安装范围不能用于筛选历史事件。

以下五项管理工具在 `classic` 中沿用原有本地写入能力。

| Tool | 本地影响 |
| --- | --- |
| `taffish_update_index` | 刷新本地 Index。显式设置 `syncInterfaceCatalog: true` 可同时缓存 v2 小清单，默认 false。此步骤不下载单件 ZIP。 |
| `taffish_create_project` | 在服务进程当前工作目录下创建项目文件。`repo` 接受的 Git 地址与 `taf new` 一致。 |
| `taffish_build_project` | 构建命令封装和源码快照。对于 Flow，可能重写项目 `taffish.toml` 的 `[dependencies]` 节。不构建镜像，也不运行项目。 |
| `taffish_install_app` | 默认 `dryRun: true`；显式 `dryRun: false` 安装本地 app，并在未禁用依赖安装时安装其依赖。 |
| `taffish_uninstall_app` | 默认 `dryRun: true`；显式 `dryRun: false` 删除选定的本地安装。 |

`taffish_plan_install_all`、`taffish_plan_upgrade` 和 `taffish_plan_prune` 仍然只做
规划，不执行建议的变更；它们与允许显式写入的 install/uninstall helper 不同。
创建 Dockerfile 或镜像 workflow 不会执行 workflow，也不会构建容器镜像。
客户端应区分预览结果和写操作，并在调用写工具前确认该动作属于用户当前任务的授权范围。

构建 Flow 前，应说明依赖同步可能移除过期条目和节内注释，确认授权覆盖这项写入和
构建产物。同步先于缓存检查，即使 `command.status` 为 `up_to_date`，项目清单也可能已经改变。

`taf install --repair` 仍限另行授权的 CLI 操作。更新和修复都要沿用原安装范围。
更新 Index 或参数库时不得隐式修复已安装的 App。只有 CLI 提供单独授权的 `taf upgrade --interfaces`。实际安装可按需获取指定单件，预演不获取。

用 `taffish_get_app_info` 查看索引推荐，用 `taffish_locate_app` 定位实际安装。先核对精确身份再比较字段。检查过期及预演软件升级时，`interfaces` 逐个安装版本列出说明状态，与软件变更分开。缓存中有压缩包并不代表已启用。

规划以本地 `taffish_get_app_interface` 返回的内容为准。保留 `scope`、`appRef`、`interfaceSha256` 和 `provenanceSha256`。继续固定查询或规划调用时传入两项摘要。若有变化，重新查询、规划和送审。v2 库来源的 `verified` 表示已核验公开审核件，历史库记录可显示 `approved`，随包来源显示 `not-attested`。这些状态均不授予执行权限。

若有 `reviewSha256`，它标识该来源记录的审核原文。随包文件没有库审核摘要。冻结计划摘要使用 `interface_sha256`、`provenance_sha256` 和 `review_sha256`。查询 Flow 参数槽时，沿用返回的子查询，摘要属于子工具。查到说明不保证参数正确传递。

选中的安装项可以报告说明来源、修订和是否仍需获取 ZIP。跳过软件升级不会自动采用待更新的说明。

### 安装与卸载预演

`taffish_plan_install`、`taffish_plan_uninstall` 和 `classic` 下对应的 `taffish_install_app`、`taffish_uninstall_app` 都要求在 `target` 和非空数组 `targets` 中二选一。

- 每个目标和显式传入的 `version` 都必须是字符串，且至少包含一个空格、制表符、回车（CR）和换行（LF）以外的字符。MCP 原样传递有效字符串，不裁剪首尾空白。
- 只有一个目标时才能传 `version`，单元素数组也可使用。版本须含打包修订号 `-rN`。开头的一个小写 `v` 表示标签前缀，因此版本 ID 为 `v1.2.3-r1` 时传 `vv1.2.3-r1`。使用带完整版本的命令名时省略 `version`。
- `force`（默认 `false`）、`installDependencies`（仅安装，默认 `true`）和 `dryRun`（仅管理工具，默认 `true`）只接受 JSON 布尔值 `true` 或 `false`，拒绝字符串、数字和 `null`。卸载时 `force` 允许跳过缺失目标，匹配多个版本时仍须明确选择。

MCP 在处理任何目标前检查参数类型、空白值和选择条件的组合。批量操作中途失败时，已完成的变更不会回滚。

实际安装后，逐项查看 `installed_p`。安装固定来源提交的版本时，`source_commit_verified_p` 和 `actual_source_commit` 分别报告核验结果和实际提交。`interface` 单独报告参数资料的采用情况。

安装预演成功后，批准变更前应逐项检查 `results`。

- `path_effects` 分别说明安装目录（`install_root`）、版本启动器（`launcher_file`）和命令别名（`command_launcher_file`）是新建（`create`）、替换（`replace`）还是尚未核实（`unverified`）。刷新已有别名不保证此版本成为默认版本。
- `install_dependencies_p` 说明是否启用依赖安装。`dependency_preview` 只列直接声明的依赖。每项包括 `query`、请求的 `version_id`（默认版本为 null）和 `status`。解析成功时另有 `package_name`、`resolved_version_id` 和 `artifact_name`。
- `skipped` 表示已禁用依赖安装，`unresolved` 表示本地索引无法解析声明。`missing` 表示安装目录与版本启动器均不存在，`present` 要求安装目录和版本启动器在位，且收据中的包名、完整版本 ID、产物名与安装路径均匹配。`unverified` 表示证据不完整或不一致。预演会检查可解析的依赖之间有无路径冲突，只列出直接依赖，不保证安装健康或实际安装成功。

### 连接和能力核对

工具按可能产生的影响提供 `readOnlyHint`、`destructiveHint`、`openWorldHint` 和 `idempotentHint`。提示只供参考，分发时仍须校验权限。安装和卸载工具默认预演，但具有写入能力。只需预演时，所有模式均可用 `taffish_plan_install` 或 `taffish_plan_uninstall`。这两个工具接受相应的目标选项，拒绝 `dryRun`。

`taffish_get_version` 报告 `mode`、`management_enabled`、`execution_enabled` 和 `connection`（工作区、范围、用户和系统安装目录及 `home_override`）。内置版本描述此服务。指定 `includeIdentity=true` 后可核对 `identity.executable`、`startup_file_unchanged`、`startup_sha256`、`disk_sha256`、`same_bytes`、`receipt_sha256` 和 `receipt_mcp_sha256`。启动文件摘要仅在文件属性与启动记录一致时按需计算。未知值为 null。本机文件观测无法证明内存程序身份或发布者真实性。私有路径应保留在本机。

所有模式下均可无参数调用 `taffish_check_execution`。`disabled` 表示本连接缺少执行接口。`blocked` 通过 `issues` 中的 `code`、`message`、`next` 说明缺失条件。`checked` 表示完成单个已配置镜像的初步检查，`needs_plan` 表示多个镜像需结合具体声明选择。按返回情况查看 `imagePolicy`、`imageCount`、`codeAllowed` 和 `resources`。宿主负责隔离独立审批权限。上述状态均不授予执行许可，也不保证运行成功。

## 已安装的 interface 和调用计划

1. `taffish_get_app_interface` 和 `taffish_locate_app` 均必填 `target`，
   沿用相同的 `scope`（默认 `user`，也可选 `system`）。精确查询时，优先将已返回的
   `artifact_name` 或 `appRef` 作为 `target` 并省略 `version`，也可用包名和
   [版本选择器](#阅读-app-和项目摘要)。用 interface 返回的 `app.version`
   或定位结果的 `version_id` 核对原始版本 ID。

   定位失败可能是收据异常或检查未能完成（`inspection-failed`）。两者均不能证明未安装。
   仅凭启动器名称也不能确认安装成功。

   interface 查询核对已安装版本、收据、启动器、冻结快照和当前启用的描述。
   不得联网获取 Index、写入文件或借用相邻版本。证据缺失或无效时检查 `reason`，
   有歧义时先明确选择目标。
   若 `reason=interface`，可从 `issue`、`location` 和 `detail` 定位描述错误。
   `unavailable/not-installed` 表示未找到匹配的安装。
   `invalid/installation` 表示安装证据不一致或已损坏。
   `unavailable/inspection-failed` 表示无法核实本地证据，应核对安装范围、
   文件访问权限和宿主是否允许启动本地检查进程。不能据此认定未安装、已损坏或启动修复。
2. 选择 `entry` 后，用 `scenario` 查看示例、规则和预期结果，或用 `parameter`
   查看单个参数的完整定义。对于 `help-v1`，省略入口时只可选择已声明的 `#main`。
   概览中 `explicitEntryRequired=true` 时须显式选入口，不能猜测第一项。
   将返回的完整 ID 或键填入 `entry`、`scenario`、`parameter` 或 `slot`，即使超过 512 个字符也不要截断。
   如有分片，先拼接再复制。只查参数时，响应不含场景。要核对适用范围，保留目标、原先指定的版本、
   范围、入口和 `interfaceSha256`，去掉 `parameter` 和分页字段重查入口。选择适用的
   `scenarios[].key` 作为 `scenario`，与 `parameter` 一并查询。
   `query` 筛选入口或参数列表。`limit` 可选 1–30，默认 10。

   用 `compact: true` 查找入口、参数 ID 和场景键。选中单个参数时保留其定义和
   `defaultLexemes`。精简导航页和参数页保留完整的 `app` 对象。`app.version`
   是完整包装版本 ID，`app.command` 是无版本命令名，`appRef` 标识启动器，
   `revision` 是描述修订号。精简结果带有 `compact: true` 和 `notice`，会省略证据、
   完整规则、结果和风险等详情。判断能否调用前，先去掉 `compact` 获取完整信息。
   带 `scenario` 或 `slot` 的查询即使启用精简也保留完整语义。

   `pageBytes` 可选 2048–16384 字节，精简模式默认 4096，其他情况默认 16384。
   上限针对编码后的单页或单片。JSON-RPC 封装和客户端显示可能额外增加长度。
   续查时原样保留查询字段，包括 `target`、已指定的 `slot`、`trail`、`compact`、
   `pageBytes` 等。显式指定的默认值要保留，原本省略的继续省略。将
   `nextOffset` 作为 `offset`，沿用响应中的 `interfaceSha256`（正偏移量时必填）。
   还须在同一会话中将 `nextCursor` 作为 `cursor` 传回。每次首查独立分配
   `queryId`，可随游标回传以核对两者是否匹配，也可省略。只传 `cursor` 无法续查。
   游标过期或查询、摘要、来源记录变化时，移除 `queryId`、`cursor` 和 `offset`，重新查询。
   遇到 `fragment` 时，游标推进而偏移量可能不变。按顺序拼接当前页分段，核对 UTF-8 字节的
   `frameSha256` 后再解析，继续翻页直到 `nextCursor` 为空。单段信息不完整。
3. `taffish_plan_invocation` 选择 `kind: "app"` 时使用返回的 `appRef`、`scope`、
   `interfaceSha256`、`entry`，将场景 key 填入 `scenario`。`values` 对象以声明的输入 ID
   为键，省略未指定的输入。
   `File` 和 `Directory` 要传资源对象，例如
   `{"class":"File","path":"example.nwk"}` 和 `{"class":"Directory","path":"example-dir"}`。
   这两种类型不接受裸字符串。只给类别仍缺路径映射。将示例路径替换为实际输入，
   不要用帮助示例中的 `resourceHint` 代替映射。声明为 `string` 的路径仍传字符串。
   规划器检查受支持的 help-v1 绑定、原生条件和场景条件。不得执行描述中的代码、
   从文案猜测选项或自动填入示例。若有 CWL 默认值，缺键和显式 `null` 均回填。
   `0` 和 `false` 保留原值及类型。`supplied` 看键是否存在，`defined` 看有效值
   是否为非 `null` 值，`emitted` 看绑定是否实际发出命令词。结合 `inputScope`
   解读 `inputs`。未列项在 `closed` 用法中超出范围，在 `open` 用法中适用性未定。
   `common` 只列常用项。必填条件由类型、默认值和规则决定。
   CWL 输出为空时仍可能有文件或流输出。
   查看 `assessment`（已绑定预览中位于 `binding` 下）中的有效输入、数字原文、未满足的
   规则、缺少的资源、条件结果与风险。逻辑词不保证 shell 传递。可选 `context`
   中的 `stdin`、`available`、`occupied`、`pendingIndex` 和 `complete` 只用于假设性
   预览。即使传入空对象也只能预览，没有假设时应省略 `context`。不得将协议 stdin
   当作 App 输入。只有通过校验的 `help-v1` 描述可提供 App 绑定。
   其他 profile 字符串在查询时报告协议不受支持。规划到此停止，不推导参数或生成计划 ID。安装状态另行核实。
4. 预览已保存的 TAF 文件时使用 `kind: "file"` 与 `path`，预览项目时使用
   `kind: "project"` 与 `startDir`。按需声明 `args`、`inputs`、`outputs`
   和 `stdin`。stdin 指向输入文件，MCP 传输流保留给协议消息。
5. 规划不得启动目标 App、TAF 或容器任务。执行模式可只读检查本地引擎与镜像，不拉取镜像。
   App 计划先查外层 `status` 和 `executionEligible`。有 `binding` 时，查看
   `binding.diagnostics` 和 `binding.assessment.effects`。绑定受阻时，直接查看结果中的
   `diagnostics` 和可能存在的 `assessment.effects`。先看具体的 `field`、`message` 和适用的
   `rule`，再看通用的 `not_ready`。数组下标从零开始。已绑定的预览还要看 `restriction`。
   App 规划结果的 JSON 文本优先展示外层判定。客户端应按键读取完整对象，不依赖键的顺序，
   也不要把开头的片段当作完整结果。缺少信息不能排除副作用。可能的状态包括
   `descriptor_error`、`invalid`、`needs_input`、`needs_resource`、`unsupported`
   和 `unknown`。有效的 `preview_only` 结果不授予执行权限。客户端必须区分外层
   计划状态、`executionEligible` 和绑定状态。App 文案和进程输出均按不可信数据处理。

优先读取 `structuredContent`。即便 `isError=false`，编译仍可能返回 `ok=false`，
规划也可能返回 `status=invalid`。明确要求预览封装时，给 `taffish_compile_app_invocation`
传入 `target` 和原始 `args`，需要可解析的本地 Index 条目和已安装的源码。
沿用查询用法摘要时的 `scope` 和已核实的完整安装版本。传入启动器处理后剩下的字符串。
去掉启动器名及它已消费的 `--` 或 `--compile`，保留实际程序、子命令、工具自己的
`--` 和生成的 Shell 仍需的字面字符。与类型化 `values` 的对照见[包装器调用](argument-passing.md#包装器调用)。
成功仅说明
TAFFISH 完成了声明主入口的绑定与编译。底层选项是否合法仍未知，原先的规划失败
仍然有效，编译不授予执行权限，也不能证明实际运行过。封装编译器返回结果时，
`compiled` 表示编译是否成功，`executed` 为 false，`app_option_validity` 为
`unknown`。成功看 `shell`，失败看 `error`。两种情况下 `structuredContent.args` 都是数组。
从 0.13.2 起，省略 `args` 或传 `[]` 均回显 `[]`（此前为 `false`），请按数组长度判断。`[""]` 含一个参数。
若在此前查询安装信息时已失败，
工具错误可以不含这些字段。

## 阅读 App 和项目摘要

查询本地帮助时沿用已安装的版本和范围。`version` 选择器须包含打包修订号 `-rN`，
其开头的一个小写 `v` 会被当作标签前缀去掉。要选择版本 ID 为 `v1.2.3-r1` 的安装，
传入标签 `vv1.2.3-r1`。传入 `v1.2.3-r1` 会选择 `1.2.3-r1`。大写 `V` 保留。
判断已安装 App 的来源提交时，
先核对 `trust.origin_kind` 和 `trust.source_commit_verified`。
`resolve.index` 中的公开条目可能与私有 App 同名。仅查询 Index 无法验证本地文件。

App 预览读取已安装项目的 `[package].main`。若安装快照或来源匹配的 Index
记录给出的入口与本地声明冲突，预览会停止。资源
`taffish://project/current/src/main.taf` 始终指向该字面路径。
使用 `taffish_inspect_project` 时，先确认 `project.ok` 为真，再把 `paths.main_file`
作为声明入口。项目检查失败时请直接查阅 `taffish.toml`，此时回退路径仅供探查。
即使 `ok` 为真，也要检查用法摘要的 `main_analysis.status`。仅 `complete`
表示静态分析成功。若为 `unavailable` 或 `error`，应查看 `message`，
并将参数和 Flow 细节视为未知。

普通编译预览按 CLI 的方式解析 `*CPUS*`。隔离编译使用计划生效的 `cpus` 限额，默认值为 1。
容器块的 `backend_kinds` 列出标签中的候选，通用 `container` 保留后端选择。
仅显式指定单个后端时，`backend` 才给出名称。这些字段不能证明运行环境可用。

## 查看 Flow 子步骤

用 `taffish_get_help` 的 `topic=flow` 和 `section=Quick start` 读取短例。
静态阅读用 `taffish_summarize_source` 或 `taffish_summarize_file`。用 `validate`
检查能否编译，用 `compile` 核对生成的 shell。校验失败时可能出现 `isError=false`
且 `structuredContent.ok` 为假值，要同时检查两项。查看原生消息和可用的
`error.line`、`error.column`、`error.hint`。文本预览可能比结构化诊断简短。
这些操作都不运行脚本。

步骤的 `streams` 描述局部的标准输入、输出和错误去向。先连接管道，再依次处理
重定向。去向可以是继承通道（`channel`）、管道或文件（`path` 和 `effect`，后者为
`read`、`truncate` 或 `append`）。字段缺失或为 null 时无法确认。仍须查看
`redirects` 中更早的打开和截断风险。单个管道端点不能证明数据抵达另一步骤。

字面重定向路径按 TAF 解码方括号转义后的文件名显示。跨行管道和 heredoc 正文中的
内联调用仍可列出，标为 `shell=partial`、`streams=null`。这时要查看编译生成的
Shell，才能判断输入来源或文件截断风险。

`taffish_summarize_source` 和 `taffish_summarize_file` 按源码顺序在 `flow.steps`
中列出静态 `<taffish>` 块内的步骤。App 和项目用法摘要在能读取主文件时也提供此视图。
`taf_calls` 按源码行汇总。先查看 `flow.issues` 中的解析缺口。内联编译发生在外层正文
运行前，编号只定位源码中的调用位置，不能预测实际分支或执行次序。

- `arguments` 记录词的来源和引用方式。参数、参数块和透传 argv 仍可能展开。
  `redirects` 按顺序区分读取、截断、追加和复制文件描述符。`before`、`after` 和
  `control` 给出局部上下文。仅在相邻的简单内联调用间且相关描述符仍连通时标记
  `pipe_to` 和 `pipe_from`。缺少连线表示未能证实关联。`shell=partial` 时须保留不确定性。
- 再次查询源码或文件摘要时传入从 1 开始的 `step`，按需加 `scope`、精确 `entry` 和
  `scenario`。先读 `flow.child.status`，再决定能否使用 `help_query`。
  在 `classic` 下可按范围传入 `userHome` 或 `systemHome`，只影响这次查询。
  `taffish_get_app_interface` 使用服务进程的目录，跟进 `help_query` 时须连接配置了同一目录的服务。
  本地别名只代表
  当前选定安装范围。入口有歧义时从 `candidates` 选择。`inputs` 列出子入口声明的全部字段。
  查看各字段的 `source` 和 `words`，了解已识别参数前缀中的观察结果。
  `unresolved_from` 从第 0 个参数起计。仍须核实类型、必填组合、默认值和能否覆盖。
- 查声明的参数槽时，向 `taffish_get_app_interface` 传入**父级**摘要、入口、用法和 `slot`。
  仅仓库、App、命令、完整包装版本、入口和 `provided` 引用都相符时，
  `slotResolution.helpResolved` 才为真。可用 `helpQuery` 查子帮助。继续查下一层槽时，
  客户端须传回上一跳的 `trail`，并指定子用法和槽。遇到循环、深度限制或证据缺失时停止。
- `assessment.callScope=parent-only` 仅涵盖父级。用 App 计划的 `context.slot` 询问转交时，
  当前规划器返回 `fullCall=false`，不给出完整调用。查槽不会转交参数。只有 class 的 File
  或 Directory 仍须映射资源。另查写入效果和输入冲突，注意工作目录的写入风险。

## 受控执行

`taffish_plan_invocation` 可通过 `resources` 对象收紧受信[资源限额](../../dev/zh-CN/taffish-mcp/usage.md#设定资源预算)。未启用运行的连接按默认上限做隔离预览。拒绝无效的键、类型和值。隔离编译使用生效的 CPU 数。审批快照绑定已核实的镜像、限额、输入摘要和程序。普通编译保留已有 CPU 探测方式。

在同一条已配置的 `execute` 连接上，只使用符合条件的计划所返回的标识。最近 16 份计划自签发起有效十分钟（`expires` 为 Unix 秒）。重启、被挤出或过期后计划失效。等待审阅不会延长有效期。

1. `taffish_get_plan_summary` 接受 `planId`，返回冻结摘要，包括 `planDigest`、`policy`、参数和声明的输出。对于 `help-v1` App，`entry` 记录实际选定的入口 ID。场景使用默认入口时记录 `#main`。读取不刷新计划。
2. `taffish_request_run_review` 接受 `planId` 和 `requestKey`，登记待审请求或返回既有回执。此操作永不启动任务。用户必须独立审阅和批准该计划，客户端不得代批。
3. `executionStatus=awaiting_approval` 时，`approvalStatus` 区分 `pending` 和 `approved`。`taffish_start_approved_run` 接受同一对标识，要求已有送审记录，启动前复核批准和内容。兼容入口 `taffish_run_plan` 首次送审，获批后再次调用可启动。三个入口共享运行记录，每份计划最多启动一次。
4. 断开连接后先以 `runId` 或 `requestKey` 之一调用 `taffish_get_run_result`。分别核对 `executionStatus`、`exitCode` 和 `artifactStatus`。新回执保留 `resources` 和镜像 ID。结果未知时禁止自动重跑。运行中记录超过时限再加 60 秒后标为未知，旧记录沿用 120 秒判断。

内置执行器只支持受限 OCI 工作区，具体限制见
[镜像要求和执行限制](../../dev/zh-CN/taffish-mcp/usage.md#仅在需要时启用本地执行)。

## 结构化结果

规范性：返回结构化数据的成功操作应包含足够字段，让 AI 客户端不需要解析自然语言也能继续工作。

规范性：预期内业务失败应尽量使用以下形状：

```json
{
  "ok": false,
  "error": {
    "kind": "error-kind",
    "message": "human-readable message"
  }
}
```

`kind` 应足够稳定，方便客户端分支处理；`message` 用于人类解释和调试。

成功的 compile 操作应该包含 `ok: true`、必要时包含生成的 `shell`，以及 byte count 或 validation metadata 等摘要字段。

`bytes` 统计工具所用文本在 JSON 转义前的 UTF-8 字节数。源码和文件编译工具接受的源码
文本上限为 1 MiB。

`taffish_compile_source` 和 `taffish_compile_file` 默认返回 `shell` 和 `summary`。
传入 `limit`（1–8192 个字符，分页时默认 2048）或 `offset`（预览内从 0 起的字符偏移）
则改为分页。成功页包含 `ok`、`offset`、`total`、`nextOffset`、`bytes`、
`shellSha256` 和 `shellPart`，文件编译还包含 `path`。每次查询都会重新编译，保持源码和参数不变，
把 `nextOffset` 作为 `offset`，带上返回的 `shellSha256` 续读，直到 `nextOffset`
为 null。若生成的 shell 改变，丢弃已有片段并重新查询。按顺序拼接后核对全文的
UTF-8 字节数和摘要。禁止执行片段。

App 和项目的检查及用法摘要工具均支持 `helpMaxBytes`。只有 `taffish_inspect_project`
还支持 `releaseMaxBytes`。省略限额时默认使用 262144 字节。显式限额必须是非负 JSON
整数。无效值（包括数字字符串）会返回指明字段名的 `business-error`，即使文件缺失或
已选择省略正文也要校验。

正文可用时，`bytes` 表示完整文本大小，返回的前缀只保留限额内的完整字符。
例如 `中文` 占六字节，限额为四字节时仅返回 `中`。限额为零时返回空文本，
仅当原文非空时标记为已截断。若要同时省略正文和字节数，将 `includeHelp` 或
`includeRelease` 设为 `false`。

分页续读时使用对应查询返回的 `nextOffset`，不要用 `bytes` 计算偏移量。

## 编译安全

规范性：source、file、project 和 app invocation compile tool 可以返回 shell code，但必须不执行它。

app invocation compile 应使用和正常 TAFFISH 编译相同的底层参数绑定逻辑校验参数。它是面向 AI 客户端的安全预览路径，不是运行时。

容器后端可用性可以被探测并放入 compiler context，但 MCP compile 操作不能拉取镜像或启动容器。

生成的 `<taffish>` block 仅在该 shell 后续被执行时才编译内联子步骤；返回 shell 或
构建 wrapper 不会启动这些子命令。完整源码注释行不会产生子命令编译步骤，见
[参数替换、转发与展示](argument-passing.md)。

对于接收 `containerBackend` 的工具，有效强制 backend 的优先级是：

1. 显式 `containerBackend` tool 参数。
2. MCP server 进程环境中的 `TAFFISH_CONTAINER_BACKEND=apptainer|podman|docker`。
3. 不强制 backend。

强制后端适用于本次编译中候选含 `container` 的标签，包括 `<docker/container:...>`。
该后端不可用时编译失败。仅列出具体后端的标签（如 `<docker/podman:...>`）保留声明顺序。
编译预览不会执行 shell，也不会为以后单独编译的子步骤设置后端。`taf run --backend`
对自动内联 Flow 步骤的影响见[后端选择](runtime-container-spec.md#后端选择)。

## Smoke 和 Trust 元数据

规范性：app 和 project 的 inspection/summary tool 应在可用时暴露 smoke/trust
元数据。

对于容器化项目，`taf check` 会验证 smoke 元数据，并拒绝默认 TODO 占位。MCP
可以报告这个验证结果，但必须不执行 smoke command、不拉取镜像，也不启动容器来
验证 smoke。

对于 index 中的 app，trust 元数据可以包含 container digest、支持平台、smoke
状态和 source commit 等字段。这些字段是给 AI 推理和审计准备使用的数据，不是
MCP 自己生成的证明。

## Resources

资源向 AI 客户端提供简洁、可操作的参考材料。读取 `taffish://docs/reference`
或以 `topic: "reference"` 调用 `taffish_get_help` 可获取内置主题索引。
选择主题和可选的 `section`。参考页默认返回 3456 个字符，可用 `limit` 调整到
1–8192 个字符。将 `nextOffset` 作为 `offset` 离线续读同一内容。
字符上限不含 JSON 转义和传输开销。

推荐 resources：

1. Tool overview。
2. Compiler usage model。
3. Hub/install usage model。
4. Project inspection model。
5. 存在 project root 时的当前项目文件。

Resources 不应复制整个代码库，也不应成为诱导不安全操作的隐藏 prompt。

## Prompts

Prompts 编码 AI 客户端的推荐工作流，应引导模型先安全检查，再决定动作。

示例：

1. 修改或构建项目前先 inspect project。
2. 编译 taf-app invocation 前先 resolve 并 inspect taf-app。
3. 展示生成 shell 前先 validate source。

提示必须保留独立批准环节，并排除发布和修改镜像。

## 兼容性

MCP 接口兼容性独立于 TAFFISH CLI 兼容性。某个变化可能对 CLI 兼容，但如果改变了 tool 名称、必需参数、结果形状或 resource URI，就可能破坏 MCP。

修改 MCP 接口前应检查：

1. 旧 tool 名称是否保留。
2. 旧必需参数是否仍被接受。
3. 成功和失败结果是否仍能被结构化读取。
4. resources 和 prompts 是否仍然简洁，并符合安全边界。

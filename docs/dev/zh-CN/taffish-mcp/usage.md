# 用 AI 查询、编写和运行 TAFFISH

## 直接使用随包 Skill

[Reproducible Bioinformatics Skill](../../../../skills/reproducible-bioinformatics/SKILL.md) 可帮助兼容的 AI 助手选择工具、比对结果并[整理复现所需的交接材料](../../../../skills/reproducible-bioinformatics/assets/handoff.md)。助手能访问该 Skill 后，查阅公开资料或分析你提供的记录都无需在本机安装 TAFFISH 或注册 MCP。

- **查公开资料。** “只查 Hub。FastQC 0.12.1-r1 怎么指定输出目录？请附上该版本的资料来源。”
- **查本机安装。** “请分别查看我的个人安装和系统共享安装，告诉我哪里装了这个版本，不要运行 FastQC。”

**找到 Skill。** 在 TAFFISH 数据目录下查找 `share/skills/reproducible-bioinformatics/SKILL.md`。个人安装的默认数据目录为 `~/.local/share/taffish`，全局安装为 `/opt/taffish`。标准安装会创建[个人或共享链接](../../../../install/README-CN.md#agent-skill)。在助手所在的机器上刷新 Skill 列表或重启客户端，核对客户端实际加载的副本。安装器保留客户端原有的 MCP 配置。

要单独使用 Skill，请按客户端的导入方式加载[完整的 `reproducible-bioinformatics` 目录](../../../../skills/reproducible-bioinformatics/)，保留 `SKILL.md` 及其配套脚本和参考资料。TAFFISH 安装器不会更新独立副本。

**核对本机记录。** 经授权，助手可以通过已有的 MCP 连接或[本机 CLI](../../../../skills/reproducible-bioinformatics/references/local.md#shared-installations) 查询。获准使用 Shell 时，也可以通过 [`scripts/mcp.sh`](../../../../skills/reproducible-bioinformatics/scripts/mcp.sh) 启动 `taffish-mcp`，经 stdio 通信，无需注册。脚本不接收命令行参数，原样转发消息。

**逐条核对连接。** Skill 启动脚本从自身环境读取 `TAFFISH_MCP_MODE`。客户端另行注册的服务可能使用其他模式。默认使用 `classic`，允许管理写入，关闭执行功能。助手可以在这条连接上只做查询。修改前须获得授权，不得擅自切换模式或代用户批准计划。

通过 `taffish_get_version` 和 `tools/list` [核对服务](../../../../skills/reproducible-bioinformatics/references/mcp.md#check-the-connection)。可复用客户端在当前连接上取得的结果，重连或回退版本后需重新核对。如果要求**连接本身为只读模式**，需确认 `mode=readonly`、`execution_enabled=false`，且工具列表与该模式相符。0.12.0 等旧服务可能不报告模式，仍列出管理工具。无法确认所需模式时，请停用该连接。

启动脚本优先使用 `TAFFISH_MCP_BIN` 指定的可信绝对路径，其次读取 `<TAFFISH_HOME>/share/skills/.taffish-local` 中的安装路径。独立副本会搜索 `PATH` 中的绝对目录。指定路径或绑定无效时，先修复再重试。

系统安装的服务仍以调用者身份运行。查询 App 时默认为个人范围 `scope: "user"`。共享 App 需另用 `scope: "system"` 查询。仅凭 Hub 上的版本信息无法确认本机是否已安装。

## 先以只读模式连接

若要求 Skill 建立只读连接，请在启动脚本的环境中设置 `TAFFISH_MCP_MODE=readonly`。下例单独配置客户端的原生 MCP 连接。

在支持本地 stdio 的 MCP 客户端中，把启动程序设为已安装的 `taffish-mcp` 的绝对路径，参数留空，工作目录选本次项目。配置项名称以客户端为准。例如使用 `mcpServers` 的客户端可以这样配置，替换示例路径后重连。

```json
{
  "mcpServers": {
    "taffish": {
      "command": "/absolute/path/to/taffish-mcp",
      "args": [],
      "env": {"TAFFISH_MCP_MODE": "readonly"}
    }
  }
}
```

先在这条连接上用 `taffish_get_version` 和 `tools/list` [确认只读模式](../../../../skills/reproducible-bioinformatics/references/mcp.md#check-the-connection)，再调用 `taffish_check_environment` 和 `taffish_get_config_paths` 核对后端与安装范围。请勿把密钥或密码写进参数。只读模式仍能读取本地资料，须在合适的系统账户下使用。首次安装、本体升级和运行时条款见[安装说明](../../../../install/README-CN.md)。

| 模式 | 能做什么 |
| --- | --- |
| `readonly` | 检查、查资料、编译和预览。禁用管理写入和运行。 |
| `classic`（不设置时的默认值） | 另可创建和构建项目、更新索引、按既有授权管理安装。安装、卸载默认预演。不开运行。 |
| `execute` | 禁用上述管理写入。配置内置执行器后可送审和查询回执。只为受支持的计划提供执行。 |

模式由启动环境决定。无法识别的值按只读处理。切回 `readonly` 并重连即可关闭运行。工作目录由 MCP 进程启动时确定，普通文件读取工具仍沿用自己的权限边界。

## 在同一对话准备和运行

已获准在本机工作时，可先用 `taffish_plan_install` 和 `taffish_plan_uninstall` 预演单个或多个目标。这两个工具在所有模式下都可用，不接收 `dryRun`。单个 App 用 `target`，列表用 `targets`，二者只能选一个。仅在锁定单个目标的版本时传 `version`，其余情况省略。要分别锁定多个 App 的版本，请逐个预演。目标和版本不能留空或只填空白。布尔选项用 JSON 布尔值，例如 `"force": false`。需要写入时，核对范围、实际选中的版本和[安装影响](../../../standards/zh-CN/mcp-interface-spec.md#安装与卸载预演)，再由已获授权的 `classic` 连接处理。纯查询任务只需一条连接。

支持多服务的客户端可为同一工作目录配置两条独立连接。以下是使用 `mcpServers` 格式的示例。先阅读[运行条件](#仅在需要时启用本地执行)，替换所有路径和镜像 ID，并在宿主侧隔离权限。两个服务名本身不能保护审批目录。若助手或管理连接能改写审批记录、受信程序或策略，请勿启用运行连接。要求只读时仅接入 `readonly`。

```json
{
  "mcpServers": {
    "taffish_manage": {
      "command": "/absolute/trusted/taffish-mcp",
      "env": {"TAFFISH_MCP_MODE": "classic"}
    },
    "taffish_run": {
      "command": "/absolute/trusted/taffish-mcp",
      "env": {
        "TAFFISH_MCP_MODE": "execute",
        "TAFFISH_MCP_RUNNER": "/absolute/trusted/taffish-mcp",
        "TAFFISH_MCP_STATE": "/absolute/private/taffish-review",
        "TAFFISH_MCP_ENGINE": "/absolute/path/to/docker",
        "TAFFISH_MCP_IMAGE": "REPLACE_WITH_64_HEX_IMAGE_ID"
      }
    }
  }
}
```

1. 分别调用 `taffish_get_version` 和 `tools/list`。用服务名和工具名一起路由。核对 `connection` 中的工作区、安装范围和实际目录。安装后或两边证据不一致时，在运行连接上重新定位、核对精确版本并查询接口。游标和计划标识只用于签发它们的进程。
2. 在 `taffish_run` 上调用 `taffish_check_execution`，查看 `status` 和 `issues`。按每项的 `next` 处理缺失条件。`checked` 只表明已完成基础检查，`needs_plan` 表示需结合具体声明核对镜像。两者都要继续检查计划。
3. 向同一运行连接提交计划、申请审阅并查回执。只支持单服务时沿用单连接配置。缺少管理或执行能力时说明限制，切换后重新核对身份并重新规划。不要借其他入口绕过拒绝。

## 在较小的上下文窗口中查找 App

使用[精简分页](../../../standards/zh-CN/mcp-interface-spec.md#检索本地-index)缩小选择范围。只有在对应工具的输入声明中列出时，才传 `compact: true` 或 `pageBytes` 等可选字段。旧服务可用已有的筛选和帮助功能。如果回复仍被截断，缩小查询范围或经授权改用 CLI，并说明还缺哪些信息。

- 按关键词查找时用 `taffish_search_apps`，未命中时换一个关键词。需要清单时用 `taffish_list_apps`。确认目标后即可停止翻页。
- 用 `taffish_get_app_info` 比较实际选中的 `version_id` 和 Index 推荐的 `latest`。要核对关键词原值，查看 `meta.keywords`，缺失时查完整结果的 `record.meta.keywords`。另用 `taffish_locate_app` 核实本机安装。
- 用 `taffish_get_app_interface` 查找已装版本的入口和参数。从 `app.version` 读取安装版本 ID，从 `revision` 读取描述修订号。若缺少身份字段，或要核对约束和风险，请取回完整详情。如果回复被截断且工具支持 `pageBytes`，减小该值后从头查询，例如设为 2048。按需阅读 Skill 里对应的参考页。

## 三种用法

1. **已安装 App**。可以问“只查我安装的这个版本，说明这个用法需要什么输入、会输出到哪里，先不运行”。根据任务选择工具。

   | 任务 | 工具与输入 |
   | --- | --- |
   | 查询选项、默认值和限制 | 调用 `taffish_get_app_interface`，传入 `target`，核对 `scope` 和含 `-rN` 的完整版本。后续查询保留 `target`，从返回值中选 `entry` ID，再选 `scenario` 键或 `parameter` ID。 |
   | 检查参数组合 | 调用 `taffish_plan_invocation`，传入 `kind=app`、`appRef`、`scope`、`interfaceSha256`、`entry`、`scenario` 和以输入 ID 为键的 `values`。保留 `0`、`false` 等值的 JSON 类型，省略用户未提供的参数。 |
   | 缺少 interface 时查封装帮助 | 给 `taffish_summarize_app_usage` 传入 `target`。需要匹配的本地 Index 条目。说明证据缺口，不能编造 ID、摘要或选项。 |
   | 已有确切参数，只想预览封装展开结果 | 调用 `taffish_compile_app_invocation`，传入 `target`，将[启动器处理后剩下的字符串](../../../standards/zh-CN/argument-passing.md#包装器调用)作为数组 `args`。需要能在本地 Index 解析目标，并有已安装的源码。编译只检查 TAF 绑定，底层工具是否接受这些选项仍未知。 |

   `File` 输入报 `invalid` 时，传入 `{"class":"File","path":"example.nwk"}` 这样的对象。
   `Directory` 使用 `{"class":"Directory","path":"example-dir"}`。换成实际路径后重新核对
   报错字段和适用规则。绑定就绪时仍可能是 `status=preview_only`，先看 `restriction`
   和 `executionEligible`，再判断能否申请执行。

   后续查询、翻页和 App 规划都传回 `interfaceSha256`，支持时一并传回同一次本地
   `taffish_get_app_interface` 查询返回的 `provenanceSha256`。第二项可选摘要固定来源和审核依据。
   任一摘要变化时重新查询和规划，执行前重新送审。

   查询已安装的 interface 无需可写的临时目录。`not-installed` 只针对本次查询的版本和安装范围。
   若返回 `inspection-failed`，请保留单独查到的启动器信息，
   核对安装范围、读取权限及宿主是否允许启动本地检查进程。
   先排除检查失败的原因，再判断是否需要安装或修复 App。

   定位安装、查询 interface 和用法摘要、预览封装时，沿用同一 `scope` 和版本。
   优先将 `taffish_locate_app` 返回的 `artifact_name` 作为 `target` 并省略 `version`。
   使用包名时，`version` 需包含打包修订号。版本 ID 为 `v1.2.3-r1` 时，传入
   [完整标签](../../../standards/zh-CN/mcp-interface-spec.md#阅读-app-和项目摘要)
   `vv1.2.3-r1`。核对返回的 `version_id` 或 `app.version` 后再继续。

   引用安装来源提交前先核对 `trust.source_commit_verified`。若 `main_analysis.status`
   不是 `complete`，先看原因。此时即使参数列表为空，也不能推断没有必填输入。

   描述较长时，按[分页与分片规则](../../../standards/zh-CN/mcp-interface-spec.md#已安装的-interface-和调用计划)继续查询，
   直到 `nextCursor` 为 `null`。如果一页分多片返回，先按顺序拼接该页的所有分片，
   用拼接后的 UTF-8 字节核对 `frameSha256`，再解析这一页。

   仅在用户选用后填入示例值。不能直接用空格拼接 `argv` 生成 shell 命令。保留原有检查失败的结论，编译成功不能授予执行权限，也不能证明已经运行。

2. **一次性脚本**。用 `taffish_get_help` 直接查 `language` 的语法、`arguments` 的必填位置参数（如 `::$1::`）或 `flow` 的内联管道。需要章节名时查 `reference`。[预览草稿](#只读检查-flow)。用户需要保存时，再由获准的编辑器写入 `.taf`。复查文件，使用 `kind=file` 和 `path` 预览。下面的示例假定工作目录已有 `demo.taf` 和 `demo reads.txt`。未声明的输出不会带回。
3. **可共享 Flow**。经授权后，用 `classic` 模式的 `taffish_create_project`（`kind=flow`）或 `taf new NAME --flow` 创建项目。通过宿主编辑器修改源文件，将 `startDir` 设为项目目录，调用 `taffish_check_project`。调用 `taffish_build_project` 前，确认用户允许写入命令封装、源码快照和 `taffish.toml`。同步依赖可能移除 `[dependencies]` 中的过期条目和注释。构建后重新检查，固定依赖，补齐帮助和 interface。需要运行时使用独立的 `execute` 连接，以 `kind=project` 和 `startDir` 规划已保存的项目。含嵌套 App 的流程目前只支持原有检查和编译，仍须另做复现验收。

```text
<taffish>
cat 'demo reads.txt' > summary.txt
```

```json
{"kind":"file","path":"demo.taf","inputs":["demo reads.txt"],"outputs":["summary.txt"]}
```

文件和项目的 `args` 是字符串数组。`stdin` 可指定一个已列入 `inputs` 的文件，省略时为 EOF。不会读取协议输入。

## 缺少 App 描述时

先核对已安装的完整版本 ID（含 `-rN`）和范围。若查询返回 `inspection-failed`，检查访问权限后重试。经授权在原安装范围内刷新索引。安装健康时，预演索引推荐的资料更新。仅在 App 本体也需要修复时预演修复。

下表的 `SELECTOR` 按[版本选择规则](../../../standards/zh-CN/hub-index-spec.md#version-id)填写。若 App 精简信息中的 `version_id` 与已安装版本一致，可直接使用其 `selector`。例如，选择 `v0.1.0-r1` 时填写 `vv0.1.0-r1`，选择 `-2.4-r12` 时填写 `v-2.4-r12`。更新描述时也可将 `APP SELECTOR` 换成精确的启动器名（如 `taf-demo-vv0.1.0-r1`）。批准变更前先核对预览中的 `version_id`。

| 安装范围 | 刷新索引 | 预演资料更新 | 预演修复 |
| --- | --- | --- | --- |
| 用户级 | `taf update` | `taf upgrade --interfaces APP SELECTOR --dry-run --json` | `taf install APP SELECTOR --repair --dry-run` |
| 系统级 | `taf update --system` | `taf upgrade --interfaces APP SELECTOR --system --dry-run --json` | `taf install --system APP SELECTOR --repair --dry-run` |

确认并获准后，更新资料时将 `--dry-run` 换成 `--yes`，修复时去掉 `--dry-run`。两种操作都可能按需获取该版本的单件 ZIP。

`classic` 模式的 `taffish_update_index` 默认只更新索引。传入 `syncInterfaceCatalog: true` 可同时缓存 v2 小清单。单独检查 `interface_catalog.status`。单独更新说明、修复和发布仍由 CLI 负责。

## 只读检查 Flow

**预览草稿。** 用 `taffish_get_help` 查询 `topic=flow`、`section=Quick start` 获取简短的 Flow 示例。要检查带空格的必填路径，可以把下面的参数交给 `taffish_compile_source`。

```json
{"source":"<shell>\ncat \"::$1::\"\n","args":["demo reads.txt"]}
```

未连接 MCP 时，获准使用本机 Shell 的助手可以用 CLI 预览同一份草稿。

```sh
taffish -- 'demo reads.txt' <<'TAF'
<shell>
cat "::$1::"
TAF
```

检查生成的 Shell 里是否有 `cat "demo reads.txt"`。两种预览都不会运行该命令。若有内联调用，对照用户要求核实 `summary.flow.steps` 和生成的 Shell 中的版本、参数与重定向。普通文本可能被编译器直接保留。用户要草稿时，交付已核对的 TAF 源码。

**修复预览错误。** 同时核对 MCP 的 `isError` 和 `structuredContent.ok`。即使 `isError=false`，校验也可能失败。阅读报错、可用的位置信息和 `error.hint`。上例若传入 `args: []`，会报缺少 `$1`。保留 `::$1::`，将路径作为一个字符串放进 `args`，不要加命令名或额外引号。修正后再预览。若同样的错误再次出现，说明还未解决的原因。

预览较长时，先确认 `taffish_compile_source` 或 `taffish_compile_file` 支持 [Shell 分页](../../../standards/zh-CN/mcp-interface-spec.md#结构化结果)。从 `limit: 1024` 开始，用返回的 `nextOffset` 作为 `offset`，连同 `shellSha256` 续读。拼接并核验完整预览，禁止运行片段。

**阅读 Flow。** 可以问“哪一步从管道读数据，哪个文件可能被截断，父流程已经传了哪些参数？”
草稿用 `taffish_summarize_source`，已保存的 `.taf` 则把路径交给 `taffish_summarize_file`。
检查 `flow.steps` 和各步的 `streams`。遇到 `shell=partial` 或 `streams=null` 时，核对源码和编译后的 Shell 再判断数据去向。带上 `step=1` 查第一个
内联调用。先核对本地版本。若在 `classic` 下指定了 `userHome` 或 `systemHome`，
请在使用同一目录的服务上把 `flow.child.help_query` 交给 `taffish_get_app_interface`。
查声明的槽时，原样提交 `helpQuery`，保留 `trail` 用于下一层槽查询。
按顺序检查重定向。在 `a | b < file` 中，`b` 的标准输入
来自文件。看到管道符不能证明数据实际传过。另查已声明的
`slot`。父级预览无法证明子参数能否覆盖或转交。详见[子步骤返回字段](../../../standards/zh-CN/mcp-interface-spec.md#查看-flow-子步骤)。

## 仅在需要时启用本地执行

执行器已内置于 `taffish-mcp`。`TAFFISH_MCP_RUNNER` 必须指向启动 MCP 服务的同一个可执行文件，使用绝对路径。无需额外脚本、Python 或 Lisp 环境。需准备本机 Docker 或 Linux Podman 和已核对的本地镜像。仅适用于可信的本机单用户环境。若 AI 同时拥有同一账户下的任意命令、终端或状态目录写入权限，就无法保证审批独立，请保持只读或用系统权限隔离。

`TAFFISH_MCP_RUNNER` 路径末尾的文件名必须是 `taffish-mcp` 或以 `taffish-mcp-` 开头。填写符号链接时也要检查链接名。路径必须指向服务程序本身，内容相同的另一份副本也无法通过检查。

`TAFFISH_MCP_ENGINE` 应填写绝对路径，文件名须为 `docker`。Linux 上也可以是 `podman`。即使 `execution_enabled` 为 `true`，仍须通过 `taffish_check_execution` 确认引擎是否就绪。

确认程序可执行（用 `test -x "$TAFFISH_MCP_RUNNER"` 检查）。确认默认引擎连接的是本机，Docker 须使用本地 Unix 套接字。MCP 进程环境中的 `DOCKER_HOST`、`DOCKER_CONTEXT`、`CONTAINER_HOST` 和 `CONTAINER_CONNECTION` 必须未设置或为空，即使它们指向本机。

先在工作区以外新建仅本人可访问的状态目录。将以下变量配置到客户端启动环境。路径为示意，状态目录须用真实绝对路径，镜像使用本机检查得到的完整镜像 ID。选择一个有 `/bin/sh`、`ln`、`wc`、`cat` 的本地镜像。镜像、引擎和 PATH 由维护者控制，不能由项目提供。

执行器检查本机镜像的 `Config`，拒绝隐式卷。显式声明的镜像须解析到获准的完整 ID，且 `Config.Entrypoint` 为空或未设置。可设置单一 `TAFFISH_MCP_IMAGE`，或用 `TAFFISH_MCP_IMAGES` 列出 1–64 个以英文逗号分隔、不重复的完整小写十六进制 ID（可带 `sha256:` 前缀）。两者互斥。没有声明镜像时必须使用单一固定 ID。每份计划只用一个镜像，以 `/bin/sh` 启动。标签指向改变后须重新规划，即使新 ID 也在名单里。

```sh
export TAFFISH_MCP_MODE=execute
export TAFFISH_MCP_RUNNER=/absolute/trusted/taffish-mcp
export TAFFISH_MCP_STATE=/absolute/private/taffish-review
export TAFFISH_MCP_ENGINE=/absolute/path/to/docker
export TAFFISH_MCP_IMAGE=REPLACE_WITH_64_HEX_IMAGE_ID
mkdir -m 700 "$TAFFISH_MCP_STATE"
```

通过 App 接口送审需要 `help-v1` 且入口为 `dispatch=program`。`host` 和 `flow` 入口仅供预览。默认只允许来源提交确定、声明单一匹配镜像的已安装工具送审。自编文件（包括上面的 `demo.taf`）、本地项目（`kind=project`）、已安装 Flow 包中的合格程序入口，以及无来源提交或无镜像声明的 App 还需在启动时设置 `TAFFISH_MCP_ALLOW_CODE=1`。这个开关不解除入口、绑定或审批限制。计划受限时先读 `restriction` 或 `diagnostics`，不要改用宿主 shell 绕过。

1. 在运行连接上用 `taffish_plan_invocation` 规划。确认 `executionEligible=true` 后，用 `planId` 调用 `taffish_get_plan_summary`，核对版本、参数、输入摘要、输出、镜像、有效资源和截止时间。只把原样的 `planId` 和 `requestKey` 传给 `taffish_request_run_review`。重复送审不会启动任务。保持连接，服务仅保留最近 16 份计划，每份从签发起有效十分钟。
2. **由用户本人**在同一工作目录的独立终端设置同一 `TAFFISH_MCP_STATE` 和 `TAFFISH_MCP_RUNNER`，核对 ID 后运行以下命令。检查完整程序、输入摘要、镜像、输出和权限，确认无误才按提示键入摘要前缀。拒绝时输入其他内容并回车。禁止将此步骤交给模型或放进自动化。

```sh
"$TAFFISH_MCP_RUNNER" approve REPLACE_WITH_PLAN_ID
```

3. 在原连接用 `requestKey` 调用 `taffish_get_run_result`。若 `executionStatus=awaiting_approval`，查看 `approvalStatus`。值为 `pending` 时请等待。值为 `approved` 时，把同一对标识传给 `taffish_start_approved_run`。同一计划最多启动一次。旧客户端可沿用 `taffish_run_plan`，首次送审，获批后再次调用可启动。输入、源码或策略变化时重新规划。按 `runId` 或 `requestKey` 查回执。切勿用旧的启动工具轮询。执行中保持连接，断开时服务会尝试取消，重连先查回执。`unknown` 时核实容器和进程已停止再由维护者处理状态，禁止自动重跑。
4. 分别核对 `executionStatus`、`exitCode`、`artifactStatus`。`resultDirectory` 中的 `.stdout` 与显式输出有长度和 SHA-256，`stderrPath` 指向诊断文件。退出零仍可能缺文件。空文件可以是有效结果。产物收集仅验证已声明的文件，不判断结果的业务正确性。状态目录留有源码、参数、日志和结果。

**保留最近一次运行的回执。** 即使任务已经完成，下次启动仍要核对 `active.json` 指向的回执。单独删除它所在的任务目录可能导致后续任务无法启动。需要更换状态目录时，先确认没有等待审批、运行中或状态未知的任务。停止使用该目录的所有服务，将整个目录归档，再启用新的私有目录。归档也应仅本人可访问。

每个状态目录同时运行一项。独立的 `/work` 仅支持单镜像或简单 shell 片段，禁用网络、镜像拉取和宿主项目或家目录挂载。输入副本只读。输入和输出文件名限 1–128 个字符，忽略大小写后也不能重复。首字符为 ASCII 字母、数字或下划线，后续还允许空格、点、加号和连字符。输入须为硬链接数为 1 的普通文件，不接受符号链接。目录树、任意挂载、嵌套容器、动态多文件收集和 Apptainer 执行仍不支持。CLI 原有语义不变。

### 设定资源预算

受信启动环境可用 `TAFFISH_MCP_LIMITS` 指定 JSON 对象，例如 `{"cpus":4,"memoryMiB":2048,"timeout":300}`。JSON 最长 1024 个字符，不得有重复键。未设置的字段沿用默认值。调用 `taffish_plan_invocation` 时可用 `resources` 收紧其中的限额，例如 `{"cpus":2}`。只有正整数有效，超限或未知字段会报错。实际可用资源还取决于本机和引擎。普通 CLI 编译不受影响。

| 字段 | 默认值 | 允许配置的范围 |
| --- | ---: | ---: |
| `cpus` | 1 | 1–16 |
| `memoryMiB` | 512 | 64–16384 |
| `pids` | 64 | 8–512 |
| `timeout` | 60 | 1–3600 |
| `scratchMiB` | 64 | 1–4096 |
| `maxFiles` | 32 | 1–256 |
| `inputMiB` | 8 | 1–64 |
| `totalInputMiB` | 32 | 1–512 |
| `outputMiB` | 8 | 1–64 |

`timeout` 以秒为单位，`scratchMiB` 限制工作目录，`maxFiles` 为输入和输出文件总数。`inputMiB` 和 `totalInputMiB` 分别限制单个输入和全部输入。`outputMiB` 包括标准输出、声明的产物、诊断和传输封装。

参见[接口契约](../../../standards/zh-CN/mcp-interface-spec.md)、[开发说明](README.md)和 TAFFISH 提供的可选 Skill [Reproducible Bioinformatics](../../../../skills/reproducible-bioinformatics/SKILL.md)。

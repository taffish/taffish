# TAFFISH Hub Index 规范

本页定义 `taffish.index/v1` 的消费侧规范。index 的生产流程可以由 taffish-hub 或其他工具实现，但输出必须满足本页契约。

## 规范状态

| 范围 | 状态 | 说明 |
| --- | --- | --- |
| `schema_version`、`packages`、`commands` | Draft v0.2 稳定 | 消费端命令已经依赖这些字段。 |
| package entry 与 version record | Draft v0.2 已运行 | 公开 Hub 的 index 生产端与本地消费端都在使用这些记录。 |
| dependencies | Draft v0.2 半稳定 | 已实现递归安装和循环检测；复杂多版本生态仍需持续验证。 |
| 多源镜像 | 当前实现 | 配置决定索引地址和 Git 来源改写。参数库站点取决于实际选中的索引地址。 |

## 文件格式

hub index 是 JSON object，顶层必须包含：

```json
{
  "schema_version": "taffish.index/v1",
  "packages": {},
  "commands": {}
}
```

`taf update` 替换当前索引前，要求内容是单份 UTF-8 JSON 文档，符合上面的 schema 和对象类型要求。任意层级的重复键都会被拒绝，包括转义解码后相同的键名。

## 顶层字段

| 字段 | 类型 | 必需 | 说明 |
| --- | --- | --- | --- |
| `schema_version` | string | 是 | 必须是 `taffish.index/v1`。 |
| `packages` | object | 是 | package name 到 package entry 的映射。 |
| `commands` | object | 是 | command name 到 command entry 的映射。 |
| `interface_catalog` | object | 否 | `manifest_url` 指定一份获准采用的参数库快照。 |

可以添加额外顶层字段，但消费端不能依赖未规范字段。

## 可选的 interface 参数库

`interface_catalog.manifest_url` 必须是符合下列格式的字符串。

```text
https://raw.githubusercontent.com/taffish/interface-catalog/<commit>/releases/<YYYY-MM-DD.N>/snapshot.json
```

`<commit>` 为 40 位小写十六进制 Git 提交号。日期必须有效，`N` 为无前导零的正整数。不接受分支、标签、其他主机、查询串或片段。索引决定采用哪份快照。线上内容依赖所选官方站点和 HTTPS 的可信性，这个字段不提供独立的清单签名。

当 `locations_version: 1` 时，按 ZIP 和 App 来源表各自 `source` 声明的提交、路径取件。两者须来自同一提交和发布目录，可以复用早期快照的文件。分片表可使用同目录的另一提交。仅未声明 `locations_version` 的旧清单按清单所在的提交和目录取件。

每条记录都要与独立来源表和 `packages[app].versions[version_id]` 核对仓库、App 名、含 `-rN` 的完整包装版本、命令和源码提交。描述修订号与包装修订号分别记录。参数库可以只覆盖部分索引版本，但任一条记录不一致都会阻止新快照启用。

库条目、已批准的审核记录与 CWL 原文均须声明 [`help-v1`](taffish-project-spec.md#app-参数描述)，描述修订号须一致。原文须通过 `ready` 检查。即便只有一项协议不受支持，整份快照也不能启用。索引更新成功的结果仍保留。旧快照须能按当前来源通过核验才可继续使用。即使检查器已更新，同一来源、同一身份、同一修订的摘要仍不得冲突。

已批准的 `review.json` 可省略顶层 `manifest_sha256`。若填写，必须精确等于冻结版 `help-v1/SHA256SUMS` 文件本身的 SHA-256，即 `ca3d5ffbc1e2a2ccdcfd03d680db16db937c0cfe334620d042154fccbd1cfa2b`。值或类型不符都会阻止整库启用。缓存和安装收据中的同名字段 `manifest_sha256` 仍指向快照清单的摘要。

## package entry

`packages` 的 key 是 package name。value 应是 object。

核心字段：

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| `name` | string | package 显示名，可与 key 一致。 |
| `latest` | string 或 null | 默认推荐的版本 ID。没有推荐版本时为 `null`。 |
| `repository_url` | string | canonical repository URL。 |
| `command` | object | package 默认 command 信息。 |
| `versions` | object | version id 到 version record 的映射。 |

`latest` 非空时必须指向 `versions` 中已有的版本。推荐版本可以低于排序最高的版本。例如，只有预发布版的包可以保留 `"latest": null`，用户仍可指定版本安装。

## command entry

`commands` 用于从命令名反查 package。

典型结构：

```json
{
  "taf-demo": {
    "package": "demo",
    "version": "0.1.0-r1"
  }
}
```

字段：

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| `package` | string | 指向 `packages` 中的 package key。 |
| `version` | string 或 null | 该命令默认选用的已有版本 ID。省略或为 `null` 时使用所属包的 `latest`。 |

## version id

version id 当前采用：

```text
<version>-r<release>
```

Index 版本键、精确依赖和 Flow 参数槽的目标都保留完整版本 ID。仅在解析用户输入的版本选择值时去掉开头的一个小写 `v`。

| 完整版本 ID | CLI 或 MCP 版本选择值 | 产物名后缀 |
| --- | --- | --- |
| `0.1.0-r1` | `0.1.0-r1` 或 `v0.1.0-r1` | `-v0.1.0-r1` |
| `v0.1.0-r1` | `vv0.1.0-r1` | `-vv0.1.0-r1` |

本地排序先按整数比较数字段，再比较预发布标识。同一数字版本的正式版高于预发布版，构建元数据不影响优先级。版本优先级相同时再比较包装修订号（`r10` 高于 `r9`）。其他格式也有确定的展示顺序，但升级或清理前必须能可靠比较。见[版本选择与安全清理](../../dev/zh-CN/taf-core/hub-system.md#版本选择与安全清理)。

## version record

version record 是具体发布版本。

核心字段：

| 字段 | 类型 | 必需 | 说明 |
| --- | --- | --- | --- |
| `name` | string | 建议 | package 名称。 |
| `kind` | string | 建议 | `tool` 或 `flow`。 |
| `version` | string | 安装必需 | package version。 |
| `release` | integer/string | 安装必需 | release 编号。 |
| `version_id` | string | 建议 | `<version>-r<release>`。 |
| `tag` | string | 可选 | Git tag；默认 `v<version-id>`。 |
| `license` | string | 建议 | license id。 |
| `repository_url` | string | 建议 | canonical repository URL。 |
| `repository_slug` | string | 可选 | 例如 `taffish/demo`。 |
| `meta` | object | 可选 | 从 `taffish.toml` 的 `[meta]` 复制的发现元数据。 |
| `upstream` | object | 可选 | 从 `taffish.toml` 的 `[upstream]` 复制的上游溯源元数据。 |
| `command` | object | 安装必需 | command 信息。 |
| `runtime` | object | 建议 | 运行时信息。 |
| `paths` | object | 建议 | 项目内路径信息。 |
| `container` | object | 可选 | 容器信息。 |
| `smoke` | object | 可选 | 声明式 smoke 检查和 index 侧 smoke 结果。 |
| `source` | object | 安装建议 | source clone/copy 信息。 |
| `dependencies` | object 或 null | 可选 | 依赖 app 信息。 |

## `meta`

`meta` 记录 `taffish.toml` 中 `[meta]` 的发现元数据，用于搜索、分类和展示。
消费端应把它视为可选字段。

推荐字段：

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| `domain` | string | 大领域，例如 `bioinformatics`。 |
| `category` | string | 更细分领域，例如 `molecular-docking`。 |
| `summary` | string | 一句话描述。 |
| `keywords` | array | 搜索关键词和别名。 |

## `upstream`

`upstream` 记录 taf-app 包装的原始软件、方法、数据库或 workflow。它不同于
TAFFISH app 自己的包装仓库。

推荐字段：

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| `name` | string | 上游软件、方法或资源名称。 |
| `type` | string | 可选来源类型，例如 `official`、`github`、`gitlab`、`archive`、`docker`、`apt`、`conda` 或 `other`。 |
| `version` | string | 当前 taf-app release 包装的上游版本。 |
| `url` | string | 上游主页、仓库或文档 URL。 |
| `homepage` | string | 与 `url` 不同时的上游主页。 |
| `repository` | string | 已知的上游源码仓库 URL 或 slug。 |
| `release_url` | string | 已知的上游发布页。 |
| `docker_image` | string | 已知的上游已有 Docker 镜像；这不是 TAFFISH 构建的镜像。 |
| `license` | string | 上游开源协议/许可证，已知时优先使用 SPDX identifier。 |
| `citation` | string | 简短 citation 文本。 |
| `doi` | string | 已知的上游方法或软件论文 DOI。 |
| `pmid` | string | 已知的上游方法或软件论文 PubMed ID。 |

Index 生成器应接受 `taffish.toml` 中的 `[upstream].repo` 作为兼容别名，并在
生成的 index record 中规范化为 `upstream.repository`。

`upstream.license` 描述上游软件或资源自己的 license；顶层 package 的
`license` 字段描述 TAFFISH wrapper 项目本身的 license。
对于学术型生信工具，`citation`、`doi` 和 `pmid` 用于保留经过确认的学术归属元数据。

index 侧 metadata override 可以为已经存在 upstream 的记录补充 `license`、
`citation`、`doi` 和 `pmid`，但不应该为原本没有 upstream 元数据的记录创建新的
upstream object。

## `command`

`command` object 至少应包含：

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| `name` | string | 安装时必需；必须是 taf command 名。 |

artifact 名称由消费端根据 command、version、release 计算：

```text
<command.name>-v<version>-r<release>
```

## `runtime`

建议字段：

| 字段 | 类型 |
| --- | --- |
| `pipe` | boolean |
| `command_mode` | boolean |

这些字段应来自 `taffish.toml` 的 `[runtime]`。

## `paths`

建议字段：

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| `main` | string | 主 TAF 文件路径。 |
| `help` | string | help 文件路径。 |
| `dockerfile` | string/null | Dockerfile 路径。 |

## `container`

建议字段：

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| `image` | string | 容器镜像。 |
| `image_tag` | string | 镜像 tag，通常等于 version id。 |
| `dockerfile` | string/null | Dockerfile 路径。 |
| `digest` | string | 可选不可变 OCI digest，例如 `sha256:...`。 |
| `platforms` | array | 可选支持平台列表，例如 `["linux/amd64"]`。 |

## `smoke`

`smoke` 记录 `taffish.toml` 中 `[smoke]` 的声明式检查，也可以记录 index 侧执行结果。

建议字段：

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| `backend` | string | smoke 推荐后端，例如 `docker`。 |
| `timeout` | integer | 每条 command 的超时时间，单位为秒。 |
| `exist` | array | 期望存在于容器 `PATH` 的可执行命令名。 |
| `test` | array | 期望以退出码 `0` 正常结束的 shell 命令。 |
| `status` | string | 可选生产端结果，例如 `passed`、`failed` 或 `skipped`。 |
| `checked_at` | string | 可选生产端 smoke 执行时间戳。 |

## `source`

安装时 source URL 解析优先级：

1. `source.local_path`
2. `source.clone_url`
3. `source.repository_url`
4. version record 顶层 `repository_url`

source ref 解析优先级：

1. `source.ref`
2. `tag`
3. `v<version-id>`

可选字段：

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| `local_path` | string | 本地源目录，主要用于开发和测试。 |
| `clone_url` | string | git clone URL。 |
| `repository_url` | string | canonical repository URL。 |
| `html_url` | string | 展示用 URL。 |
| `ref` | string | clone 的 branch/tag。 |
| `commit` | string | 记录源 commit。 |

source URL 在安装前会经过 config source rewrite。当 `commit` 存在时，
`taf install` 会在构建安装 command 前校验 resolved source 的 Git `HEAD`
commit 与该字段一致，并且源码工作区干净。官方公开 index producer 应为
release tag 记录写入 `source.commit`。

## trust metadata

对于官方公开 TAFFISH index，容器化 version record 应在 index producer 可以记录
以下信息后再被接纳：

1. source identity：repository、ref/tag 和 commit。
2. container identity：image tag、不可变 digest 和支持平台。
3. smoke result：声明式检查和 producer 侧通过状态。

消费端应把这些字段视为审计/可信元数据。它们不能替代对上游工具的科学验证，但可以让
交付路径从 index record 到源码 commit 和容器镜像都可追踪。

## `dependencies`

`dependencies` 省略或为 `null` 表示无依赖。其他情况下该对象将查询目标映射到版本选择值。

value 可以是：

1. `null`
2. `"latest"`
3. `"*"`
4. version id 字符串
5. 由上述选择值组成的非空数组，每个元素分别解析

`null`、`"latest"` 和 `"*"` 均请求目标的默认版本。安装器也接受 `""` 表示相同含义。目标没有默认版本时，应指定确切的版本 ID。

示例：

```json
{
  "dependencies": {
    "taf-fastqc": "0.12.1-r1",
    "taf-samtools": ["1.20-r1", "latest"]
  }
}
```

安装器必须检测循环依赖。

## 查询解析

`taf info/install` 的查询目标按以下顺序解析：

1. package name。
2. command name。
3. exact artifact name。

exact artifact name 形如：

```text
<command.name>-v<version>-r<release>
```

`taf info` 和普通的索引安装 `taf install` 优先使用显式指定的版本 ID，其次才使用命令或包的默认版本。精确命令名已指定版本，再传入冲突的版本 ID 会报错。

包没有默认版本时，`taf info demo` 和 `taf install demo` 都无法选版。可用 `taf info demo 0.1.0-r1` 查看已收录的指定版本，用 `taf install --dry-run demo 0.1.0-r1` 预览安装。安装后，无版本别名指向同一作用域和命令目录内该命令已安装的最高版本。要运行本次指定的版本，请使用 `taf-demo-v0.1.0-r1`。

## index 更新

`taf update` 支持：

1. 本地文件路径。
2. `file://` URL。
3. `http://` 或 `https://` URL。

CLI 先保存索引快照，再原子替换当前索引。

```text
<home>/index/current.json
<home>/index/snapshots/index-<timestamp>.json
```

可通过 `taf update --url <INDEX-URL>` 或 `TAFFISH_INDEX_URL` 指定来源。参数库取件方式由实际选中的索引来源决定。

| 索引来源 | 参数库来源 |
| --- | --- |
| 官方 GitHub | 从 GitHub 取清单、来源表和完整 ZIP。 |
| 官方 Gitee | 从清单开始全程使用 Gitee。有分片时逐片校验并重组，否则取整包。失败时不会自动切到 GitHub。 |
| 本地路径或 `file://` | 只读索引所在目录下的 `interface-catalog/<commit>/<path>`。优先取整包，整包缺失时才使用已声明的分片。 |
| 其他 HTTP(S) 地址 | 只更新索引。遇到参数库指针时给出警告，不发起额外请求。 |

索引失败时退出码为 1，保留原索引。索引更新成功时退出码为 0，即使可选参数库更新失败也一样。此时 CLI 向 stderr 发出警告，保留原库指针。缺少 `interface_catalog` 时静默跳过这一步。两套独立缓存见 [home 布局](system-home-spec.md)。

采用缓存描述前，客户端会核对当前 Index 的来源。GitHub 和 Gitee 同属官方来源，本地文件单独归类，其他网络来源不能授权采用。跨来源同步失败时保留原库和已安装副本，待选定来源同步成功后再补齐。每份 CWL 在解压前按 32 MiB 上限检查。

每个来源类别分别保留已采用清单地址的首个已验证 SHA-256，并跨快照保留每个完整发布身份、描述修订对应的 CWL 原文摘要。允许旧修订以相同原文重新出现。摘要冲突时保留当前库指针。归档丢失后可以在相同摘要约束下重新获取。

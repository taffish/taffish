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
| `interface_source` | object | 否 | 同一快照内各版共用的 Catalog v2 仓库、提交和清单。 |

可以添加额外顶层字段，但消费端不能依赖未规范字段。

## 可选的 interface 参数库

顶层 `interface_source` 固定仓库 `https://github.com/taffish/interface-catalog`、`schema_version: 2`、`profile: "help-v1"`、完整 `commit` 和 `manifest`（`path: "catalog.json"`、`bytes`、`sha256`）。清单最多 16 MiB。客户端只使用本次 Index 的唯一选择，旧 `interface_catalog` 整库指针不再用于分发。

在 `packages[app].versions[version_id].interface` 中，`revision` 独立于包装号。

- 随包来源 `source: "bundled"` 的 `path` 为 `docs/interface.cwl`，需核对 App 提交、原文长度和摘要。
- 独立来源 `source: "catalog"` 的 `path` 在 `entries/` 与 App 名之间至少要有两级分类目录，例如 `entries/bio/tools/<app>/<version-id>/rev-N/interface.zip`。仅有一级分类时，即使索引更新成功，参数库校验仍会报 `location`。顶层长度和摘要对应 ZIP。按 `members` 分别核对 `interface.cwl` 和 `review.json`。按仓库、App、完整版本、命令、App 提交和修订核对清单。同一修订不能换件。

`null` 表示本次未提供。`{"status":"unknown"}` 表示未确认，`{"status":"conflict"}` 表示冲突。旧记录缺键时仅核随包原文。缺失、不支持或损坏均不改选软件，不撤销已核实的安装代。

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

Index 版本键、精确依赖和 Flow 参数槽的目标都保留完整版本 ID。用户传入完整 ID 时，解析器将开头的一个小写 `v` 视为标签前缀并去掉。只指定上游版本时，开头的 `v` 属于版本原文。

| 完整版本 ID | CLI 或 MCP 版本选择值 | 产物名后缀 |
| --- | --- | --- |
| `0.1.0-r1` | `0.1.0-r1` 或 `v0.1.0-r1` | `-v0.1.0-r1` |
| `v0.1.0-r1` | `vv0.1.0-r1` | `-vv0.1.0-r1` |
| `-2.4-r12` | `v-2.4-r12` | `-v-2.4-r12` |

本地排序先按整数比较数字段，再比较预发布标识。同一数字版本的正式版高于预发布版，构建元数据不影响优先级。版本优先级相同时再比较包装修订号（`r10` 高于 `r9`）。其他格式也有确定的展示顺序，但升级或清理前必须能可靠比较。见[版本选择与安全清理](../../dev/zh-CN/taf-core/hub-system.md#版本选择与安全清理)。

## version record

每条版本记录对应一个具体的发行版。选择软件版本时，旧记录可以省略 `name` 和 `version_id`，也可以用十进制字符串表示 `release`。已提供的字段须与包名键和版本键一致。

| 字段 | 类型 | 必需 | 说明 |
| --- | --- | --- | --- |
| `name` | string | 建议 | package 名称。 |
| `kind` | string | 建议 | `tool` 或 `flow`。 |
| `version` | string | 安装必需 | 上游版本原文。 |
| `release` | integer/string | 安装必需 | 正整数包装号，可用整数或十进制字符串。 |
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
| `interface` | object 或 null | 可选 | [该发行版的参数描述](#可选的-interface-参数库)。 |

显式提供 `interface` 时，版本记录必须包含 `name` 和 `version_id`，分别与包名键和版本键一致。当 `interface.source = "catalog"` 时，记录中的 `repository_url`、`command.name` 和 `source.commit` 还须与清单一致。此时若提供 `release`，须用与版本 ID 中包装号一致的 JSON 正整数。例如，`0.1.0-r1` 应写 `1`。字符串 `"1"` 可以通过软件选版，但会导致参数库校验失败。

## `meta`

`meta` 记录 `taffish.toml` 中 `[meta]` 的发现元数据，用于搜索、分类和展示。
消费端应把它视为可选字段。本地 `taf search` 匹配选中记录的以下字段。
缺失或类型不符的元数据会被忽略，数组只匹配字符串元素。

推荐字段：

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| `domain` | string | 大领域，例如 `bioinformatics`。 |
| `category` | string | 更细分领域，例如 `molecular-docking`。 |
| `categories` | array | 补充分类。 |
| `description` | string | 详细描述。 |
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

使用下例前，请在所选索引中核对完整版本 ID。

```json
{
  "dependencies": {
    "taf-fastqc": "0.12.1-r1",
    "taf-samtools": ["1.23.1-r1", "latest"]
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

`taf info` 和普通索引安装 `taf install`（含 `--dry-run`）按以下规则选择发行版。

| 示例 | 选版规则 |
| --- | --- |
| `taf install gget` | 使用包的 `latest`。若传入命令名，则优先使用命令的默认版本。 |
| `taf info gget 0.30.8` | 精确匹配记录的 `version` 原文，在全部匹配项中取 `release` 数值最大的一项。若收录了 r1 和 r2，则选择 `0.30.8-r2`。 |
| `taf install gget 0.30.8-r1` | 只接受该完整版本 ID。精确产物名 `taf-gget-v0.30.8-r1` 也指向同一记录，另传冲突的 ID 会报错。 |

明确指定上游版本后，所有已收录的包装都参与选择，包括预发布。即使 `latest` 较低、指向其他上游版本或为 `null`，规则也不变。包装号按整数比较，`r10` 高于 `r2`。上游版本保留原文和大小写，包括 `18`、`1.50B` 和开头的 `v`。找不到匹配项即报错，不回退到默认版本。是否有参数说明不影响选版。

完整 ID 语法优先。例如，即使索引只有 `1-r2-r1`，输入 `1-r2` 也只会查找该完整 ID。要选中前者，请给出 `1-r2-r1` 或精确产物名。若第二个参数既是该包的上游版本，又能单独指向另一个目标，请拆成两条命令或使用精确产物名。`gget kraken2` 这样的两个无歧义目标仍可批量操作。

两个位置参数中，第二项若是 `stable-r1`、`1-v2-r1` 这样的完整 ID，即使有同名 App，也只选择第一个 App 的该版本。可单独操作同名 App，或用两个精确产物名批量操作。本地查询、修复和卸载也遵守此规则。

有的完整 ID 形似带版本的命令，例如 `taf-kit-v1-r1`。若它确实指向一个产物，CLI 会把两项作为独立目标。若第一个 App 同时也有该完整 ID，CLI 会在写入前停止。要指定 `demo` 的这个版本，可用 `demo vtaf-kit-v1-r1`。要操作两个目标，可分别执行。

上游版本简写仅适用于这两种 CLI 操作。锁定依赖或给修复、卸载、本地查询和 MCP 指定版本时，请使用完整 ID。

包没有默认版本时，`taf info demo` 和 `taf install demo` 都无法选版。可用 `taf info demo 0.1.0-r1` 查看已收录的指定版本，用 `taf install --dry-run demo 0.1.0-r1` 预览安装。安装后，无版本别名指向同一作用域和命令目录内该命令已安装的最高版本。要运行本次指定的版本，请使用 `taf-demo-v0.1.0-r1`。

## 精简查询结果

使用 `--compact` 查看精简文本。加上 `--json` 可读取下表中的字段。省略 `--compact` 时沿用原有 JSON 格式。仅需定位身份时，默认搜索 JSON 可能更短。精简视图省略仓库和镜像地址，提供简短用途与命中字段。

| 示例 | 结构 | 字段 |
| --- | --- | --- |
| `taf search gget --compact --json` | 数组，无结果时为空数组 | `name`、`command`、`kind`、`version_id`、`summary`、`matched_fields` |
| `taf info gget 0.30.8 --compact --json` | 单目标返回对象，批量返回数组 | `name`、`command`、`kind`、`version_id`、`summary`、`latest`、`selector`、`versions` |

- 搜索按包的推荐版本检索。推荐记录缺失或身份不一致时，只使用包级字段，`version_id` 为 `null`。`matched_fields` 数组列出命中的 `meta` 字段，可以为空。推荐版本的产物名支持整词匹配。查询旧产物或核对命令自己的默认版本时用 `taf info`。
- 在 `info` 中，`latest` 是包的推荐版本，`version_id` 是本次选中的 ID，`versions` 数组按版本顺序列出索引中该包的全部 ID。记录版本时原样保留 `version_id`。要再次选中同一版本，请传入 `selector`。[选择值](#version-id)会给以小写 `v` 或 `-` 开头的 ID 补前缀，避免 CLI 误读为标签或选项。形似完整产物名的 ID 也要加前缀，例如 `vtaf-kit-v1-r1`。
- 两个命令都从选中记录的 `meta.summary` 提取摘要。缺失或空白时改用 `meta.description`。摘要为单行，最多 160 个字符，截短时计入末尾的 `…`。两者都无文本时，`summary` 为 `null`。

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

使用 `taf update --url <INDEX-URL>` 或 `TAFFISH_INDEX_URL` 选择来源。GitHub 和 Gitee 分别从当前站点取得相同提交、路径的清单和按需归档。Gitee 不自动换站。显式本地路径和 `file://` 只读索引旁的 `interface-catalog/<commit>/<path>`。其他 HTTP(S) 仅授权获取 Index，不向其声明的地址发请求。

主索引失败时退出 1，保留旧索引。更新时在同一写锁下记录范围、Index 原文摘要、站点和本地镜像依据。来源不符或缺失时请重新更新。命令行默认额外核对并缓存小清单，不取归档。Lisp 和 MCP 默认只更新索引与来源。可选清单同步失败时 CLI 向 stderr 警告，主索引成功仍退出 0。可用的完整绑定允许在清单无法下载时按需取件，已知矛盾阻止相应候选。更新不遍历或改动已装 App。见 [home 布局](system-home-spec.md)。

# TAFFISH 项目规范

本页定义 taf-app 项目的目录、`taffish.toml`、构建产物和发布约定。

## 规范状态

| 范围 | 状态 | 说明 |
| --- | --- | --- |
| 项目根目录与 `taffish.toml` | Draft v0.2 稳定 | `taf` 项目命令依赖该约定定位项目。 |
| `[package]`、`[repository]`、`[command]`、`[runtime]` | Draft v0.2 稳定 | 是 `project-check/build/publish/install` 的共同基础。 |
| `[container]` | Draft v0.2 稳定 | image/tag 一致性已经由检查器保护。 |
| `[dependencies]` | Draft v0.2 半稳定 | 已实现 flow 依赖同步和递归安装；复杂多版本解析仍需持续生态验证。 |
| `[meta]`、`[upstream]` | Draft v0.2 可选 | 生态发现和上游溯源元数据。本地项目命令不强制要求。 |
| `docs/interface.cwl` | 已冻结的 `help-v1` | App 描述规范与项目规范独立管理版本。 |
| GitHub 发布流程 | 当前实现 | 当前 `taf publish` 面向 GitHub；Gitee 是镜像分发层。 |

## 项目根目录

TAFFISH 项目根目录由 `taffish.toml` 标识。项目命令会从当前目录向上查找 `taffish.toml`，找到后将其所在目录视为 project root。

典型项目结构：

```text
<project>/
  taffish.toml
  src/
    main.taf
  docs/
    help.md
    interface.cwl
  target/
  README.md
  LICENSE
  release.md
```

`docs/help.md` 是构建出的 command wrapper 提供 `-h`/`--help` 时读取的文件，因此当前规范要求它存在。

新项目只在 Git 中保留 `target/.gitkeep`，默认忽略 `target/` 下的构建产物。`taf install` 可用 App 源码构建对应版本的命令。

### App 参数描述

从 TAFFISH 0.13.0 起，`taf new` 为工具和 Flow 生成 `docs/interface.cwl`。请使用已冻结的 CWL v1.2 参数描述规范 `help-v1`。[通过检查的示例](../../../test/taf-project/interface-v1.cwl) 描述了一个虚构的计数工具。示例显式填写的 0 覆盖默认值 1，CWL 的输出数组虽然为空，工具仍向 stdout 写入结果。

如需刷新推荐，先运行 `taf update`。沿用原安装范围。系统级安装的 App 在每条命令中都要加 `--system`。
将 `VERSION-ID` 替换为已装版本的[选择值](hub-index-spec.md#version-id)，含包装号 `-rN`。有精简查询结果时，核对 `version_id` 后传入 `selector`。例如，ID 为 `v1.2.3-r2` 和 `-2.4-r12` 时，分别传入 `vv1.2.3-r2` 和 `v-2.4-r12`。

- 只更新参数描述时，用 `taf upgrade --interfaces APP VERSION-ID` 预演，加 `--yes` 执行。
- 安装本身也需要修复时，用 `taf install APP VERSION-ID --repair --dry-run` 预演，去掉 `--dry-run` 执行。

| 操作 | 对描述的要求 |
| --- | --- |
| `taf new` | 生成的 `template` 标明封装命令，`taffish:entryCoverage` 默认为 `unknown`。清点入口后，仍在起草的模板也可以填写 `partial` 或 `complete`。发布时须达到 `ready`。 |
| `taf check` | 离线核对项目身份和 CWL。缺少文件或使用合法模板可通过。只要有文件，`taffish:profile` 就必须精确等于 `help-v1`。其他字符串一律不支持，包括大小写或空白差异。 |
| `taf publish` | 要求 `taffish:profile` 为 `help-v1`，`taffish:status` 为 `ready`。预演也要检查。选定的提交须包含匹配的描述。允许明确标注覆盖缺口。 |
| `taf update` 与 `taf install` | 更新时刷新索引和可选的[参数库 v2 清单](hub-index-spec.md#可选的-interface-参数库)。安装时按版本绑定核验指定的随包文件或单件压缩包。显式空值表示无推荐。 |

描述须是 1 至 33,554,432 字节（32 MiB）的普通文件，存放在项目自己的 `docs/` 目录中。旧项目的 `docs/` 如果是指向可访问目录的符号链接，且其中没有描述，仍按缺少文件处理。悬空链接或通过链接提供的描述会使检查失败。

#### 编写可发布的描述

标签、说明和输入参数 `doc` 的每个必填段落都须包含非空白字符。全角空格等 Unicode 空白也计为空白。绑定的 `prefix` 不能为空或含有空白。TAFFISH 保留原文，包括字面值和路径中的空格。

1. **核对发布身份。** 使用一份自足的 UTF-8 JSON 文件，不带 BOM，不得有重复键。`taffish:baseLanguage` 设为 `en`，名称、说明和示例使用英文。译文由消费端另行处理。文件内不写 `taffish:i18n` 和 `taffish:textRevision`。`taffish:app` 内的 `repository`、`appName`、`command` 与完整的 `version`（如 `1.2.3-r2`）须与项目一致。每个完整包装版本的首份正式描述从 `taffish:revision` 为 1 开始。修订已发布的描述时提高此值。源码提交和最终原文字节的 SHA-256 在文件外记录。
2. **清点入口。** 声明 `taffish:entryCoverage`，用 `taffish:entryBasis` 说明清点依据，在 `taffish:evidence` 列出对应版本的资料来源。单入口 CommandLineTool 使用 `#main`。多入口 `$graph` 确无默认操作时可省略它，此时须显式选择入口。每个 `baseCommand` 数组以封装命令开头，用 `taffish:form.entry` 记录功能来源与实际分派。
3. **解释参数。** 每个输入和记录字段都要有名称与五段英文 `doc`。各段正文非空，标题按 `Purpose:`、`Value:`、`If omitted:`、`Conditions:`、`Example:` 的顺序分别写在行首。说明单位、选项、依赖和软件原生行为。类型、CWL 默认值和绑定保留在标准字段中。有默认值时，缺键和显式 null 都会触发回填，只有后者算作显式提供。零、false、空串和空数组都是值。
4. **逐入口给用法。** `taffish:form.scenarios` 至少有一个 `basic` 用法。每个基础用法至少提供一个满足类型、硬规则和 stdin 前提的 `complete` 示例。`inputs` 列出适用输入引用，`common` 列出其中的常用项。`{"input":"sample","segments":["a.b"]}` 引用的是名字含点号的单个记录字段。示例给父记录整体赋值。File 示例用 `{"resourceHint":"example.txt"}` 表示。外接 stdin 的示例写作 `{"provided":true,"sourceHint":"A text stream"}`。这些提示只用于说明。建议和示例均不参与默认回填。
5. **区分规则与后果。** 入口规则适用于所有用法，用法规则可进一步收窄范围。`supplied` 判断是否显式提供，`defined` 判断有效值是否非 null，`emitted` 判断绑定是否贡献命令词。结果与副作用的条件不能直接或间接使用 `supplied`。在 `taffish:streams` 说明标准流，在 `form.results` 交代结果去向，在 `form.effects` 标明可能的新建、覆盖、修改或删除，尤其要说明失败前也可能发生的写入。空 `outputs` 仅表示未声明 CWL 输出收集端口。
6. **说明边界。** 在 `taffish:coverage` 中分别评估输入、输出、绑定、规则、用法、结果和副作用。部分覆盖或未知的每个维度都须列出对应缺口。开放的输入范围须列出 scope 复核缺口。声明绑定完整时，普通参数及记录叶字段均须有绑定，仅通过标准 stdin 提供的 File 除外。保留实际核验过的内容和证据。

整份文件的结构和字段名都须符合规范。先按对应版本复核身份、引用、示例、覆盖与副作用，再运行 `taf check`。静态检查无须 CWL runner。文案是否准确、示例数据是否存在、工具是否真的产生所述结果，均需另行验证。逻辑参数列表还须结合[封装命令的参数传递规则](argument-passing.md)和实际 shell 环境检查。描述不授予执行权限，封装命令的原有帮助和运行行为保持不变。

## 受限 TOML 子集

当前参考实现不是完整 TOML 解析器，只支持 `taffish.toml` 需要的受限子集：

1. section 行，例如 `[package]`。
2. `key = value`。
3. 双引号字符串。
4. 字符串数组，例如 `["1.0-r1", "1.1-r1"]`。
5. `true` 和 `false`。
6. 非负整数字面量。
7. 整行注释和空行。

当前不支持内联注释、表数组、嵌套表、浮点数和完整 TOML 类型系统。项目文件应保持简单、显式、可由 TAFFISH 自身解析。

## `[package]`

必需字段：

| 字段 | 类型 | 约束 |
| --- | --- | --- |
| `name` | string | 非空；只能包含 ASCII 字母、数字、`-`、`_`；不能以 `-` 或 `.` 开头。 |
| `kind` | string | 必须是 `tool` 或 `flow`。 |
| `version` | string | 非空；不能包含空格或 tab。 |
| `release` | integer | 正整数。 |
| `main` | string | 相对项目根目录；必须指向 `.taf` 文件；不能逃出项目根。 |

可选字段：

| 字段 | 类型 | 约束 |
| --- | --- | --- |
| `license` | string | 非空字符串。 |

`version` 与 `release` 共同形成版本标识：

```text
<version>-r<release>
```

发布 tag 采用：

```text
v<version>-r<release>
```

## `[repository]`

必需字段：

| 字段 | 类型 | 约束 |
| --- | --- | --- |
| `url` | string | 项目的 Git 仓库 URL。 |

`taf new` 和 `taf check` 接受 GitLab 等其他 Git 托管服务的地址。在本地检查
URL 格式（`https://`、`http://`、`ssh://` 或 `git@host:owner/repo`），不检查远端是否可用。

`taf publish` 目前要求使用以下形式之一的 GitHub URL。

1. `https://github.com/<owner>/<repo>`
2. `git@github.com:<owner>/<repo>`
3. `ssh://git@github.com/<owner>/<repo>`

Gitee 镜像属于 source rewrite 和生态分发层，不改变项目的 canonical repository URL。

## `[command]`

必需字段：

| 字段 | 类型 | 约束 |
| --- | --- | --- |
| `name` | string | 必须以 `taf-` 开头。 |

构建产物 artifact 名称为：

```text
<command.name>-v<package.version>-r<package.release>
```

例如：

```text
taf-demo-v0.1.0-r1
```

## `[runtime]`

必需字段：

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| `pipe` | boolean | 表示该工具是否按管道工具方式设计。 |
| `command_mode` | boolean | 作者声明的命令模式支持情况。编译器不使用此标志。 |

`taf new --tool` 当前默认：

```toml
[runtime]
pipe = true
command_mode = true
```

`taf new --flow` 当前默认：

```toml
[runtime]
pipe = false
command_mode = false
```

这两个字段说明预期用法。判断是否进入命令模式，要看 TAF 块和上下文中的首个参数。
若首个参数去除首尾空格和制表符后非空且不以 `-` 开头，`<taf-app:...>` 块就会进入
命令模式，用空格连接全部参数来替代块内原文。

| `<taf-app:shell>` 块的首个参数 | `command_mode = false` | `command_mode = true` |
| --- | --- | --- |
| 命令，例如 `printf` | 进入命令模式 | 进入命令模式 |
| 选项（如 `-v`）、空白参数或无参数 | 使用块内原文 | 使用块内原文 |

## `[meta]`

`[meta]` 是可选的生态元数据，Hub 等消费端可用它来发现、搜索和展示 App。
本地项目命令不要求填写这一节。[可选元数据](hub-index-spec.md#meta)进入本地索引后，
`taf search` 会同时匹配这些字段以及包名、命令名和版本。

推荐字段：

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| `domain` | string | 大领域，例如 `bioinformatics`。 |
| `category` | string | 更细分领域，例如 `molecular-docking`。 |
| `summary` | string | 用一句话描述 App。 |
| `keywords` | string array | 搜索关键词和别名。 |

示例：

```toml
[meta]
domain = "bioinformatics"
category = "molecular-docking"
summary = "AutoDock Vina wrapper for molecular docking."
keywords = ["docking", "virtual-screening", "vina"]
```

默认 `taf new` 骨架刻意不生成 `[meta]`。维护者在准备公开 Hub/index 收录时可以
手动添加。

## `[upstream]`

`[upstream]` 是可选的上游溯源元数据，用于记录被包装的原始软件、方法、数据库或
workflow。它和 `[repository]` 不同：`[repository]` 指向 TAFFISH app 的包装仓库，
`[upstream]` 指向上游项目或科学来源。

推荐字段：

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| `name` | string | 上游软件、方法或资源名称。 |
| `type` | string | 可选来源类型，例如 `official`、`github`、`gitlab`、`archive`、`docker`、`apt`、`conda` 或 `other`。 |
| `version` | string | 当前 taf-app release 包装的上游版本。 |
| `url` | string | 上游主页、仓库或文档 URL。 |
| `homepage` | string | 与 `url` 不同时的上游主页。 |
| `repository` | string | 已知的上游源码仓库 URL 或 slug。 |
| `repo` | string | `repository` 的兼容别名；消费者应把它规范化为 `repository`。 |
| `release_url` | string | 已知的上游发布页。 |
| `docker_image` | string | 已知的上游已有 Docker 镜像；这不是 TAFFISH 构建的镜像。 |
| `license` | string | 上游开源协议/许可证，已知时优先使用 SPDX identifier。 |
| `citation` | string | 简短 citation 文本。 |
| `doi` | string | 已知的上游方法或软件论文 DOI。 |
| `pmid` | string | 已知的上游方法或软件论文 PubMed ID。 |

如果同时写了 `repository` 和 `repo`，它们必须具有相同值。新项目推荐使用
`repository`；已经使用 `repo` 的已有项目仍然有效。

`[upstream].license` 记录上游软件或资源自己的 license；它不同于
`[package].license`，后者记录 TAFFISH wrapper 项目本身的 license。两者可以不同。

对于学术型生信工具，推荐写入经过确认的引用信息。`citation` 用于简短的人类可读
引用文本；如果已知 DOI 和 PMID，应分别写入专门的 `doi` 和 `pmid` 字段。不要猜测
引用元数据。

示例：

```toml
[upstream]
name = "CD-HIT"
type = "github"
version = "4.8.1"
url = "https://github.com/weizhongli/cdhit"
homepage = "https://github.com/weizhongli/cdhit"
repository = "weizhongli/cdhit"
release_url = "https://github.com/weizhongli/cdhit/releases"
docker_image = "quay.io/biocontainers/cd-hit:4.8.1"
license = "GPL-2.0"
citation = "Fu et al. 2012"
doi = "10.1093/bioinformatics/bts565"
pmid = "23060610"
```

包装第三方生信软件的 tool app 通常应该添加 `[upstream]`。flow app 可以省略，
也可以在存在清晰主要上游方法或参考文献时使用它。

## `[container]`

可选字段：

| 字段 | 类型 | 约束 |
| --- | --- | --- |
| `image` | string | 容器镜像名；tag 必须等于 `<version>-r<release>`。 |
| `dockerfile` | string | 相对项目根目录；文件必须存在；不能逃出项目根。 |
| `build_platforms` | string | 完整的发布平台声明集合，例如 `linux/amd64,linux/arm64`；生成的镜像 workflow 要求每个声明平台都存在。 |
| `platforms` | string | legacy 字段；等价于 `build_platforms`。 |

当前 `taf new --docker` 生成的 workflow 原生支持 `linux/amd64` 和
`linux/arm64`。空平台、重复平台和不支持的平台都会失败；workflow 不会发布声明集合的
best-effort 子集。

如果设置了 `image`，主 TAF 文件中必须存在静态 container tag，并且 tag 中的 image 必须与 `[container].image` 一致。

`[container].image` 的 tag 必须匹配：

```text
<package.version>-r<package.release>
```

例如：

```toml
[package]
version = "0.1.0"
release = 1

[container]
image = "ghcr.io/taffish/demo:0.1.0-r1"
```

## `[smoke]`

容器化项目必须声明 `[smoke]`。非容器项目可以省略。`taf check` 只验证该
section 的结构，不执行 smoke test。

字段：

| 字段 | 类型 | 约束 |
| --- | --- | --- |
| `backend` | string | 可选；`docker`、`podman` 或 `apptainer`；默认 `docker`。 |
| `timeout` | integer | 可选正整数，单位为秒；默认 `60`。 |
| `exist` | string array | 可选；应该存在于容器 `PATH` 中的可执行命令名。 |
| `test` | string array | 可选；应该以退出码 `0` 正常结束的 shell 命令。 |

`exist` 和 `test` 至少有一个非空。
脚手架生成的默认 `TODO` 占位无效，必须替换后项目才能通过 `taf check`。

示例：

```toml
[smoke]
backend = "docker"
timeout = 60
exist = ["sh"]
test = ["sh -c true"]
```

Smoke 元数据面向 Hub/index 自动化。最终 index builder 可以针对已发布镜像运行这些检查，
记录 digest/platform 元数据，并把未通过的版本排除在公开 index 之外。

## `[dependencies]`

`[dependencies]` 记录 flow 依赖的 taf command。

字段规则：

1. key 必须以 `taf-` 开头。
2. value 可以是字符串，也可以是字符串数组。
3. 空数组不合法。
4. 值通常是 `latest` 或完整版本 ID（`<version>-r<release>`）。例如 `taf-demo-vv0.1.0-r1` 对应 `taf-demo = "v0.1.0-r1"`，保留版本自身的 `v`。

请在实际使用的索引中核对完整版本 ID。下例中的 Flow 同时请求 Samtools 的一个指定版本和默认版本。

```toml
[dependencies]
taf-fastqc = "0.12.1-r1"
taf-samtools = ["1.23.1-r1", "latest"]
```

当 Flow 同时调用 `taf-samtools` 和 `taf-samtools-v1.23.1-r1` 时，无论调用顺序如何，
重复构建都保留 `latest` 和 `1.23.1-r1`。若为无版本的命令单独声明一个固定依赖，
构建仍保留该声明。依赖声明指导安装，不会改写生成的 shell 中的命令。
要复跑指定版本，请在 TAF 源码中直接写子命令全名，并核对 `PATH` 上的启动器。

如果版本号中含有 `-v`，请在构建前写明依赖。例如，`taf-demo = "1-v2-r1"`
表明 `taf-demo-v1-v2-r1` 是 `taf-demo` 的一个发行版本。`taf check` 和 `taf build`
采用唯一匹配的声明。如果还声明了 `taf-demo-v1 = "2-r1"`，两条命令都会报告歧义，
并保留 `taffish.toml` 原文。请只保留实际需要的那项声明。

为 Flow 构建命令时，`taf build` 会先将 `[[taf:...]]` 引用同步到项目
`taffish.toml` 的 `[dependencies]` 节，再检查构建缓存。0.13.2 在依赖命令和
对应版本均未变化时保留原文件。有变化时会重新生成该节，可能移除过期依赖和
节内注释。构建程序先在原文件所在目录写好 UTF-8 文件，保留原权限位，再原子
替换原文件。若 `taf check` 提示存在未声明的依赖，先核对引用，再构建命令并重新检查。

## 构建产物

本地构建和安装读取普通文件。如果选中复制或计算摘要的条目是命名管道或设备，TAFFISH 会在打开它之前报错。移出该条目后即可重试。

`taf build` 当前可以生成 command wrapper 和可选容器镜像。

command wrapper 输出：

```text
target/
  <artifact-name>
  .<artifact-name>/
    taffish.toml
    src/
    docs/
```

wrapper 运行时：

1. 找到 snapshot 中的 main TAF。
2. 调用 `taffish` 编译为临时 shell。
3. 执行临时 shell。
4. 写入 history JSONL。
5. 支持 `--version`、`--compile`、`--help`。

## 发布约定

`taf publish` 当前面向 GitHub。默认 dry-run 检查 Git 将收录的内容和已有发布状态。传入 `--yes` 才执行计划中的发布操作。

在已有 Git 仓库内部新建 App 时，发布前请先为 App 建立独立的 Git 工作树。TAFFISH 只推送选定分支与本次发版标签。

发布 tag：

```text
v<version>-r<release>
```

发布前必须满足：

1. 常规项目检查通过，待发布提交的 `docs/interface.cwl` 是状态为 `ready` 的有效 `help-v1` 描述，身份与完整包装版本相符。允许部分覆盖。
2. `LICENSE` 存在、非空且不是 placeholder。
3. 如果启用 release，项目根目录必须有 `release.md`。
4. `release.md` 第一行不能为空，且不能是默认脚手架占位符（`# TODO: release summary`）。
5. tag/commit 与请求的 Release 身份不能和已有发布状态冲突；新身份不受版本排序限制。

使用 `--release` 时，默认/`--latest` 创建正式 GitHub Release 并设为 Latest；
`--pre` 创建 Pre-release 且不设为 Latest；`--no-latest` 创建正式 Release 但不设为
Latest。三个渠道选项互斥。未使用 `--release` 时只发布 tag，不设置上述 GitHub 状态。
重复执行已完成的发布，不会从后续版本抢回 Latest。

TAFFISH 不负责 GitHub 登录。用户应自行配置 SSH key、credential helper 或 `gh auth login`。

对于身份一致的半完成状态，发布是幂等的。中断后重新运行同一条非 dry-run 命令，会重新
检查 repository policy、commit、branch、local/remote tag 与可选 GitHub Release，
并只执行缺失阶段。不可变身份冲突会被拒绝，不 force、不覆盖。本地 publish journal
记录意图与进度，但不能覆盖 Git/GitHub 事实。

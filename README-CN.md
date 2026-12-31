# TAFFISH

[English](README.md) · [简体中文](README-CN.md) · [官网](https://taffish.com/) · [浏览 Hub](https://taffish.github.io/)

**Don’t just run it. Reproduce it.**

TAFFISH 将可复现性带回 Shell。它将生物信息学工具和轻量流程封装成带版本的命令。
安装指定版本后，即可在已有的 Shell 脚本、HPC 作业或工作流中使用。

例如，安装 FastQC app 后，下面这行命令就能对当前目录中的 FASTQ 文件做质量检查。

```sh
taf-fastqc-v0.12.1-r1 fastqc reads.fq.gz
```

把脚本交给别人，对方就能从这行命令读出 FastQC 的版本（`0.12.1`）和 TAFFISH 的封装修订号（`r1`）。在命令名后加上 `--compile`，还能查看生成的 shell，看到它选用哪个容器镜像、把哪些参数传给 FastQC。至于这一步放在分析的什么位置、怎样与其他工具组合，仍由你的脚本决定。[为什么 TAFFISH 选择命令这一层](https://taffish.com/stories/positioning/)

**阅读论文**：[*Bioinformatics*，2026](https://doi.org/10.1093/bioinformatics/btag825)

---

<a name="目录"></a>

**本页导航**：[工作原理](#taffish-如何工作) · [快速安装](#快速安装) · [离线安装](#本地或离线安装) · [试用 FastQC](#首次使用) · [更新与升级](#更新与升级) · [更多指南](#按需查阅) · [论文与开源](#论文与开源)

<a name="taffish-生态入口"></a>

## TAFFISH 如何工作

1. **描述工具或流程。** app 作者用 `.taf` 文件描述命令、参数和需要的容器镜像，`taffish` 编译器将它翻译为 POSIX shell。项目的 `taffish.toml` 记录版本、封装修订号和依赖关系。一个 flow 可以在同一份脚本中调用多个固定版本的 app。
2. **找到并安装指定版本。** 你可以浏览 Hub，也可以用 `taf` 搜索索引。`taf install` 安装所选 app 的源码和 shell 启动脚本。带版本的命令对应一个确定的发行版。像 `taf-fastqc` 这样的简短别名则指向同一安装范围内已装的最新版本。[在 Hub 查看示例所用的 FastQC 0.12.1-r1](https://taffish.github.io/?lang=zh&pkg=fastqc&ver=0.12.1-r1)
3. **在 shell 中运行。** 容器化 app 使用 Docker、Podman 或 Apptainer。后端可按需获取缺少的镜像，之后复用缓存。组合命令前，先看[参数如何加引号](docs/standards/zh-CN/argument-passing.md#包装器调用)和 [Flow 如何选择后端](docs/standards/zh-CN/runtime-container-spec.md#后端选择)。

**想让 AI 助手帮忙？** 助手加载 [Reproducible Bioinformatics Skill](skills/reproducible-bioinformatics/SKILL.md) 后，可以根据你提供的材料或 Hub 公开资料回答，无需在本机安装 TAFFISH 或注册 MCP。你可以问“这条命令指定了哪个 FastQC 版本？封装修订号是多少？要复现报告还缺什么信息？”需要[用 MCP 或 CLI 预览 Flow](docs/dev/zh-CN/taffish-mcp/usage.md#只读检查-flow) 时，可以说“把这条命令写成 TAF 草稿，用含空格的输入路径检查。给我看源码，先不运行。”

使用 `taffish-mcp` 可离线查询已安装 App 的参数、检查 TAF 脚本和 Flow 并预览调用。只需检查时可[以只读模式连接](docs/dev/zh-CN/taffish-mcp/usage.md#先以只读模式连接)。日常使用时，可在支持多服务的客户端中[配对管理和运行连接](docs/dev/zh-CN/taffish-mcp/usage.md#在同一对话准备和运行)。默认的 `classic` 模式允许管理写入，关闭执行功能。在配置好的 `execute` 连接上，先检查运行条件，核对输入、输出、镜像和资源限额。每份符合条件的计划须经你独立批准后才能启动。[系统架构](docs/architecture/README.zh-CN.md)

## 面向开发者的容器镜像

TAFFISH Hub 收录的所有版本化工具镜像均发布于 [GitHub Container Registry](https://github.com/orgs/taffish/packages)，并同步至 [Docker Hub](https://hub.docker.com/u/taffish)。

欢迎开发者直接使用这些镜像构建自己的应用、工作流和容器镜像，无需安装 TAFFISH。

```sh
# GitHub Container Registry
docker pull ghcr.io/taffish/fastqc:0.12.1-r1

# Docker Hub
docker pull taffish/fastqc:0.12.1-r1
```

建议使用明确的版本标签，便于复现工具环境。第三方软件保留各自的原始许可证。

## 快速安装

0.13.2 提供 `taf`、`taffish` 和 `taffish-mcp`，内置 Han Lisp 0.5.1。安装和验证命令无需另装 Lisp、编译器或容器后端。[发布说明（英文）](docs/releases/v0.13.2.md)

| <a name="支持平台"></a><a name="系统需求"></a>平台 | 需额外准备 | 构建实现 |
| --- | --- | --- |
| <a name="macos-依赖"></a>Apple Silicon Mac，macOS 15 及以上 | 无 | [SBCL](https://www.sbcl.org/) 2.4.9 |
| <a name="linux-依赖"></a>Linux x86-64，glibc 2.17 及以上 | `tar`、`gzip`，并满足[进程启动所需的内核条件](install/README-CN.md#linux-运行条件) | [LispWorks](https://www.lispworks.com/) |

**Linux 安装前请阅读 [LispWorks 运行时条款](licenses/LISPWORKS-RUNTIME.txt)。** 对于随附第 2 版条款的包，安装或使用即表示接受，无需输入 `yes`。如不同意，请勿安装或使用。[查看所选包的条款](install/README-CN.md#运行时许可)

<a name="标准安装"></a><a name="选择用户级或系统级-scope"></a><a name="安装路径"></a><a name="安装器选项"></a>

在 Bash 或 Zsh 中**任选一行**。下载成功后，将安装 `main` 脚本指定的版本。[升级已有安装](install/README-CN.md#升级和移除)时沿用原范围和路径。全局安装需要管理员权限。

标准个人安装会在交互终端按需[设置 PATH](install/README-CN.md#path)，并默认[链接随包 Skill](install/README-CN.md#agent-skill)。在末尾的 `)` 前加 `--no-modify-path` 或 `--no-skill` 可分别跳过这两项，升级时会记住选择。加 `--dry-run` 可预览。

### GitHub

**个人安装（推荐）**

```sh
(f=$(mktemp) && trap 'rm -f "$f"' EXIT && curl -fsSL -o "$f" https://raw.githubusercontent.com/taffish/taffish/main/install/install-taffish.sh && sh "$f" --user)
```

**全局安装**

```sh
(f=$(mktemp) && trap 'rm -f "$f"' EXIT && curl -fsSL -o "$f" https://raw.githubusercontent.com/taffish/taffish/main/install/install-taffish.sh && sudo sh "$f" --system)
```

<a name="中国地区用户"></a>

### Gitee

中国地区可使用此镜像。新配置默认使用国内索引，升级保留原配置。

**个人安装（推荐）**

```sh
(f=$(mktemp) && trap 'rm -f "$f"' EXIT && curl -fsSL -o "$f" https://gitee.com/taffish-org/taffish/raw/main/install/install-taffish.gitee.sh && sh "$f" --user)
```

**全局安装**

```sh
(f=$(mktemp) && trap 'rm -f "$f"' EXIT && curl -fsSL -o "$f" https://gitee.com/taffish-org/taffish/raw/main/install/install-taffish.gitee.sh && sudo sh "$f" --system)
```

### 验证安装

打开新终端，或按安装器提示设置当前终端的 `PATH`。运行以下命令应显示 `0.13.2`。若找不到命令或版本不符，请[检查命令路径和安装收据](install/README-CN.md#核对命令路径和安装收据)。

```sh
taf --version
```

<a name="release-校验"></a><a name="macos-提示缺少-libzstd1dylib"></a><a name="项目状态"></a>

[固定版本](install/README-CN.md#安装入口) · [全局与个人 App 的 PATH](install/README-CN.md#默认路径和-scope) · [强制验签 `--verify gpg`](install/README-CN.md#发布验签) · [macOS 旧版升级](install/README-CN.md#升级和移除)

### 本地或离线安装

<a name="release-接口"></a>

[准备同版安装器、完整平台包和三个验签文件](install/README-CN.md#0120-起的本地安装)，放入同一目录。在该目录执行 `sh install-taffish.sh --local --user`，全局安装用 `sudo sh install-taffish.sh --local --system`。离线安装跳过索引更新。

<a name="基础使用"></a>

## 首次使用

本例使用个人 App。若核心命令为全局安装，请先将[个人 App 目录加入 PATH](install/README-CN.md#path)。

核心命令安装完成、容器后端就绪后，可以先用 FastQC 做一个无需输入数据的示例。前两条命令需要联网访问索引和 app 仓库，安装 app 还需要 Git。最后一条会启动 FastQC，首次运行可能需要下载镜像。

```sh
taf update --user
taf install --user fastqc 0.12.1-r1
taf-fastqc-v0.12.1-r1 -- --version
```

FastQC 应输出 `FastQC v0.12.1`。第一个 `--` 将后面的选项交给 FastQC 本身。若要看 TAFFISH 包的版本和修订号，运行 `taf-fastqc-v0.12.1-r1 --version`。接下来就可以用页首的命令处理自己的数据。

运行 `taf info fastqc 0.12.1` 可查看本地索引中该上游版本的最高包装修订号。上游版本按原文精确匹配，预发布版本也适用。安装前可用 `taf install --dry-run fastqc 0.12.1` 预览选择结果。省略版本时采用包的默认版本，也可按上例[指定完整版本](docs/standards/zh-CN/hub-index-spec.md#version-id)锁定修订。

<a name="升级或移除-taffish"></a>

## 更新与升级

| 想更新什么 | 怎么做 |
| --- | --- |
| TAFFISH 本体（`taf`、`taffish`、`taffish-mcp`） | 按[升级指南](install/README-CN.md#升级和移除)暂停历史记录写入。沿用原范围（`--user` 或 `--system`）和路径运行新版安装器，默认保留已有配置。离线升级时，加 `--local` 并使用新版签名平台包。 |
| 随包 Skill | 使用核心安装器，沿用原安装范围和路径。使用标准路径时，如需更新 Skill 但不新增链接，每次升级都加 `--skill-links none`。自定义路径下默认为 `none`。[Skill 选项](install/README-CN.md#agent-skill) |
| 本地 Hub 索引 | 运行 `taf update` 刷新可用 app 及其版本。索引声明参数库时，还会尝试核验清单。已安装的 app 保持不变。 |
| App 参数资料 | 新装时按索引对该版本的推荐选用资料，可能按版本下载单件并核验 `help-v1`。没有资料的 App 仍可运行。执行 `taf update` 后，用 `taf upgrade --interfaces APP SELECTOR` 或 `taf upgrade --interfaces --all-installed` 预览[资料更新](docs/dev/zh-CN/taf-core/hub-maintenance.md#单独更新已安装版本的说明)，加 `--yes` 仅更新资料，无需重建 App。 |
| 已安装的 Hub app | 刷新索引后，运行 `taf upgrade` 预览可升级项目，确认后运行 `taf upgrade --yes` 应用升级计划。 |

若软件本身需要修复，可运行 `taf install --all-installed --repair` 预览所有已安装版本的修复计划。确认后加 `--yes` 执行，可能会重建 App。

请按[版本选择规则](docs/standards/zh-CN/hub-index-spec.md#version-id)填写 `SELECTOR`。这些 Hub 命令默认使用用户范围。维护系统安装的 app 时，请在 `taf update`、`taf install … --repair` 和 `taf upgrade` 的预览及执行命令中都加上 `--system`。

## 按需查阅

阅读[快速开始](https://github.com/taffish/taffish-docs/blob/main/zh/quick-start.cn.md)等外部教程时，请先核对适用版本。使用 0.13.2 时，请以本仓库的[安装指南](install/README-CN.md)和 [Skill 与 MCP 使用指南](docs/dev/zh-CN/taffish-mcp/usage.md)为准。

| 我想做什么 | 从哪里开始 |
| --- | --- |
| 找一个工具或流程 | [浏览 Hub](https://taffish.github.io/) · [在命令行使用 Hub](https://github.com/taffish/taffish-docs/blob/main/zh/taffish-hub.cn.md) |
| <a name="taf-app-smoke-元数据"></a><a name="github-和发布依赖"></a>封装工具或编写流程 | [Tool 和 Flow 的 `help-v1` 示例](docs/standards/zh-CN/help-v1-examples.md) · [App 作者指南](https://github.com/taffish/taffish-docs/blob/main/zh/app-developer-guide.cn.md) · [Flow 作者指南](https://github.com/taffish/taffish-docs/blob/main/zh/taf-flow-developer-guide.cn.md) · [CWL 参数描述与发布要求](docs/standards/zh-CN/taffish-project-spec.md#app-参数描述) · [TAF 脚本教程](https://github.com/taffish/taffish-docs/blob/main/zh/taf-script-tutorial.cn.md) · [app 元数据与冒烟检查](docs/standards/zh-CN/taffish-project-spec.md#smoke) |
| <a name="运行时配置和镜像源"></a><a name="容器后端"></a><a name="docker"></a><a name="podman"></a><a name="apptainer"></a><a name="apptainer-系统级共享-sif-缓存"></a>选容器后端或部署共享服务器 | [Docker、Podman 和 Apptainer](https://github.com/taffish/taffish-docs/blob/main/zh/quick-start.cn.md#容器后端) · [系统安装、镜像源与 SIF 共享缓存](https://github.com/taffish/taffish-docs/blob/main/zh/system-administration.cn.md) |
| <a name="环境诊断"></a><a name="故障排查"></a><a name="找不到-taf-或已安装的-app-命令"></a><a name="taf-update-出现-github-connection-reset"></a><a name="apptainer-提示缺少-mksquashfs"></a><a name="apptainer-提示-no-writable-apptainer-image-directory-found"></a><a name="apptainer-每次运行都输出-converting-sif-file-to-temporary-sandbox"></a><a name="docker-permission-denied"></a>排查命令或安装故障 | 用 `taf doctor --user` 诊断本地环境。[故障排查](https://github.com/taffish/taffish-docs/blob/main/zh/troubleshooting.cn.md) · [升级或卸载 TAFFISH](install/README-CN.md#升级和移除) |
| <a name="cli-人类语言"></a><a name="shell-自动补全"></a><a name="vim-语法高亮"></a>配置 shell 或 CLI 显示语言 | `taf config language zh` 或 `taf config language en`。[语言设置与语言包](docs/standards/zh-CN/localization.md) · [Shell 补全](completion/README.md) · [Vim 语法高亮](vim-highlight/README.md) |
| <a name="mcp--ai-集成"></a>在 TAFFISH 中使用 AI | [直接使用随包 Skill](docs/dev/zh-CN/taffish-mcp/usage.md#直接使用随包-skill) · [以只读模式连接 MCP 客户端](docs/dev/zh-CN/taffish-mcp/usage.md#先以只读模式连接) · [MCP 工具与权限](docs/standards/zh-CN/mcp-interface-spec.md) · [各客户端配置示例](https://github.com/taffish/taffish-docs/blob/main/zh/mcp-clients.cn.md) |
| <a name="从源码构建"></a>从源码构建或参与开发 | [源码构建](docs/dev/zh-CN/build-from-source.md) · [开发文档](docs/README.zh-CN.md) · [贡献指南](CONTRIBUTING.md) |

## 论文与开源

Kaiyuan Han et al. [TAFFISH: shell-native command-level reproducibility for bioinformatics](https://doi.org/10.1093/bioinformatics/btag825). *Bioinformatics*. 2026;42(12):btag825.

<a name="许可证"></a>

TAFFISH 源码采用 [Apache License 2.0](LICENSE)。官方二进制还包含各平台运行时，适用[对应声明与条款](install/README-CN.md#运行时许可)。[报告安全问题](SECURITY.md)

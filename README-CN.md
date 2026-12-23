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
3. **在 shell 中运行。** 对于容器化 app，启动脚本会调用 Docker、Podman 或 Apptainer。首次运行时，后端会按需获取缺少的镜像，之后复用缓存。同一条命令也可以放进更大的脚本或工作流。

**想让 AI 助手帮忙？** [Reproducible Bioinformatics Skill](skills/reproducible-bioinformatics/SKILL.md) 可以帮你选择工具、比对结果，整理供他人复现分析的记录。例如，可以把上面的命令交给助手，问它“这条命令指定了哪个 FastQC 版本？封装修订号是多少？要复现报告还缺什么信息？”兼容的助手加载 Skill 后，就能根据你提供的材料或 Hub 公开资料回答，无需在本机安装 TAFFISH 或注册 MCP。

使用 `taffish-mcp` 可离线查询已安装 App 的参数、检查 TAF 脚本和 Flow 并预览调用。只需检查时可[以只读模式连接](docs/dev/zh-CN/taffish-mcp/usage.md#先以只读模式连接)。日常使用时，可在支持多服务的客户端中[配对管理和运行连接](docs/dev/zh-CN/taffish-mcp/usage.md#在同一对话准备和运行)。默认的 `classic` 模式允许管理写入，关闭执行功能。在配置好的 `execute` 连接上，先检查运行条件，核对输入、输出、镜像和资源限额。每份符合条件的计划须经你独立批准后才能启动。[系统架构](docs/architecture/README.zh-CN.md)

## 快速安装

按网络条件选择 [GitHub](#github)、[Gitee](#gitee) 或[本地离线安装](#本地或离线安装)。0.13.0 平台包中的 `taf`、`taffish` 和 `taffish-mcp` 均内置 Han Lisp 0.5.1。安装和验证这三个命令无需另装编译器、Lisp 或容器后端。[0.13.0 发布说明（英文）](docs/releases/v0.13.0.md)

| <a name="支持平台"></a><a name="系统需求"></a>平台 | 安装包 | 需额外准备 | 构建实现 |
| --- | --- | --- | --- |
| <a name="macos-依赖"></a>Apple Silicon Mac，macOS 15 及以上 | `taffish-0.13.0-darwin-arm64.tar.xz` | 无 | [SBCL](https://www.sbcl.org/) 2.4.9 |
| <a name="linux-依赖"></a>Linux x86-64，glibc 2.17 及以上 | `taffish-0.13.0-linux-amd64.tar.gz` | `tar`、`gzip`，并满足[进程启动所需的内核条件](install/README-CN.md#linux-运行条件) | [LispWorks](https://www.lispworks.com/) |

<a name="macos-提示缺少-libzstd1dylib"></a><a name="项目状态"></a>

**在 macOS 上从 TAFFISH 0.11.0 升级时，请将 Homebrew 的 `zstd` 保留到升级完成。** 旧安装缺少收据时，安装器可能需要运行旧版命令的 `--version` 来确认其身份。

<a name="标准安装"></a>

以下安装命令包含 `--accept-runtime-license`：在 Linux 上表示你明确接受 [LispWorks 运行时条款](licenses/LISPWORKS-RUNTIME.txt)，无需中途输入 `yes`；请先阅读并接受条款再执行。如希望安装时手动确认，去掉该参数即可。macOS 无需此确认，会忽略该参数。

按需要选择个人或全局安装，执行其中一种即可。全局安装需要管理员权限，`sudo` 仍可能要求输入密码。

**随包 Skill。** 按标准路径进行个人安装时，安装器会将 Skill 链接到 `~/.agents/skills/` 和 `~/.claude/skills/`，全局安装则使用共享目录。若客户端已打开，请[刷新 Skill 列表或重启客户端](docs/dev/zh-CN/taffish-mcp/usage.md#直接使用随包-skill)，核对实际加载的副本。获准使用 Shell 的助手可以通过 Skill 启动 `taffish-mcp`，无需注册 MCP。启动脚本从自身环境读取 `TAFFISH_MCP_MODE`，请分别核对每条连接的模式。

用 `--dry-run` 预览路径。加 `--no-skill` 可跳过本次 Skill 部署，后续使用同一 TAFFISH 数据目录升级时也会跳过。加 `--skill-links none` 可安装或更新 Skill，本次不创建新链接，同时取消此前的 `--no-skill` 选择。两种选项都保留已有链接。[安装、恢复与移除说明](install/README-CN.md#agent-skill)

请选择下方一整段命令执行。只有下载成功才会启动安装器，下载或安装失败都会返回非零状态。

### GitHub

**个人安装：**

```sh
(
  installer=$(mktemp "${TMPDIR:-/tmp}/taffish-install.XXXXXXXX") || exit 1
  trap 'rm -f "$installer"' EXIT
  curl -fsSL -o "$installer" https://raw.githubusercontent.com/taffish/taffish/main/install/install-taffish.sh &&
    sh "$installer" --user --accept-runtime-license
)
```

**全局安装：**

```sh
(
  installer=$(mktemp "${TMPDIR:-/tmp}/taffish-install.XXXXXXXX") || exit 1
  trap 'rm -f "$installer"' EXIT
  curl -fsSL -o "$installer" https://raw.githubusercontent.com/taffish/taffish/main/install/install-taffish.sh &&
    sudo sh "$installer" --system --accept-runtime-license
)
```

<a name="中国地区用户"></a>

### Gitee

中国地区可使用 Gitee 下载同一平台包。首次安装时，该入口会为新配置选用国内索引。

macOS 安装时会自动下载并合并压缩包分片；GitHub 和 Linux 下载仍使用完整压缩包。

**个人安装：**

```sh
(
  installer=$(mktemp "${TMPDIR:-/tmp}/taffish-install.XXXXXXXX") || exit 1
  trap 'rm -f "$installer"' EXIT
  curl -fsSL -o "$installer" https://gitee.com/taffish-org/taffish/raw/main/install/install-taffish.gitee.sh &&
    sh "$installer" --user --accept-runtime-license
)
```

**全局安装：**

```sh
(
  installer=$(mktemp "${TMPDIR:-/tmp}/taffish-install.XXXXXXXX") || exit 1
  trap 'rm -f "$installer"' EXIT
  curl -fsSL -o "$installer" https://gitee.com/taffish-org/taffish/raw/main/install/install-taffish.gitee.sh &&
    sudo sh "$installer" --system --accept-runtime-license
)
```

<a name="选择用户级或系统级-scope"></a><a name="安装路径"></a><a name="安装器选项"></a>

上面的命令使用 `main` 分支安装脚本中的默认版本。要固定安装器和平台包的版本，请从对应的发行标签下载安装脚本。[固定版本安装](install/README-CN.md#安装入口) · [共享服务器与安装路径](install/README-CN.md#默认路径和-scope)

### 本地或离线安装

在 **macOS** 上，通过浏览器下载的压缩包即使通过校验，系统仍可能在安装或升级时阻止程序启动。Mac 能联网时，建议按 [GitHub](#github) 或 [Gitee](#gitee) 的步骤在终端安装。离线安装请参阅[如何准备安装文件](install/README-CN.md#0120-起的本地安装)。

如果已有带签名平台包的 0.13.0 仓库副本，在仓库根目录选择以下一种方式安装。

**个人安装：**

```sh
sh install/install-taffish.sh --local --user --accept-runtime-license
```

**全局安装：**

```sh
sudo sh install/install-taffish.sh --local --system --accept-runtime-license
```

<a name="release-接口"></a>

只给离线机器拷贝安装材料时，从同一版本取 **五个文件**，放进同一个目录。需要[安装脚本](install/install-taffish.sh)、本机平台的完整压缩包、`ARCHIVE-SHA256SUMS`、`ARCHIVE-SHA256SUMS.asc` 和 `TAFFISH-RELEASE-KEY.asc`。压缩包和后三个文件都在该版本仓库副本的 `target/packages-0.13.0/` 中。如果拿到的只有 macOS 下载分片，请先[合并成完整压缩包](install/README-CN.md#0120-起的本地安装)。进入复制好的目录后，选择以下一种方式安装。

**个人安装：**

```sh
sh install-taffish.sh --local --user --accept-runtime-license
```

**全局安装：**

```sh
sudo sh install-taffish.sh --local --system --accept-runtime-license
```

`--local` 先在安装脚本旁找包，再查找相对于脚本的 `../target/packages-0.13.0/`，并跳过联网更新索引。如果压缩包已移动或改名，加 `--archive /实际路径/包文件`，三个验签文件留在包旁。要在离线环境运行容器化 app，还需提前准备好相应的 app、依赖和容器镜像。[离线安装选项](install/README-CN.md#0120-起的本地安装)

### 验证安装

下面的 FastQC 示例会把 app 装到个人目录。按默认路径安装时，请根据核心命令的安装方式选择一行设置 `PATH`，并把它加入 shell 配置文件，方便新终端使用。

**个人安装。** 同时加入核心命令和个人 app 的命令目录。

```sh
export PATH="$HOME/.local/bin:$HOME/.local/share/taffish/bin:$PATH"
```

**全局安装。** 将个人 app 和全局核心命令的目录都放在旧版个人安装目录之前。

```sh
export PATH="$HOME/.local/share/taffish/bin:/usr/local/bin:$PATH"
```

先检查 shell 实际选中的三个命令。按默认路径安装时，个人安装的三个命令都应位于 `$HOME/.local/bin`，全局安装的三个命令都应位于 `/usr/local/bin`。

```sh
command -v taf
command -v taffish
command -v taffish-mcp
```

如果路径与预期不符，或曾使用同一版本的不同构建，请先[对照安装收据核对程序文件](install/README-CN.md#核对命令路径和安装收据)。确认路径后，再检查三个命令是否都报告 `0.13.0`。离线也可以验证。

```sh
taf --version
taffish --version
taffish-mcp --version
```

<a name="release-校验"></a>

官方安装器用包外的 `ARCHIVE-SHA256SUMS` 校验平台包，再用包内的 `SHA256SUMS` 逐个校验三个程序。如需强制验证两份清单上的 TAFFISH 发布签名，请确保本机有 `gpg` 和 `gpgv`，并在安装命令后加 `--verify gpg`。[核对平台包与发布公钥](install/README-CN.md#发布验签)

<a name="基础使用"></a>

## 首次使用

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
| TAFFISH 本体（`taf`、`taffish`、`taffish-mcp`） | 先按[升级指南](install/README-CN.md#升级和移除)暂停历史记录写入并检查个人 app 启动器，再运行新版安装器，沿用原来的安装范围（`--user` 或 `--system`）和路径。离线升级时，使用新版的签名平台包并加 `--local`。 |
| 随包 Skill | 使用核心安装器，沿用原安装范围和路径。使用标准路径时，如需更新 Skill 但不新增链接，每次升级都加 `--skill-links none`。自定义路径下默认为 `none`。[Skill 选项](install/README-CN.md#agent-skill) |
| 本地 Hub 索引 | 运行 `taf update` 刷新可用 app 及其版本。索引声明参数库时，还会尝试核验清单。已安装的 app 保持不变。 |
| App 参数资料 | 新装时按索引对该版本的推荐选用资料，可能按版本下载单件并核验 `help-v1`。没有资料的 App 仍可运行。执行 `taf update` 后，用 `taf upgrade --interfaces APP VERSION-ID` 或 `taf upgrade --interfaces --all-installed` 预览[资料更新](docs/dev/zh-CN/taf-core/hub-maintenance.md#单独更新已安装版本的说明)，加 `--yes` 仅更新资料，无需重建 App。 |
| 已安装的 Hub app | 刷新索引后，运行 `taf upgrade` 预览可升级项目，确认后运行 `taf upgrade --yes` 应用升级计划。 |

若软件本身需要修复，可运行 `taf install --all-installed --repair` 预览所有已安装版本的修复计划。确认后加 `--yes` 执行，可能会重建 App。

这些 Hub 命令默认使用用户范围。维护系统安装的 app 时，请在 `taf update`、`taf install … --repair` 和 `taf upgrade` 的预览及执行命令中都加上 `--system`。

## 按需查阅

阅读[快速开始](https://github.com/taffish/taffish-docs/blob/main/zh/quick-start.cn.md)等外部教程时，请先核对适用版本。使用 0.13.0 时，请以本仓库的[安装指南](install/README-CN.md)和 [Skill 与 MCP 使用指南](docs/dev/zh-CN/taffish-mcp/usage.md)为准。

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

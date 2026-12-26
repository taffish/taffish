# TAFFISH 安装器

[English](README.md)

这个目录保存 TAFFISH 二进制 release 使用的 POSIX `sh` 安装器。

只需安装命令时，参阅[快速安装](../README-CN.md#快速安装)。[旧版升级](#升级和移除)请先核对范围和路径。这里说明仓库当前脚本的行为，固定标签的安装器请以该脚本的 `--help` 为准。

## 文件

- `install-taffish.template.sh`：唯一 canonical POSIX `sh` 实现。
- `generate-installers.sh`：生成并检查 provider-specific 脚本。
- [`skill-files.txt`](skill-files.txt) 列出打包脚本和两份安装器共用的 Skill 文件路径和权限。
- `install-taffish.sh`：GitHub 安装器。
- `install-taffish.gitee.sh`：Gitee/中国地区 raw 安装器。

修改模板或 Skill 文件清单后，一起重新生成两个安装脚本。

```sh
install/generate-installers.sh
install/generate-installers.sh --check
```

## 按版本选择下载文件

从 **0.12.0** 起，两个安装器都按主机操作系统和架构选择平台包。
来自 `main` 的 GitHub 安装器默认优先从指定标签的官方 Release 获取附件。该来源的包或当前校验模式所需的文件无法取得时，
安装器从 GitHub 同一标签的 `target/packages-<version>/` 重新获取，并在日志中显示最终来源。
文件摘要、签名或公钥指纹校验失败时，安装立即停止。默认 `--verify auto` 在本机缺少 GPG 工具时，从官方 GitHub 获取完整包和 SHA-256 清单。需要强制验签时使用 `--verify gpg`。
Gitee 通过所选标签的 `target/packages-<version>/` 提供下载。
指定 `--version 0.11.0` 时，安装器从该标签逐个下载程序和配套文件。[0.12.0 发布说明（英文）](../docs/releases/v0.12.0.md)

| 平台 | 标签内文件名 | 解包工具 |
| --- | --- | --- |
| Apple Silicon Mac，macOS 15 及以上 | `taffish-<version>-darwin-arm64.tar.xz` | 系统自带的 `/usr/bin/tar` 支持 XZ |
| [基于 glibc 的 x86-64 Linux](#linux-运行条件) | `taffish-<version>-linux-amd64.tar.gz` | `tar` 和 `gzip` |

默认 Gitee/macOS 下载使用同目录的 `.tar.xz.parts` 清单和每片最多 8 MiB 的 `.part-aa`、`.part-ab` 等文件，安装器自动按顺序合并成上表中的完整包，再校验、验签和解包。安装命令不变；缺片或校验失败时停止，不回退到 GitHub。GitHub、Linux 和显式 `--url` 仍下载完整包。分片规则用于适配 [Gitee 大于 10 MB 的 raw 文件需要认证的限制](https://help.gitee.com/repository/file-operate/raw#认证)。

### 0.12.0 起的本地安装

**Linux 安装前请先阅读 [LispWorks 运行时条款](#运行时许可)。** 对于随附第 2 版条款的包，安装或使用 TAFFISH 即表示接受条款。如不同意，请勿安装或使用。

如果通过浏览器下载压缩包，**macOS** 可能在安装或升级时阻止程序启动。即使 SHA-256 校验和 GPG 验签均已通过，安装器仍可能提示 `candidate smoke test failed: taf --version`。仅凭这条提示无法确定原因。请查看 macOS 是否有拦截提示，并遵守所在机构的软件部署要求。

Mac 能联网时，建议按[终端安装步骤](#安装入口)操作。如果目标 Mac 离线，可在可信的联网电脑上用 `curl` 从官方发布页下载完整压缩包，将压缩包、安装脚本和三个验签文件一起传到目标 Mac。请确保五个文件来自同一版本，并保留安装校验。

本地安装使用完整平台包，不直接读取分片清单。若手动下载了 Gitee 分片，先按 `.parts` 清单中的顺序拼回标准包名；保留相邻的原包校验清单、签名和公钥，再执行本地安装。

<details>
<summary>手动合并 macOS 分片</summary>

将同一版本的全部分片、分片清单、安装器和三个验签文件放入空目录。

```sh
export LC_ALL=C
archive=taffish-0.13.2-darwin-arm64.tar.xz
shasum -a 256 -c "$archive.parts" &&
cat "$archive".part-?? > "$archive" &&
sh install-taffish.sh --local --verify gpg
```

安装器在解包前按已签名的发布清单校验合并出的整包。通过 Gitee 联网安装时会自动完成合并。

</details>

仓库中备有本机平台包及校验文件时，从仓库根目录运行：

```sh
sh install/install-taffish.sh --local
```

默认安装给当前用户；系统安装使用 `sudo sh install/install-taffish.sh --local --system`。
`--local` 先在安装脚本旁查找本机平台的标准包名，再查找相对于脚本目录的
`../target/packages-<version>/`。该模式跳过安装后的 `taf update`，也会拒绝远程下载选项。

离线运行容器化 App 还需要预先备好 App、依赖和镜像。

在离线机器上，可把同版安装脚本和平台包放在一起。包旁需保留
`ARCHIVE-SHA256SUMS`、`ARCHIVE-SHA256SUMS.asc` 和 `TAFFISH-RELEASE-KEY.asc`。
运行 `sh install-taffish.sh --local --verify gpg` 即可要求严格验签。
如果把包移到了其他目录或改了文件名，可显式选择：

```sh
sh install-taffish.sh --local --archive /path/to/my-package --verify gpg
```

指定的文件优先于自动查找。即使本地文件已改名，安装器也按所选版本和平台在官方清单中的原始条目校验。
要选择安装器默认版本以外的版本，可加 `--version`。传统或自定义归档仍可单独用 `--archive FILE` 安装。

单独使用 `--archive FILE` 只指定文件，安装后仍可能联网更新索引。离线安装官方包时请按上例使用
`--local`。`--no-update` 仅跳过安装后的 `taf update`。

联网时也可以给 `--url` 传入具有标准文件名的平台包 URL，从同一目录取包和相邻校验文件。
解包前用 `ARCHIVE-SHA256SUMS` 核对整包，安装前用包内 `target/SHA256SUMS` 逐个核对
三个程序。`--verify gpg` 要求两份清单都通过固定发布公钥的签名验证。
`--checksum-*`、`--signature-*` 用于覆盖包内程序的校验材料。包外清单、签名和公钥见
0.13.2 发布副本中的 `target/packages-0.13.2/`。维护者制作安装包的步骤见
[源码构建指南](../docs/dev/zh-CN/build-from-source.md)。

0.13.2 平台包的目录如下。每个包只含对应平台的运行时许可文件。

```text
target/
  taf-<os>-<arch>-<version>
  taffish-<os>-<arch>-<version>
  taffish-mcp-<os>-<arch>-<version>
  SHA256SUMS
  SHA256SUMS.asc
  TAFFISH-RELEASE-KEY.asc
LICENSE
vendor/han/LICENSE
licenses/
  SBCL-NOTICES.txt       (macOS)
  LISPWORKS-RUNTIME.txt  (Linux)
skills/reproducible-bioinformatics/
  SKILL.md
  agents/
  assets/
  references/
  scripts/
completion/
  README.md
  bash/
  zsh/
  fish/
vim-highlight/
  README.md
  syntax/
  ftdetect/
```

安装器会从 `target/` 自动选择当前主机匹配的二进制，并安装为
`$BIN_DIR/taf`、`$BIN_DIR/taffish` 和 `$BIN_DIR/taffish-mcp`。

默认校验模式是 `--verify auto`：

- 官方 GitHub 和 Gitee 安装必须在替换命令前，让每个选中二进制匹配
  `SHA256SUMS` 中唯一的条目。
- 清单签名、发布公钥、`gpg` 和 `gpgv` 可用时，安装器还会根据内置的 TAFFISH 发布公钥指纹验证签名。
- 用 `--local` 选择的包或使用标准版本文件名的平台包在 `auto` 模式下要求两份清单，镜像及 `--archive` 同样适用。
  其他自定义归档或显式程序 URL 缺少程序清单时可按未校验状态安装。
- `--verify sha256` 和 `--verify gpg` 会强制对应等级，`--verify none` 是显式退出校验。

平台包校验不覆盖安装脚本本身。如需确认脚本来源，请通过独立可信渠道核实固定标签下的脚本，检查后在本地运行。

安装包包含 `taffish-mcp`。连接 AI 客户端前，请查看 [MCP 模式与配置](../docs/dev/zh-CN/taffish-mcp/usage.md)。

### 发布验签

离线安装单个平台包时，从可信渠道取得安装脚本，将校验文件放在压缩包旁，运行 `sh install-taffish.sh --local --verify gpg`。安装器使用固定的发布公钥指纹验证包外和包内两份清单。

在 macOS 上，`--verify gpg` 验证的是 TAFFISH 发布签名。如果所在机构要求 Apple 代码签名或公证，请在部署前另行核实。

若要独立校验两个已下载的平台包，在包所在目录查看公钥指纹。

```sh
gpg --show-keys --fingerprint TAFFISH-RELEASE-KEY.asc
```

确认文件中只有一个主密钥，且其指纹与可信渠道提供的 TAFFISH 发布指纹 `F863 33E6 0BD6 74F1 59A5  651A B919 3F30 C424 7BB2` 一致，再运行下面整段命令。清单签名通过后才会核对两个压缩包的摘要。Linux 上最后一条命令也可用 `sha256sum -c ARCHIVE-SHA256SUMS`。

```sh
keydir=$(mktemp -d) &&
  gpg --batch --dearmor --output "$keydir/release.gpg" TAFFISH-RELEASE-KEY.asc &&
  gpgv --keyring "$keydir/release.gpg" ARCHIVE-SHA256SUMS.asc ARCHIVE-SHA256SUMS &&
  shasum -a 256 -c ARCHIVE-SHA256SUMS
```

## 安装后的语言

安装的命令内置英文（`en`）和中文（`zh`），无需单独安装语言包。没有已保存偏好时，
默认 `auto` 跟随可识别的系统 locale，并以英文兜底。独立 shell 安装脚本自身仍使用
英文提示。GitHub/Gitee 的选择以及 `github`/`china` 来源配置不决定语言。

将安装的命令加入 `PATH` 后：

```sh
taf config language          # 查看当前语言及可用语言
taf config language zh       # 为当前用户保存中文偏好
taf config language en       # 为当前用户保存英文偏好
taf config language auto     # 恢复跟随系统语言
TAFFISH_LANGUAGE=en taf -h   # 仅本次使用英文，不修改配置
```

运行 `taf config language` 查看当前设置。切换到中文用 `taf config language zh`，
切换到英文用 `taf config language en`。切换语言无需重新安装 TAFFISH 或使用 `--force-config`。

语言偏好也适用于 `taffish --help` 和 `taffish-mcp --help`，不改变生成的 shell 代码或 MCP
协议。管理员可用 `sudo taf config language zh --system` 设置系统默认语言，用户偏好和
环境变量仍有更高优先级。外部语言包为可选项，详见
[语言配置说明](../docs/standards/zh-CN/localization.md)。

## 依赖

安装器需要 macOS/Linux 的标准 POSIX 用户态，包括 `sh`、`tar`、`mktemp`、文件工具、
`awk`、`sed`、`grep`、`tr`、`stat` 和 `id`。官方载荷校验需要 `sha256sum` 或
`shasum`。安装器可用 `curl` 或 `wget` 下载软件包。安装后，`taf` 在线更新索引和按需下载
Catalog 资料需要 `curl`。默认 `auto` 模式下，`gpg` 和 `gpgv` 是
可选签名增强；严格 `--verify gpg` 模式要求两者都存在。

0.13.2 构建的三个命令均内置 Han Lisp 0.5.1。Apple Silicon 版本用关闭 core 压缩支持的 SBCL 2.4.9 构建，
只链接 macOS 系统库，无需 Homebrew 或 `zstd`。Linux 版本用 LispWorks 构建。两个平台的用户均无需另外安装 Lisp 实现。

### Linux 运行条件

x86-64 Linux 平台包中的程序已内嵌进程启动模块。只有[从源码构建](../docs/dev/zh-CN/build-from-source.md)时才需要 C 编译器。

Han Lisp 0.5.1 面向 glibc 2.17 及以上版本。在老旧集群或受限主机上，还需核对内核能力和本地策略。
获取安全随机字节需要 `getrandom`。受监督进程和后台进程的启动需要支持文件封印的 `memfd_create`，
能访问 `/proc/self/fd`，且系统允许加载内嵌模块。发行版可能将这些功能移植到旧内核，
仅凭版本号无法判定兼容性。详见 [Han Linux 兼容说明](../vendor/han/docs/upgrade-0.5.zh-CN.md)。

在共享或受限主机上，请用实际使用 TAFFISH 的账户试一下所需操作，例如[查询已安装 App 的参数](../docs/dev/zh-CN/taffish-mcp/usage.md#三种用法)或预览一次调用。仅凭 `--version` 正常返回，无法确认主机允许启动这些检查所需的进程。

在精简 Linux 镜像中使用 `taf run` 时，建议提供独立的 GNU Coreutils 命令。若 `mktemp` 是指向 BusyBox 的软链接，解析链接后可能丢失命令名，导致临时目录创建失败。

## 默认路径和 scope

| Scope | 核心命令目录 | taf-app 命令目录 | TAFFISH home |
| --- | --- | --- | --- |
| user | `~/.local/bin` | `~/.local/share/taffish/bin` | `~/.local/share/taffish` |
| system | `/usr/local/bin` | `/usr/local/bin` | `/opt/taffish` |

安装核心命令时选择的范围仅对本次安装有效。后续支持范围选项的 `taf` 命令仍默认使用个人范围。查看和维护系统范围的内容时，请显式加上 `--system`。

```sh
sudo taf update --system
taf search --system fastqc
sudo taf install --system fastqc
taf list --system
```

### PATH

标准个人安装在交互终端中按需设置 `PATH`。当核心命令或个人 App 的目录缺失时，安装器根据 `$SHELL` 选择启动文件，追加一次路径设置。打开新终端后生效。当前终端可使用下方的命令。

- Zsh 使用 `~/.zshrc`。如果 `ZDOTDIR` 指向其他目录，请手动设置。
- Bash 使用 `~/.bashrc`，并按 `~/.bash_profile`、`~/.bash_login`、`~/.profile` 的顺序选择第一个已有的登录配置。若均不存在，macOS 使用 `~/.bash_profile`，Linux 使用 `~/.profile`。
- 全局安装、自定义目录、无法识别的 Shell 或启动文件为符号链接时，请在实际使用命令的账户下手动设置。标准输出未连接终端或 `CI` 非空时，默认跳过修改。

`--no-modify-path` 保留已有设置，跳过本次及以后对同一 TAFFISH 数据目录的自动配置。偏好记录在 `<TAFFISH_HOME>/.path-disabled` 中。`--modify-path` 重新允许设置，可用于非交互安装。要撤销安装器添加的设置，请在相应启动文件中核对并仅移除 `# >>> TAFFISH PATH >>>` 至 `# <<< TAFFISH PATH <<<` 的完整段落，并在重装时使用 `--no-modify-path`。请保留自己的改动。

**在当前 Bash 或 Zsh 中手动设置。** 如果核心命令和 App 都装在默认个人目录，使用下面这行。

```sh
export PATH="$HOME/.local/bin:$HOME/.local/share/taffish/bin:$PATH"
```

如果核心命令全局安装，app 通过 `taf install --user` 安装，请将个人 app 的命令目录和全局命令目录依次放在 `PATH` 开头。

```sh
export PATH="$HOME/.local/share/taffish/bin:/usr/local/bin:$PATH"
```

运行 `command -v taf` 核对实际路径。全局安装应指向 `/usr/local/bin/taf`。如果仍在使用 `$HOME/.local/bin` 中的旧版，请检查 shell 配置文件中 `PATH` 的目录顺序，再打开新终端核对。

**共享访问。** 使用 `--system` 时，安装器以 `022` 掩码创建命令目录、数据目录、共享子目录和缺失的上级目录，通常权限为 `0755`，关闭 Skill 时也相同。默认保留已有目录的权限，对可能受限的路径发出警告。请与管理员核对具体路径。管理员安装成功后，仍需用普通账户检查能否逐级进入目录、运行三条命令、访问共享 App 和所需的 Skill 链接。

共享服务器使用 Apptainer 时，首次缓存 SIF 镜像需要可写目录。新建的系统 SIF 目录由管理员管理，权限为 `0755`，已有目录保留原权限。管理员可用 `sudo` 预先缓存常用镜像，用户也可以使用个人缓存。仅在可信服务器上需要允许多人写入缓存时，才显式开启以下选项。

```sh
(f=$(mktemp) && trap 'rm -f "$f"' EXIT && curl -fsSL -o "$f" https://raw.githubusercontent.com/taffish/taffish/main/install/install-taffish.sh && sudo sh "$f" --system --shared-sif-cache)
```

`--shared-sif-cache` 只把 `<TAFFISH_HOME>/images/sif` 设置并验证为准确的 `1777`，
不会递归修改 `/opt/taffish`。等价长形式为 `--sif-cache-policy shared`。

安装器和 `taf` 共用以下路径设置。

```text
TAFFISH_USER_HOME
TAFFISH_SYSTEM_HOME
TAFFISH_SYSTEM_BIN_DIR
```

使用 `--prefix DIR` 时，核心命令装到 `DIR/bin`，TAFFISH 数据目录为 `DIR/share/taffish`。可用 `--bin-dir` 和 `--taffish-home` 分别覆盖这两个路径。三个选项对应的环境变量 `TAFFISH_INSTALL_PREFIX`、`TAFFISH_INSTALL_BIN_DIR` 和 `TAFFISH_INSTALL_HOME` 仅供安装器使用。自定义路径时，默认[安装 Skill 但不创建链接](#agent-skill)。请将核心命令目录加入 `PATH`，并为后续的 `taf` 命令配置相同的路径。

- 个人范围下，将 `TAFFISH_USER_HOME` 设为选定的用户数据目录，并将 `$TAFFISH_USER_HOME/bin` 加入 `PATH`。单独修改核心命令目录不会改变个人 app 目录。
- 系统范围下，请让管理员和用户都将 `TAFFISH_SYSTEM_HOME` 和 `TAFFISH_SYSTEM_BIN_DIR` 设为选定的系统路径。

例如，个人安装时若使用 `--prefix "$HOME/tools/taffish"`，请在 Bash 或 Zsh 中设置路径并核对生效目录。若要在新终端继续使用，请将两行 `export` 写入自己的启动文件。

```sh
export TAFFISH_USER_HOME="$HOME/tools/taffish/share/taffish"
export PATH="$HOME/tools/taffish/bin:$TAFFISH_USER_HOME/bin:$PATH"
taf config path --user
```

路径含中文等非 ASCII 字符时，请使用 UTF-8 区域设置。在 Linux 的纯 `C` 区域设置下，用 LispWorks 构建的程序可能读不到环境变量中的这类路径，转而使用默认目录。向自定义目录写入前，请在同一环境中运行 `taf config path --user` 或 `taf config path --system`，确认当前范围的 `config.toml` 路径位于预期目录下。[数据目录规范](../docs/standards/zh-CN/system-home-spec.md#home-路径)

## Agent Skill

从 0.13 系列起，在线或离线安装通过校验的平台包时，安装器默认将一份 [Reproducible Bioinformatics](../skills/reproducible-bioinformatics/SKILL.md) 放在 `<TAFFISH_HOME>/share/skills/reproducible-bioinformatics/`。按标准路径安装时，安装器会在所选范围的下列目录中创建指向该副本的 `reproducible-bioinformatics` 符号链接，即使客户端尚未安装。用 `--dry-run` 预览具体路径。

| 范围 | 通用目录 | 客户端目录 |
| --- | --- | --- |
| 个人 | `~/.agents/skills` | `~/.claude/skills` |
| 系统，Linux | `/etc/agents/skills` | `/etc/codex/skills`、`/etc/claude-code/.claude/skills`、`/etc/opencode/skills` |
| 系统，macOS | `/etc/agents/skills` | `/etc/codex/skills`、`/Library/Application Support/ClaudeCode/.claude/skills`、`/Library/Application Support/opencode/skills` |

各客户端自行决定扫描哪些位置。系统安装不进入各用户的个人目录。安装器会保留名为 `taffish` 的旧 Skill 入口。

**安装后检查。** 如果 AI 客户端已经打开且会扫描该位置，请刷新 Skill 列表或重启客户端。核对实际加载的路径，尤其是同时看到新旧名称或个人与系统入口时。仅凭链接数无法确认客户端已发现或加载 Skill，也无法确认 MCP 查询成功。

安装器保留客户端原有的 MCP 配置。升级后请逐条重连，调用 `taffish_get_version` 并指定 `includeIdentity=true`。系统安装还要传 `scope=system`。对照 `identity.disk_sha256` 与 `identity.receipt_mcp_sha256`。另一个字段 `receipt_sha256` 对应收据文件本身。可按需[配对管理和运行连接](../docs/dev/zh-CN/taffish-mcp/usage.md#在同一对话准备和运行)。运行前先用 `taffish_check_execution` 检查条件。仅缺少执行器配置或本地镜像时无需重新安装 TAFFISH。获准使用 Shell 时，Skill 可用调用者身份启动 `taffish-mcp`，系统安装也一样。服务沿用启动环境的 `TAFFISH_MCP_MODE`，0.13.2 默认为 `classic`，允许管理写入，关闭执行功能。请分别核对 Skill 和已注册客户端连接的[实际服务模式](../docs/dev/zh-CN/taffish-mcp/usage.md)。修改前仍需获得授权。

| 选项 | 本次安装的行为 |
| --- | --- |
| `--skill-links all` | 创建对应范围的全部链接。标准路径默认采用此方式。 |
| `--skill-links detected` | 创建通用链接。仅当 `~/.claude`、`/etc/codex` 等对应客户端父目录已存在时，才在其中建立链接。 |
| `--skill-links none` | 安装或更新受管副本，不创建链接。指定 `--prefix`、自定义命令或数据目录及对应环境变量时默认采用此方式。 |
| `--no-skill` | 跳过安装或更新 Skill，并在 `<TAFFISH_HOME>/.skill-disabled` 中记住选择。 |
| `--with-skill` | 重新启用安装并补齐缺失链接。未指定链接模式时使用 `all`。 |

用过 `--no-skill` 后，显式指定任一 `--skill-links` 模式（包括 `none`）都会重新启用部署。链接模式仅本次有效。`--no-skill` 不能与 `--with-skill` 或 `--skill-links` 同用。

**安装器会保留已有链接。** 使用 `--skill-links none` 时，客户端仍可通过原有链接读到更新后的受管副本。使用 `--no-skill` 时，客户端仍可能找到旧副本。

**版本兼容。** 使用 0.13 之前的包、单独下载的程序、非标准归档或 `--verify none`，以及 root 以个人范围安装时，安装器都会跳过 Skill 部署。此时显式要求部署会报错。校验 0.13 系列及以后的标准平台包时，即使指定 `--no-skill`，包中的 Skill 文件也必须完整。升级请使用目标版本的安装器。原版 v0.13.0 脚本只识别 0.13.0 包内的 Skill。

分别下载三个程序时，安装成功后仍会记住显式指定的 `--no-skill`。以后在同一 TAFFISH 数据目录安装标准平台包时，安装器会继续跳过 Skill。需要恢复时，请在安装标准包时加 `--with-skill`。预演或校验失败都不会改变原有选择。

**回退版本后。** 已有链接仍可能启动旧服务。例如，0.12.0 不报告服务模式。如果要求使用 `readonly` 连接，请先[核实模式和可用工具](../docs/dev/zh-CN/taffish-mcp/usage.md#直接使用随包-skill)，无法确认时停用该连接。

**更新与恢复。** 沿用原安装范围和路径，加 `--dry-run` 查看计划安装的副本、跳过的链接及冲突。若当前账户无法读取系统安装记录，请管理员核对预览结果。安装结束后检查成功的链接数和警告。默认情况下，Skill 冲突可能只产生警告，核心命令仍可安装成功。显式要求安装时，若部署或创建所需链接失败，即使核心命令已装好，安装器也会返回非零状态。

- 安装器用 `<TAFFISH_HOME>/.skill-install-record` 核对受管副本。`<TAFFISH_HOME>/share/skills/.taffish-local` 记录本机程序路径和安装范围，请仅保留在本机。
- 普通升级会尊重手动移除过的链接。重装时加 `--with-skill` 可恢复缺失链接。如果只缺少整个 `reproducible-bioinformatics/` 目录，且安装记录、绑定和父目录均与原安装相符，同一选项也可恢复该目录。
- 副本被修改、文件部分缺失、`share/skills/` 下有其他内容或发现入口冲突时，即使使用 `--force` 也会保留原状。请先备份自定义内容，核对提示中的路径，将受管文件恢复至记录中的状态，或改用单独的 TAFFISH 数据目录。其他 Skill 和客户端目录原样保留。

**移除。** 用 `readlink` 逐项核对，只断开指向本次安装的链接。如需彻底移除，再仅删除确认属于该安装的 Skill 副本、本机绑定和安装记录。希望后续升级继续跳过部署时，请保留禁用标记。请勿为恢复安装而删除整个 `share/skills/` 目录。

## 安装入口

在 Bash 或 Zsh 中选择一条命令。安装脚本会先下载至临时文件，仅在 `curl` 成功后才执行，退出时清理临时文件。自动化安装遇到非零退出状态时请停止后续步骤。直接使用 `curl | sh` 可能掩盖下载失败或执行不完整的脚本。

**在 Linux 上**，若包内附有[第 2 版运行时条款](#运行时许可)，安装或使用 TAFFISH 即表示接受条款。请先阅读所选包的条款，仅在同意且有权接受时继续。旧包可能需要显式确认。

GitHub 个人安装

```sh
(f=$(mktemp) && trap 'rm -f "$f"' EXIT && curl -fsSL -o "$f" https://raw.githubusercontent.com/taffish/taffish/main/install/install-taffish.sh && sh "$f" --user)
```

Gitee 个人安装

```sh
(f=$(mktemp) && trap 'rm -f "$f"' EXIT && curl -fsSL -o "$f" https://gitee.com/taffish-org/taffish/raw/main/install/install-taffish.gitee.sh && sh "$f" --user)
```

固定版本时，请使用与平台包同一标签的安装脚本。以下示例要求所选下载源已提供 `v0.13.2` 标签和对应平台包。

```sh
(f=$(mktemp) && trap 'rm -f "$f"' EXIT && curl -fsSL -o "$f" https://raw.githubusercontent.com/taffish/taffish/v0.13.2/install/install-taffish.sh && sh "$f" --version 0.13.2 --user)
```

Gitee 对应的命令使用相同的版本标签。

```sh
(f=$(mktemp) && trap 'rm -f "$f"' EXIT && curl -fsSL -o "$f" https://gitee.com/taffish-org/taffish/raw/v0.13.2/install/install-taffish.gitee.sh && sh "$f" --version 0.13.2 --user)
```

离线安装 0.11.0 时使用同一标签的原版脚本和源码归档。在 macOS 上，如果 Gitee 要求登录才能下载旧版的单个大文件，可以改用 Gitee 的标签归档。[0.11.0 离线安装说明](https://github.com/taffish/taffish/blob/v0.11.0/README-CN.md#本地或离线安装)

```sh
(
  installer=$(mktemp "${TMPDIR:-/tmp}/taffish-install.XXXXXXXX") || exit 1
  trap 'rm -f "$installer"' EXIT
  curl -fsSL -o "$installer" https://gitee.com/taffish-org/taffish/raw/v0.11.0/install/install-taffish.gitee.sh &&
    sh "$installer" --user --version 0.11.0 --verify gpg \
      --url https://gitee.com/taffish-org/taffish/repository/archive/v0.11.0.tar.gz
)
```

显式 bundle URL：

```sh
sh install/install-taffish.sh --user --url https://example.org/taffish.tar.gz
```

GitHub 安装器默认使用 `taffish/taffish`，Gitee 安装器默认使用 `taffish-org/taffish`。
手动切换站点时一并指定 `--provider` 和 `--repo`。自定义镜像可用 `--raw-base-url` 指定固定标签根地址。
`--os` 和 `--arch` 可指定平台。默认下载模式下，`--share-url` 可单独指定补全和 Vim
文件的归档。显式 `--archive`、`--url` 使用所选安装包内的配套文件。
未指定安装包时，传入 `--taf-url`、`--taffish-url`、`--taffish-mcp-url` 中任一选项就会
逐个下载程序。其余程序也需提供 URL，或指定仍提供其余裸程序的 `--raw-base-url` 镜像。
在这种模式下，安装器拒绝 `--show-runtime-license`，不会提示接受运行时条款，
也不会在收据中写入运行时许可字段。

## 运行时许可

官方包包含 TAFFISH 的 Apache 2.0 许可、Han 的 MIT 许可，以及对应平台的运行时文本。
安装后位于 `<TAFFISH_HOME>/share/licenses/`，文件名为 `TAFFISH-LICENSE.txt`、
`HAN-LICENSE.txt`，以及 `SBCL-NOTICES.txt` 或 `LISPWORKS-RUNTIME.txt`。

macOS 的 SBCL 文件保留相关组件的版权和许可声明。Linux 文件说明三个程序所含
LispWorks 专有运行时的使用条款。Professional 版允许应用交付，用户运行 TAFFISH
无需另行购买或安装 LispWorks。TAFFISH 源码和独立开源组件分别适用各自许可。
[SBCL 声明](../licenses/SBCL-NOTICES.txt) · [Linux 运行时条款](../licenses/LISPWORKS-RUNTIME.txt)

若本地安装包附有运行时许可文本，可在安装前查看。

```sh
sh install/install-taffish.sh --local --show-runtime-license
```

该命令先验证所选包及其中程序的摘要，再显示运行时文本并退出；显示过程中不会运行
待安装程序或写入安装目录。可加 `--verify gpg` 严格验签。在线查看时去掉
`--local`，版本、下载来源及验证选项照常生效。

在 Linux 上安装、重装或升级时，安装器根据所选包内的 `licenses/LISPWORKS-RUNTIME.txt` 判断接受方式。仅凭 TAFFISH 版本号无法确定条款版本。

- **`TAFFISH-LW-RUNTIME-2`。安装或使用 TAFFISH 即表示接受条款。** 如不同意，请勿安装或使用。安装器会在安装前提示，不读取终端输入。已有脚本可保留 `--accept-runtime-license`。
- **`TAFFISH-LW-RUNTIME-1`（含 0.12.0）或无法识别的条款。** 未传入 `--accept-runtime-license` 时，安装器会在控制终端显示条款，要求输入 `yes`。输入其他内容或遇到文件结束符都会停止安装。没有控制终端时必须传入 `--accept-runtime-license`。请先阅读包内条款，仅在同意且有权接受时使用该选项。

例如，自动安装本地 0.12.0 包前，先用 `--local --version 0.12.0 --show-runtime-license` 查看其条款。同意后再运行以下命令。

```sh
sh install/install-taffish.sh --local --version 0.12.0 --accept-runtime-license
```

这类 Linux 包的安装收据记录 `runtime_license_file`、`runtime_license_sha256` 和 `runtime_license_acceptance`。最后一项在第 2 版下默认为 `installation`，显式传参时为 `flag`，在终端输入 `yes` 时为 `terminal`。

共享安装应安排使用者阅读并接受条款，或由具有相应授权的管理员代为接受。macOS 会忽略 `--accept-runtime-license`，仍可使用 `--show-runtime-license` 查看 SBCL 声明。

## 常用选项

```text
--user
--system
--no-modify-path
--modify-path
--verbose
--no-skill
--with-skill
--skill-links all|detected|none
--prefix DIR
--version VERSION
--local
--archive FILE
--url URL
--bin-dir DIR
--taffish-home DIR
--provider github|gitee
--raw-base-url URL
--verify auto|sha256|gpg|none
--show-runtime-license
--accept-runtime-license
--checksum-file FILE / --checksum-url URL
--signature-file FILE / --signature-url URL
--release-key-file FILE / --release-key-url URL
--retry COUNT
--connect-timeout SEC
--config-profile github|china|none
--force-config
--force
--sif-cache-policy auto|private|admin|shared
--shared-sif-cache
--dry-run
--os OS
--arch ARCH
--no-update
--no-doctor
```

用 `--dry-run` 预览目标范围和路径、收据中的版本、下载源、校验方式、SIF 策略、Skill、PATH、配置、目录初始化和索引更新。预演不会联网或写文件。安装时仍需核对实际文件。用 `--verbose` 查看详细的校验记录、路径和安装后命令输出。预演的 `action` 根据所选数据目录中同一范围的收据区分安装、同版重装和版本变更。它不会自动切换安装范围。

**配置与下载源。** GitHub 入口默认沿用内置设置或已有配置。Gitee 入口在缺少 `config.toml` 时用 `china` 方案创建它。切换下载站点不会覆盖已有配置。运行 `taf config` 查看合并后的设置，另请检查环境变量 `TAFFISH_INDEX_URL` 是否覆盖了 `taf update` 的索引地址。

- `--config-profile github` 或 `--config-profile china` 选择初始化方案。已有可用的普通配置文件时，保留原文件并跳过初始化（`config=skipped`）。如果配置检查失败或路径指向符号链接等非普通文件，安装器保留原状并报告 `config=warning`。请核对文件路径和相应范围的 `taf config` 输出。
- `--config-profile none` 跳过初始化。此时 `--force-config` 不生效。
- 如需重置，请先备份配置，再同时指定方案和 `--force-config`。例如 `--config-profile china --force-config` 会用国内方案替换整个文件，包括自定义项。
- `--force` 允许替换身份不明的同名命令，不能重置配置。

安装器在解包前检查归档路径和文件类型，锁定选定的 TAFFISH 数据目录，并用 `--version` 检查待安装的程序。安装器将已有命令与待装程序逐字节比较，或与同一范围的安装收据核对摘要。旧安装没有收据时，可运行已有命令的 `--version` 核对命令全名和版本格式。无法确认身份的同名命令会保留。请先核对冲突路径并备份文件，确认需要替换后再用 `--force`。

如果暂存的程序未通过 `--version` 检查，安装器会清理本次暂存的文件，保留原有命令和安装收据。如果随后在替换过程中失败，安装器会尝试恢复原有命令和收据。回退成功后，先解决报错，再沿用原范围和路径重试。若回退不完整，请保留警告中列出的恢复目录，核对命令和收据后再重试。

重装会核对已装程序的文件类型、权限、版本和内容。对于可确认身份但缺少执行权限的程序，沿用原安装范围和路径重装即可恢复。程序内容相同且可正常运行时，仍可能更新收据并执行安装后检查。请用实际使用账户分别核对 `taf --version`、`taffish --version` 和 `taffish-mcp --version`。

成功后，`<TAFFISH_HOME>/install-receipt.toml` 会记录版本、scope、source kind、实际
校验等级、SIF 策略、asset 名和 SHA256。可选字段 `bin_dir` 记录核心命令所在的物理目录。缺少该字段的旧收据仍然有效。安装器不会保存 URL、token、密码或凭据。

标准平台包还记录 `archive_asset`、`archive_sha256` 和 `archive_verification`。
收据的 `verification` 取整包校验和程序校验两者中较低的等级。

已有收据必须是普通文件。无论首次安装还是重复安装，如果收据路径是符号链接，
即使其目标不存在，安装器也会停止。

安装器默认尝试运行 `taf update`，使用 `--local` 或 `--no-update` 时跳过。自动化安装请同时检查退出码和
`post-install: doctor=… config=… update=…` 汇总。每一步均标为 `ok`、`skipped` 或 `warning`。
即使核心安装成功且退出码为 0，初始化或索引更新仍可能失败并给出警告。
如果只有索引更新失败，检查网络后在原 TAFFISH 数据目录和范围内重试 `taf update --user` 或 `taf update --system`。

全局安装时，安装器默认运行 `taf doctor --init --system`，按需运行 `taf config init --system`。联网更新索引时也会显式使用系统范围，运行 `taf update --system`。

安装器不会自动启用命令补全或修改 Vim 配置。可按需[启用命令补全](../completion/README.md)或[配置 Vim](../vim-highlight/README.md)。

## 核对命令路径和安装收据

不同构建可能显示相同的版本号。如果升级时遇到 `refusing to replace non-TAFFISH command`，先查看 shell 实际选中了哪些文件。以下检查不会运行已安装的程序。

```sh
command -v taf
command -v taffish
command -v taffish-mcp
```

三个路径都应指向准备升级的核心命令目录。如果路径与预期不符，先检查命令别名和 `PATH` 中的目录顺序，暂时保留原文件。

本安装器发现 `PATH` 优先命中另一份可执行文件时会提示。以后复查时，用目标 `taf` 的完整路径运行 `doctor --user --json` 或 `doctor --system --json`。支持该诊断的客户端会对照同一范围收据中的 `bin_dir`，用 `core_command_path` 报告已确认的冲突。原版 0.13.0 客户端没有这项诊断。即使没有警告，仍需核对当前 shell 选中的命令。

如果设置过 `TAFFISH`，也请用 `printenv TAFFISH` 检查。App 启动器仅在该变量未设置或为空时，
才从 `PATH` 查找 `taffish`。若它仍指向旧编译器，请更新设置，或运行 `unset TAFFISH`
并移除 shell 启动文件中的旧设置。

下例使用[个人安装的默认路径](#默认路径和-scope)。全局安装时，将 `bin_dir` 改为 `/usr/local/bin`，将 `receipt` 改为 `/opt/taffish/install-receipt.toml`。如果安装时自定义了路径，请使用原来的命令目录和对应 TAFFISH 数据目录中的收据。

```sh
bin_dir="$HOME/.local/bin"
receipt="$HOME/.local/share/taffish/install-receipt.toml"
ls -ld "$bin_dir/taf" "$bin_dir/taffish" "$bin_dir/taffish-mcp" "$receipt"
```

查看每行的第一个字符。三个命令和收据都应是普通文件（`-`）。如果有符号链接（`l`），请先停下来核实路径，必要时联系管理员。计算摘要时读到的是链接目标的内容，安装器还会检查链接本身。如果找不到收据，请先确认原安装路径。早期版本可能没有收据。

确认四个文件都存在且为普通文件后，在同一个 shell 中继续。

```sh
grep -E '^(scope|version|bin_dir|taf_sha256|taffish_sha256|taffish_mcp_sha256) = ' "$receipt"
if command -v sha256sum >/dev/null 2>&1; then
  sha256sum "$bin_dir/taf" "$bin_dir/taffish" "$bin_dir/taffish-mcp"
else
  shasum -a 256 "$bin_dir/taf" "$bin_dir/taffish" "$bin_dir/taffish-mcp"
fi
```

先确认收据中的安装范围 `scope`（`user` 或 `system`）与预期相符，再将三个文件的摘要依次与 `taf_sha256`、`taffish_sha256` 和 `taffish_mcp_sha256` 比较。待安装的平台包请另用[签名清单](#发布验签)核验。

- **三个程序都与收据相符。** 沿用原安装范围和路径，按[升级步骤](#升级和移除)操作。
- **程序来自已知构建，但与收据不符。** 确认三个摘要都与同一个已验签平台包内 `target/SHA256SUMS` 的对应条目一致。完成[升级前的准备](#升级和移除)后，先用 `--local --verify gpg` [重装这个匹配的包](#0120-起的本地安装)，更新收据。沿用原安装范围、路径和 [Skill 选项](#agent-skill)。核对新收据后，再升级到目标构建。
- **无法确认文件来源。** 保留现有命令和收据。可通过 `--prefix` 指定未使用的独立目录安装，或请管理员核查。不要修改收据或用 `--force` 跳过检查。

## 测试安装器

修改安装器后，按 [CI 工作流](../.github/workflows/ci.yml)中的 **Check installer scripts** 步骤检查。运行 `install/generate-installers.sh --check`，再对生成器、模板和两份生成的安装脚本分别运行 `sh -n` 和 `shellcheck -s sh`。对两份生成的安装脚本还要运行 `bash -n`。

仓库中备有签名平台包时，请以**普通账户**运行下列命令。[准备脚本](../test/ci-release-payloads.sh)会核验整包与 macOS 分片，再在临时目录里检查自定义前缀和个人安装的默认 Skill 链接。root 以个人范围安装时会跳过 Skill。Linux 上请先阅读[运行时条款](#运行时许可)，仅在同意且有权接受时运行。验收 0.13.2 时，脚本用自定义前缀测试默认接受方式，再用 Gitee 安装器加 `--accept-runtime-license` 测试个人安装。

```sh
scratch=$(mktemp -d) &&
  bash test/ci-release-payloads.sh "$scratch/release" &&
  ./test/run-tests.sh --target-dir "$scratch/release/target" --filter installer/
```

安装器测试覆盖测试夹具契约、模板漂移和 dry-run、checksum 与 GPG 校验、checksum 失败、危险 archive、
raw/custom URL、冲突与锁、事务回滚、配置保留、命令路径冲突、安装后警告、幂等二进制替换和 SIF 权限。
另可运行 `python3 -IB test/installer/platform-packages.py`，检查平台包、Skill 和交互终端中的 PATH 设置。
测试只使用隔离临时目录和本地 fixture，不会访问 GitHub/Gitee，也不会写入真实 TAFFISH home。

独立 GPG 用例原样使用完整官方 manifest 和签名，搭配当前平台的二进制，验证严格和
自动模式的 GPG 成功路径，并检查篡改材料、错误公钥、严格模式缺失签名或公钥时拒绝安装。
失败不能修改新目标目录或已有安装。

该用例需要 `gpg`、`gpgv` 和与二进制匹配的正式签名材料。缺少工具或材料，或显式选择了
未签名的本地构建时，输出 `[SKIP]`、原因和独立计数；无效正式载荷必须失败，不能跳过。
发布前应要求 GPG 用例实际通过（全部跳过的运行返回失败）：

```sh
./test/run-tests.sh --target-dir "$scratch/release/target" --filter installer/gpg-verification
```

同时仍须独立验证最终 manifest 和签名。先决条件和覆盖边界详见
[外部测试指南](../test/README.md)。

不带后缀的本地构建可以显式选择：

```sh
./test/run-tests.sh \
  --taf ./target/taf \
  --taffish ./target/taffish \
  --taffish-mcp ./target/taffish-mcp \
  --filter installer/
```

普通用户运行会覆盖 user 安装和未授权 system 写入拒绝。管理员 `0755` 与 sticky `1777`
分支需要额外 root 测试，但仍只使用测试临时目录：

```sh
sudo ./test/run-tests.sh \
  --target-dir "$scratch/release/target" \
  --filter installer/system-permissions
```

installer 子集需要在 macOS 和 Linux 两个 release 平台运行；发布前还应运行不带 filter
的完整 delivered-binary 测试。

## 升级和移除

**从 0.13.1 升级到 0.13.2。** 在 Linux 上用旧版 `taf build` 前，请备份含非 ASCII 文本的
Flow 配置。若 `taffish.toml` 已被旧版截断，请从可靠副本恢复。

请同时升级三个核心命令。标准 App 启动器在每次调用时编译，
无需重建。若设置了 `TAFFISH`，确认它指向新版编译器，否则检查 `PATH` 中的 `taffish`。
要让以前导出的 shell 脚本采用[新的镜像拉取行为](../docs/standards/zh-CN/runtime-container-spec.md#镜像拉取)，
请从 TAF 源文件重新生成脚本。若使用 `taf run -b` 或 `--backend`，请核对
[Flow 后端选择规则](../docs/standards/zh-CN/runtime-container-spec.md#后端选择)。

**从 0.13.0 升级到 0.13.1。** 如需指定 0.13.1，请[将安装器和平台包固定到该版本](#安装入口)，以便同步更新随包 Skill。默认保留已有配置，标准个人安装会按需补齐 [PATH](#path)。若自行管理启动文件，请加 `--no-modify-path`。

**升级或回退前，先暂停历史记录写入。** 请停止向同一历史文件写入的所有进程和后台任务，即使它们使用不同的 TAFFISH 数据目录。

- `taf history --path` 显示默认文件，即用户 TAFFISH 数据目录下的 `logs/history.jsonl`。请另行核对 app 命令封装的运行环境。如果 `TAF_HISTORY_FILE` 非空，封装脚本会写入指定路径，`taf history` 仍使用默认文件。
- 逐一核对历史文件的完整路径，以及在文件名后加 `.lock` 得到的同目录锁文件（如 `history.jsonl.lock`）。Han Lisp 0.5.0 修正了 SBCL 追加文件和加锁时对字面文件名的处理。如果目录名或文件名含方括号或反斜杠，请检查是否另有名称经过转义的副本。如有两份，请保留并备份两份，确认应使用的路径后再恢复写入。遇到超时请勿直接删锁或合并目录。[历史文件位置](../docs/standards/zh-CN/history-spec.md#文件位置) · [迁移说明](../vendor/han/docs/upgrade-0.5.zh-CN.md)

**从 0.12.0 升级时，检查个人 app 的启动器。** 如果用户 TAFFISH 数据目录下的 `bin` 是指向该目录之外的符号链接，请先迁移启动器，再用 0.13.2 管理 app。在同一用户数据目录内新建专用目录，避开 TAFFISH 管理的数据子目录。对照原有的 `install.json` 记录找出本次安装的带版本启动器和默认启动器。只复制其中的普通文件，并保留可执行权限。将链接指向新目录，并通过链接核对带版本命令和默认命令。核对完成前请保留原文件。[启动器路径与旧安装记录](../docs/standards/zh-CN/install-metadata-spec.md#command-alias-刷新)

**升级三个核心命令。** 使用新版安装器，沿用原来的安装范围和路径。先加 `--dry-run` 预览安装计划，确认后去掉该选项执行。离线升级时，用 `--local` 选择同版平台包。如果安装器拒绝替换命令，请先[核对路径和收据](#核对命令路径和安装收据)。

macOS 用户从 0.11.0 的 SBCL 构建升级时，请保留 Homebrew 的 `zstd`，直到安装器识别完旧命令并完成升级。
分别执行 `taf --version`、`taffish --version` 和 `taffish-mcp --version`，确认三个命令均报告本次安装的版本。

**更新[随包 Skill](#agent-skill)。** 使用同一安装器，每次升级时重新指定所需的 `--skill-links` 模式。若要沿用此前的 `--no-skill` 选择，请省略所有 Skill 选项。`taf update` 和 `taf upgrade` 都不会更新 Skill。

**单独维护 Hub app。** 先运行 `taf update` 刷新索引并核验可选的参数库清单。TAFFISH 按需获取单个版本的参数资料。默认使用个人范围。维护系统安装的 app 时，在更新索引、预览和执行命令中都加上 `--system`，执行写入操作的账号须有相应权限。

| 操作 | 预览 | 执行 |
| --- | --- | --- |
| 仅更新一个已安装版本的参数资料 | `taf upgrade --interfaces APP VERSION` | `taf upgrade --interfaces APP VERSION --yes` |
| 仅更新全部已安装版本的参数资料 | `taf upgrade --interfaces --all-installed` | `taf upgrade --interfaces --all-installed --yes` |
| 修复一个已安装版本及其参数资料 | `taf install APP VERSION --repair --dry-run` | `taf install APP VERSION --repair` |
| 修复全部已安装版本，包括历史版本 | `taf install --all-installed --repair` | `taf install --all-installed --repair --yes` |
| 升级可更新的 Hub app | `taf upgrade` | `taf upgrade --yes` |

`VERSION` 按[完整版本选择规则](../docs/standards/zh-CN/hub-index-spec.md#version-id)填写，例如 `0.12.1-r1`。指定完整版本时，开头的一个小写 `v` 会被当作标签前缀。要选中已安装的 `v0.1.0-r1`，请传 `vv0.1.0-r1`。传 `v0.1.0-r1` 会选中 `0.1.0-r1`。已安装的 ID 若以短横线开头，如 `-2.4-r1`，请传 `v-2.4-r1`。实际修改前请核对预览中的版本 ID。

修复时可以补齐或更新参数资料，健康的 app 无需重建。批量执行前请先核对受阻项目。[App 维护说明](../docs/dev/zh-CN/taf-core/hub-maintenance.md)

手动卸载时，可按 [PATH 说明](#path)撤销安装器添加的启动设置。

删除目标目录之前先移除 [Skill 链接](#agent-skill)。目前没有专门的核心卸载器。先按原范围卸载不再使用的 app，备份自定义的 `config.toml`。确认无需保留任何 app、索引、日志或镜像缓存后，才可移除三个核心命令文件和对应的 TAFFISH 数据目录。

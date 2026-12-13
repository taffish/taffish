# TAFFISH 安装器

[English](README.md)

这个目录保存 TAFFISH 二进制 release 使用的 POSIX `sh` 安装器。

## 文件

- `install-taffish.template.sh`：唯一 canonical POSIX `sh` 实现。
- `generate-installers.sh`：生成并检查 provider-specific 脚本。
- `install-taffish.sh`：GitHub 安装器。
- `install-taffish.gitee.sh`：Gitee/中国地区 raw 安装器。

不要分别编辑两个生成脚本。修改模板后运行：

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
| x86-64 Linux | `taffish-<version>-linux-amd64.tar.gz` | `tar` 和 `gzip` |

默认 Gitee/macOS 下载使用同目录的 `.tar.xz.parts` 清单和每片最多 8 MiB 的 `.part-aa`、`.part-ab` 等文件，安装器自动按顺序合并成上表中的完整包，再校验、验签和解包。安装命令不变；缺片或校验失败时停止，不回退到 GitHub。GitHub、Linux 和显式 `--url` 仍下载完整包。分片规则用于适配 [Gitee 大于 10 MB 的 raw 文件需要认证的限制](https://help.gitee.com/repository/file-operate/raw#认证)。

### 0.12.0 起的本地安装

本地安装使用完整平台包，不直接读取分片清单。若手动下载了 Gitee 分片，先按 `.parts` 清单中的顺序拼回标准包名；保留相邻的原包校验清单、签名和公钥，再执行本地安装。

<details>
<summary>手动合并 macOS 分片</summary>

将同一版本的全部分片、分片清单、安装器和三个验签文件放入空目录。

```sh
export LC_ALL=C
archive=taffish-0.13.0-darwin-arm64.tar.xz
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

在离线机器上，可把同版安装脚本和平台包放在一起。包旁需保留
`ARCHIVE-SHA256SUMS`、`ARCHIVE-SHA256SUMS.asc` 和 `TAFFISH-RELEASE-KEY.asc`。
运行 `sh install-taffish.sh --local --verify gpg` 即可要求严格验签。
如果把包移到了其他目录或改了文件名，可显式选择：

```sh
sh install-taffish.sh --local --archive /path/to/my-package --verify gpg
```

指定的文件优先于自动查找。即使本地文件已改名，安装器也按所选版本和平台在官方清单中的原始条目校验。
要选择安装器默认版本以外的版本，可加 `--version`。传统或自定义归档仍可单独用 `--archive FILE` 安装。

联网时也可以给 `--url` 传入具有标准文件名的平台包 URL，从同一目录取包和相邻校验文件。
解包前用 `ARCHIVE-SHA256SUMS` 核对整包，安装前用包内 `target/SHA256SUMS` 逐个核对
三个程序。`--verify gpg` 要求两份清单都通过固定发布公钥的签名验证。
`--checksum-*`、`--signature-*` 用于覆盖包内程序的校验材料。包外清单、签名和公钥见
0.13.0 发布副本中的 `target/packages-0.13.0/`。维护者制作安装包的步骤见
[源码构建指南](../docs/dev/zh-CN/build-from-source.md)。

包中程序及配套文件的布局如下。

```text
target/
  taf-<os>-<arch>-<version>
  taffish-<os>-<arch>-<version>
  taffish-mcp-<os>-<arch>-<version>
  SHA256SUMS
  SHA256SUMS.asc
  TAFFISH-RELEASE-KEY.asc
completion/
  bash/
  zsh/
  fish/
vim-highlight/
  syntax/
  ftdetect/
```

安装器会从 `target/` 自动选择当前主机匹配的二进制，并安装为
`$BIN_DIR/taf`、`$BIN_DIR/taffish` 和 `$BIN_DIR/taffish-mcp`。

默认校验模式是 `--verify auto`：

- 官方 GitHub 和 Gitee 安装必须在替换命令前，让每个选中二进制匹配
  `SHA256SUMS` 中唯一的条目；
- signed manifest、release key、`gpg` 和 `gpgv` 可用时，还会根据内置 TAFFISH
  release-key fingerprint 校验签名；
- 用 `--local` 选择的包或使用标准版本文件名的平台包在 `auto` 模式下要求两份清单，镜像及 `--archive` 同样适用。
  其他自定义归档或显式程序 URL 缺少程序清单时可按未校验状态安装；
- `--verify sha256` 和 `--verify gpg` 会强制对应等级，`--verify none` 是显式退出校验。

通过 `curl | sh` 获取的安装器脚本本身不会被 payload checksum 独立认证。高安全
bootstrap 应先从独立可信渠道获取并检查 fixed-tag 安装器，再在本地运行。二进制载荷
仍会在安装前完成上述校验。

### 发布验签

离线安装单个平台包时，从可信渠道取得安装脚本，将校验文件放在压缩包旁，运行 `sh install-taffish.sh --local --verify gpg`。安装器使用固定的发布公钥指纹验证包外和包内两份清单。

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

该偏好也适用于 `taffish --help` 和 `taffish-mcp --help`，不改变生成的 shell 或 MCP
协议。管理员可用 `sudo taf config language zh --system` 设置系统默认值；用户偏好和
环境变量仍有更高优先级。普通重复安装保留已有配置；`--force-config` 会显式替换配置，
切换语言不需要使用它。外部语言包是可选能力，详见
[语言配置说明](../docs/standards/zh-CN/localization.md)。

## 依赖

安装器需要 macOS/Linux 的标准 POSIX 用户态，包括 `sh`、`tar`、`mktemp`、文件工具、
`awk`、`sed`、`grep`、`tr`、`stat` 和 `id`。官方载荷校验需要 `sha256sum` 或
`shasum`；在线来源需要 `curl` 或 `wget`。默认 `auto` 模式下，`gpg` 和 `gpgv` 是
可选签名增强；严格 `--verify gpg` 模式要求两者都存在。

0.13.0 构建的三个命令均内置 Han Lisp 0.5.0。Apple Silicon 版本用关闭 core 压缩支持的 SBCL 2.4.9 构建，
只链接 macOS 系统库，无需 Homebrew 或 `zstd`。Linux 版本用 LispWorks 构建。两个平台的用户均无需另外安装 Lisp 实现。

## 默认路径和 scope

| Scope | 核心命令目录 | taf-app 命令目录 | TAFFISH home |
| --- | --- | --- | --- |
| user | `~/.local/bin` | `~/.local/share/taffish/bin` | `~/.local/share/taffish` |
| system | `/usr/local/bin` | `/usr/local/bin` | `/opt/taffish` |

安装器 scope 不会成为后续 CLI 的持久默认值。维护 system state 时仍要显式使用
`--system`：

```sh
sudo taf update --system
taf search --system fastqc
sudo taf install --system fastqc
taf list --system
```

user 安装需要把两个用户命令目录加入 `PATH`：

```sh
export PATH="$HOME/.local/bin:$HOME/.local/share/taffish/bin:$PATH"
```

共享服务器使用 Apptainer 时，新建的 system SIF 目录采用管理员管理的 `0755`，已有
目录保留当前权限。普通安装不会把 cache 开放给所有用户写入。只有可信服务器确实需要
sticky shared cache 时才使用：

```sh
curl -fsSL https://raw.githubusercontent.com/taffish/taffish/main/install/install-taffish.sh \
  | sudo sh -s -- --system --shared-sif-cache
```

`--shared-sif-cache` 只把 `<TAFFISH_HOME>/images/sif` 设置并验证为准确的 `1777`，
不会递归修改 `/opt/taffish`。等价长形式为 `--sif-cache-policy shared`。

安装器识别以下环境变量：

```text
TAFFISH_USER_HOME
TAFFISH_SYSTEM_HOME
TAFFISH_SYSTEM_BIN_DIR
```

## 安装入口

GitHub user 安装：

```sh
curl -fsSL https://raw.githubusercontent.com/taffish/taffish/main/install/install-taffish.sh | sh -s -- --user
```

Gitee/中国地区 user 安装：

```sh
curl -fsSL https://gitee.com/taffish-org/taffish/raw/main/install/install-taffish.gitee.sh | sh -s -- --user
```

固定版本时，请使用与平台包同一标签的安装脚本。下面以 0.13.0 为例。

```sh
curl -fsSL https://raw.githubusercontent.com/taffish/taffish/v0.13.0/install/install-taffish.sh | sh -s -- --version 0.13.0 --user
```

Gitee 对应的命令使用相同的版本标签。

```sh
curl -fsSL https://gitee.com/taffish-org/taffish/raw/v0.13.0/install/install-taffish.gitee.sh | sh -s -- --version 0.13.0 --user
```

离线安装 0.11.0 时使用同一标签的原版脚本和源码归档。在 macOS 上，如果 Gitee 要求登录才能下载旧版的单个大文件，可以改用 Gitee 的标签归档。[0.11.0 离线安装说明](https://github.com/taffish/taffish/blob/v0.11.0/README-CN.md#本地或离线安装)

```sh
curl -fsSL https://gitee.com/taffish-org/taffish/raw/v0.11.0/install/install-taffish.gitee.sh \
  | sh -s -- --user --version 0.11.0 --verify gpg \
    --url https://gitee.com/taffish-org/taffish/repository/archive/v0.11.0.tar.gz
```

显式 bundle URL：

```sh
sh install/install-taffish.sh --user --url https://example.org/taffish.tar.gz
```

GitHub 安装器默认使用 `taffish/taffish`，Gitee 安装器默认使用 `taffish-org/taffish`。
手动切换站点时一并指定 `--provider` 和 `--repo`。自定义镜像可用 `--raw-base-url` 指定固定标签根地址。
`--os` 和 `--arch` 可指定平台。默认下载模式下，`--share-url` 可单独指定补全和 Vim
文件的归档。显式 `--archive`、`--url` 使用所选安装包内的配套文件。
只要指定 `--taf-url`、`--taffish-url`、`--taffish-mcp-url` 中任一选项，就会切换到逐个下载
程序的旧式布局。其余程序也需提供 URL，或指定仍提供其余裸程序的 `--raw-base-url` 镜像。

## 运行时许可

官方包包含 TAFFISH 的 Apache 2.0 许可、Han 的 MIT 许可，以及对应平台的运行时文本。
安装后位于 `<TAFFISH_HOME>/share/licenses/`，文件名为 `TAFFISH-LICENSE.txt`、
`HAN-LICENSE.txt`，以及 `SBCL-NOTICES.txt` 或 `LISPWORKS-RUNTIME.txt`。

macOS 的 SBCL 文件保留相关组件的版权和许可声明。Linux 文件说明三个程序所含
LispWorks 专有运行时的使用条款。Professional 版允许应用交付，用户运行 TAFFISH
无需另行购买或安装 LispWorks。TAFFISH 源码和独立开源组件分别适用各自许可。
[SBCL 声明](../licenses/SBCL-NOTICES.txt) · [Linux 运行时条款](../licenses/LISPWORKS-RUNTIME.txt)

安装前可直接查看本地包中的文本。

```sh
sh install/install-taffish.sh --local --show-runtime-license
```

该命令先验证所选包及其中程序的摘要，再显示运行时文本并退出；显示过程中不会运行
待安装程序或写入安装目录。可加 `--verify gpg` 严格验签。在线查看时去掉
`--local`，版本、下载来源及验证选项照常生效。

Linux 的普通交互式安装会在控制终端显示条款，要求输入 `yes`。拒绝或输入结束会
停止安装。脚本和 CI 安装请先阅读条款，再显式传入接受选项。

```sh
sh install/install-taffish.sh --local --accept-runtime-license
```

该选项也适用于 `--user`、`--system` 和在线安装。每次 Linux 安装、重装或升级都
确认本次选定的文本；没有控制终端时必须显式传参。收据记录 `runtime_license_file`、
`runtime_license_sha256` 和 `runtime_license_acceptance`（`flag` 或 `terminal`）。
共享安装应安排使用者阅读、接受条款，或由具有相应授权的管理员代为接受。
macOS 安装无需运行时接受操作。旧版与自定义包按各自随附的许可材料使用。

## 常用选项

```text
--user
--system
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

`--dry-run` 会解析 scope、路径、provider、版本、校验和 SIF 策略，但不联网、不写文件。

安装器会在解包前检查 archive path 和 entry type；除非显式 `--force`，不会覆盖无关
核心命令；它还使用 home 级安装锁、候选二进制 `--version` smoke 和三命令事务替换。
替换失败会恢复旧二进制和安装收据。相同二进制不会被重复替换，但安装收据和 post-install
就绪检查仍可能执行。

成功后，`<TAFFISH_HOME>/install-receipt.toml` 会记录版本、scope、source kind、实际
校验等级、SIF 策略、asset 名和 SHA256，但不会保存 URL、token、密码或凭据。

标准平台包还记录 `archive_asset`、`archive_sha256` 和 `archive_verification`。
收据的 `verification` 取整包校验和程序校验两者中较低的等级。

已有收据必须是普通文件。无论首次安装还是重复安装，如果收据路径是符号链接，
即使其目标不存在，安装器也会停止。

在线安装默认会尝试运行 `taf update`，本地模式跳过此步骤。网络失败只会产生 warning，不会回滚已经校验并提交的核心
安装。system 安装的 post-install 使用明确的 system scope。

安装器不会修改 shell rc 或 Vim 配置，只会复制文件并输出其位置。参见
[completion 指南](../completion/README.md)和 [Vim 指南](../vim-highlight/README.md)。

## 测试安装器

仓库中备有签名平台包时，先将本机程序准备到新目录，再运行安装器用例：

```sh
scratch=$(mktemp -d)
bash test/ci-release-payloads.sh "$scratch/release"
./test/run-tests.sh --target-dir "$scratch/release/target" --filter installer/
```

十项测试覆盖测试夹具契约、模板漂移和 dry-run、checksum 与 GPG 校验、checksum 失败、危险 archive、
raw/custom URL、冲突与锁、事务回滚、post-install warning、幂等二进制替换和 SIF 权限。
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

升级到 0.13.0 或回退前，请先停止向同一 TAFFISH home 写入的旧进程和后台任务。Han Lisp 0.5.0 修正了 SBCL 追加文件和加锁时对字面文件名的处理。如果目录名含方括号或反斜杠，请核对用户 home 中的 `logs/history.jsonl` 和 `logs/history.jsonl.lock` 是否另有转义后同名的副本。如有两份，请先保留两份并备份数据，确认应使用的路径后再恢复写入。遇到超时请勿直接删锁或合并目录。[迁移说明](../vendor/han/docs/upgrade-0.5.zh-CN.md)

按原安装范围和路径重新运行安装器，即可升级三个核心命令。`taf upgrade`
只升级 taf-app。

macOS 用户从 0.11.0 的 SBCL 构建升级时，请保留 Homebrew 的 `zstd`，直到安装器识别完旧命令并完成升级。
分别执行 `taf --version`、`taffish --version` 和 `taffish-mcp --version`，确认三个命令均报告 `0.13.0`。

要更新已有 Hub App 的参数资料，先执行 `taf update`，再用 `taf install APP VERSION --repair --dry-run` 预览，确认后去掉 `--dry-run` 执行。系统安装的 App 需在这两条命令上都加 `--system`。[App 维护说明](../docs/dev/zh-CN/taf-core/hub-maintenance.md)

当前没有专门的核心 uninstaller。手动移除前，应先卸载不再需要的 app、备份自定义
`config.toml`，并确认 home 中的 index、日志和镜像 cache 不再需要。

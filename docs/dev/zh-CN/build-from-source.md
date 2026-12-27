# 从源码构建

这页说明如何从源码仓库构建 TAFFISH。大多数用户应该使用根 README 中的预构建二进制安装方式；源码构建主要面向贡献者、维护者、打包者，以及需要检查或修改实现的用户。

## 组件

仓库会构建三个命令行入口：

| 命令 | 作用 |
| --- | --- |
| `taffish` | 把 `.taf` 源码编译成 shell code。 |
| `taf` | 管理 TAFFISH 项目、本地 Hub 包、配置、历史和诊断。 |
| `taffish-mcp` | 为 AI 客户端暴露保守的 MCP tools/resources/prompts。 |

主 ASDF system 是 `taffish`。开发/测试 system 是 `taffish.dev`。

## 需求

各平台都需要 Common Lisp 实现、POSIX shell 工具和 Git。

**在 x86-64 Linux 上构建。** SBCL、LispWorks、Unicode ECL 和 64 位 CCL 都需要名为 `cc` 的 C11 编译器、系统开发头文件、可写的缓存和临时目录，并须能调用 `getrandom`。开发或测试时从源码加载 Han 也有这些要求。

**在 x86-64 Linux 上运行。** 程序已内嵌 Han 启动模块，用户无需单独安装该模块的共享库或编译器。Han 面向 glibc 2.17 及以上版本。生成安全随机字节需要 `getrandom`。启动受监管的进程和后台进程需要支持封印的 `memfd_create`、可访问的 `/proc/self/fd` 和加载内嵌模块的权限。核对 glibc 版本时也要检查目标内核和宿主策略。部分文本进程调用仍需可写临时目录。详见 [Han 兼容性说明](../../../vendor/han/docs/upgrade-0.5.zh-CN.md)。

各版本的维护者构建方式

| 平台 | 0.11.0 | 0.12.0 至 0.13.2 |
| --- | --- | --- |
| macOS Apple Silicon | SBCL，运行需 Homebrew `zstd` | 关闭 core 压缩支持的 SBCL，分发为 `.tar.xz` |
| Linux x86_64 | LispWorks | LispWorks，分发为 `.tar.gz` |

0.13.2 的 Apple Silicon 平台包要求 macOS 15 及以上，系统 `tar` 可以直接解包。当前关闭 core 压缩支持的 SBCL 构建只链接 macOS 系统库，无需 Homebrew `zstd`。Linux 安装需要 `tar` 和 `gzip`。安装预构建程序无需安装 Lisp 实现。Linux 维护者从源码重建官方程序时需要 LispWorks。CCL 和 ECL 的开发构建继续保留。每次发布前，两个平台都须核对最终包及签名，完成干净安装和从上一发布版升级的验收。

## 开发加载

构建时自动加载 `vendor/han/` 中的 [Han Lisp 0.5.1](han/README.md)。仓库已包含离线构建所需的全部 Han 源码。

升级 Han 后，开发加载和单元测试请分别使用新的 Lisp 进程和独立的空缓存。加载开发系统后执行 `(asdf:system-source-file "han")`，确认它指向当前仓库的 `vendor/han/han.asd`。确认 `(asdf:component-version (asdf:find-system "han"))` 返回 `0.5.1` 后，再一起重建三个命令。MCP 执行代码随 Lisp 程序构建，无需另装 Python 适配器。外部测试仍会用到 Python。

加载开发 system：

```sh
sbcl --load load-taffish.dev.lisp
```

在 Lisp image 中运行完整测试：

```lisp
(han.test:run-all-tests)
```

使用待测 Lisp 实现运行 TAFFISH 单测，下面保留 CCL 和 SBCL 两种命令。通过项为零或存在失败时，命令返回非零状态。要独立验证 Han，重新启动同一 Lisp 实现，将加载文件改为 `vendor/han/load-han.dev.lisp`。

```sh
ccl --no-init --batch --quiet --load load-taffish.dev.lisp \
  --eval '(multiple-value-bind (passed failed) (han.test:run-all-tests) (han.host:quit (if (and (plusp passed) (zerop failed)) 0 1)))'

sbcl --no-userinit --no-sysinit --disable-debugger --load load-taffish.dev.lisp \
  --eval '(multiple-value-bind (passed failed) (han.test:run-all-tests) (han.host:quit (if (and (plusp passed) (zerop failed)) 0 1)))'
```

## 构建到 target/

使用 SBCL、LispWorks、CCL 或 ECL 时，向 `load-taffish.lisp` 传入 `--compile` 即可在 `target/` 下生成三个命令。只构建其中一个时，使用 `--compile-taf`、`--compile-taffish` 或 `--compile-taffish-mcp`（别名 `--compile-mcp`）。构建只替换选中的程序。

每次构建都会在 `target/.taffish-build/` 下创建独立的 ASDF 缓存，无需手动设置 `XDG_CACHE_HOME`。SBCL 和 LispWorks 依次启动子进程生成各个程序，复用本次编译的 Han 和 TAFFISH 代码。[构建脚本](../../../scripts/build-from-source.sh)和 [Lisp 适配器](../../../scripts/build-from-source.lisp)在内部处理 `--target`。

`target/` 目录和选中的程序路径都不能是符号链接。若选中的程序已存在，必须是能用硬链接备份的普通文件。脚本先用 `--version` 逐个运行新程序，全部成功后才逐个替换选中的文件。

**构建意外中断时。** 脚本通常会清理暂存目录。若目录仍在，新构建会停止。请先确认没有构建正在运行。断电或强制终止时，部分程序可能已经替换。先对照 `target/` 下的现有程序、`target/.taffish-build/prior/` 中的备份和 `target/.taffish-build/bin/` 中剩余的新程序，再移走暂存目录。若程序来自不同批次，用 `--compile` 重新构建全部三个命令。

## 用 ECL 或 Clozure CL 构建开发程序

macOS 上的 CCL 开发程序仍有尚未解决的偶发原生异常。需要正式发行程序时，请使用官方 SBCL 平台包。

在仓库根目录选择本机所用实现的命令。文件名后单独的 `--` 用来把后面的选项传给 TAFFISH。

```sh
# Clozure CL
ccl --load ./load-taffish.lisp -- --compile

# ECL
ecl -shell ./load-taffish.lisp -- --compile
```

如果 PATH 中没有 `ccl` 命令，可使用 CCL 可执行文件的实际路径，例如 Apple Silicon 上的 `darm64cl`。

ECL 构建需要 Unicode ECL 及配套的 C 编译器、头文件和链接器。项目在 macOS arm64 和 Linux x86-64 上使用 ECL 26.5.5 与 64 位 CCL 1.14。

使用 CCL 时，请准备包含对应 `lisp-kernel/` 源码的完整发行包、GNU Make 和平台编译工具。Apple Silicon 上使用 Xcode 16.4 或带有 `mig` 的兼容开发工具。Linux x86-64 还需 GNU `m4` 和 binutils。每次构建只编译一次内核的临时副本，让 `-b`、`-d`、`-I` 等选项原样传给应用。已安装的 CCL 保持不变。这些工具仅在构建时使用。

需要同时保留两种实现的产物时，可为每次构建指定独立的输出目录。

```sh
work=$(mktemp -d)
sh scripts/build-from-source.sh ecl "$work/ecl"
"$work/ecl/bin/taf" --version

# 已安装 Clozure CL 时：
sh scripts/build-from-source.sh ccl "$work/ccl"
"$work/ccl/bin/taffish-mcp" --version
```

脚本在 PATH 中查找 `ecl` 或 `ccl`，也可将环境变量 `ECL` 或 `CCL` 指向具体的可执行文件。构建会在指定目录下生成 `bin/taf`、`bin/taffish` 和 `bin/taffish-mcp`。输出目录应位于源码树之外，可以是空目录或尚不存在的目录，其父目录须存在。每次构建使用独立的编译缓存。

ECL 开发程序使用本机 ECL 安装提供的运行库。在本次验证的 macOS 环境，运行时需要保留安装位置上的 `libecl` 和 GMP。CCL 将内核与应用映像保存为一个可执行文件。普通用户继续安装对应平台的官方二进制即可。

需要同时构建并运行定向回归时，选用另一个空目录。回归还会让两个 `taf run` 进程共用 TMPDIR，核对其中一个非零退出时只清理自己的临时目录。

```sh
sh test/source-build.sh ecl "$work/ecl-check"
# 测试 Clozure CL 时将第一个参数改为 ccl。
```

运行完整外测时，显式指定这次构建的三个程序：

```sh
bin="$work/ecl-check/bin"
sh test/run-tests.sh --taf "$bin/taf" --taffish "$bin/taffish" --taffish-mcp "$bin/taffish-mcp"
```

## 用 SBCL 构建二进制

复现无 zstd 依赖的 macOS 官方构建时，须使用以 `--without-sb-core-compression` 构建的 SBCL。TAFFISH 的 `--compile` 不会移除 SBCL runtime 的依赖；普通 Homebrew 构建可能仍需要 zstd。编译后用 `otool -L` 核对程序依赖。

把三个可执行入口构建到 `target/`：

```sh
sbcl --load load-taffish.lisp --compile
```

预期本地构建输出：

```text
target/taf
target/taffish
target/taffish-mcp
```

检查生成命令：

```sh
./target/taf --version
./target/taffish --version
./target/taffish-mcp --version
```

这些不带后缀的文件是本地构建输出。维护者签名及打包前会为它们添加版本化文件名，例如 `taf-darwin-arm64-0.13.2`。

## 二进制冒烟测试

请用**普通账户**验收签名平台包。脚本需要检查个人 Skill 链接，而 root 以个人范围安装时会跳过 Skill。Linux 上请先阅读 [LispWorks 运行时条款](../../../licenses/LISPWORKS-RUNTIME.txt)。根据第 2 版条款，安装或使用 TAFFISH 即表示接受条款。仅在同意且有权接受时运行测试。从 0.13 系列起，脚本用自定义前缀测试默认行为，再用 Gitee 安装器加 `--accept-runtime-license` 测试个人安装。

在仓库根目录校验两个平台包，将本机对应的包安装到临时目录，再运行冒烟测试。

```sh
scratch=$(mktemp -d) &&
  bash test/ci-release-payloads.sh "$scratch/release" &&
  test/binary-smoke.sh --target-dir "$scratch/release/target"
```

如果测试的是不带后缀的本地构建输出，可以显式传入路径：

```sh
test/binary-smoke.sh \
  --taf ./target/taf \
  --taffish ./target/taffish \
  --taffish-mcp ./target/taffish-mcp
```

冒烟测试检查 `--version`，用 `taffish` 编译并运行一个最小的 shell TAF 示例，
用 `taf` 创建、检查和编译一个最小项目，并通过 JSON-RPC 验证 MCP 服务启动和工具发现。
测试还会检查容器运行参数的编译结果，过程中不会拉取镜像或启动容器。

完整外测沿用冒烟测试的程序路径。对于本地构建，向 `test/run-tests.sh` 显式传入上面的三个路径。对于前面安装的签名包，在同一个 shell 中运行下列命令。

```sh
test/run-tests.sh --target-dir "$scratch/release/target"
```

完整外测包含二进制冒烟测试，还会对 `taffish`、项目管理、Hub、系统功能、
国际化、MCP、发布恢复和安装器进行一致性测试。

若只对该签名包运行安装器测试，加上筛选条件。

```sh
test/run-tests.sh --target-dir "$scratch/release/target" --filter installer/
```

请在 macOS 和 Linux 上分别运行这组测试。普通账户用于验证个人安装和未授权的系统写入能否被拒绝。
管理员权限和设置了粘滞位的共享缓存另有需要 root 权限的测试，仅使用临时路径。可用以下命令选取。

```sh
sudo test/run-tests.sh \
  --target-dir "$scratch/release/target" \
  --filter installer/system-permissions
```

修改安装器时还必须运行 `install/generate-installers.sh --check`，以及
[安装器手册](../../../install/README-CN.md#测试安装器)列出的语法和静态检查。

## 用 LispWorks 构建二进制

LispWorks 构建使用同一个加载器。

```sh
lispworks -build load-taffish.lisp --compile
```

如果设置了 `LISPWORKS`，请确保它指向可用的可执行文件。取消设置后，加载器会自动查找当前运行的 LispWorks 映像。

加载器会在 `target/` 下生成三个不带后缀的程序。

```text
target/taf
target/taffish
target/taffish-mcp
```

如果你的 LispWorks 可执行文件名称或路径不同，请直接调用对应可执行文件。使用 LispWorks 构建需要自备已获许可的开发环境；官方 Linux 程序内含其运行时，适用[TAFFISH Linux 运行时条款](../../../licenses/LISPWORKS-RUNTIME.txt)。

## 平台发布包的制作

已发布的 0.11.0 标签提供六个裸程序和签名的 `SHA256SUMS`。0.13.2 的打包配置采用 macOS arm64 上关闭 core 压缩支持的 SBCL，以及 Linux amd64 上的 LispWorks。签名前在各自平台逐个执行 `--version`，核对运行时依赖。正式发布时同步源码与安装器模板的默认版本，重新生成两个安装器。

将发布公钥 `TAFFISH-RELEASE-KEY.asc` 和六个程序放入 `target/`。程序文件名采用 `<program>-<platform>-<version>`，例如 `taf-darwin-arm64-0.13.2`。从仓库根目录运行统一的签名与打包入口：

```sh
cd target
./make-sha-asc.sh 0.13.2
```

程序文件名只对应一个版本时，可省略版本参数。脚本生成并签署 `SHA256SUMS`，核对发布公钥和程序摘要，然后在 `packages-0.13.2/` 生成两个平台包。若同一份清单已有有效发布签名，则沿用该签名并继续打包。多个版本并存时，用 `./make-sha-asc.sh VERSION` 指定版本。无需再运行单独的 `package-release.sh`。

macOS 包还会自动生成每片最多 8 MiB 的传输文件（`.part-aa`、`.part-ab` 等）和有序的 `.parts` 摘要清单，供 Gitee 使用。Linux 仍为一个 `.tar.gz`。完整 macOS 包保留给 GitHub 和本地安装；切分不改变原包字节或既有签名。已有已签包只需补分片时，在 `target/` 运行：

```sh
./make-sha-asc.sh --split-only packages-0.13.2/taffish-0.13.2-darwin-arm64.tar.xz
```

已有分片或传输清单拒绝覆盖。`.parts` 仅是传输元数据，不能代替已签署的整包摘要；此操作不会重新压缩或签名。打包端使用系统 `split`，安装端使用 `cat` 合并。

输出包括 macOS 的 `.tar.xz`、Linux 的 `.tar.gz`、包外清单 `ARCHIVE-SHA256SUMS`、发布公钥，以及用于签署压缩包的第二个 `make-sha-asc.sh`。每包收录本平台三个程序、共用的六程序清单及签名、公钥、补全、Vim 文件和许可证。macOS 包附带 `licenses/SBCL-NOTICES.txt`，Linux 包附带 `licenses/LISPWORKS-RUNTIME.txt`。内层共用清单或签名改变时，两个平台包都要重新生成，即使只替换了 macOS 程序。

从 0.13 系列起，两个平台包包含同一份 `skills/reproducible-bioinformatics/`。打包脚本和安装器生成器共用[文件与权限清单](../../../install/skill-files.txt)，脚本权限为 `0755`，其他文件为 `0644`。修改清单后须重新生成两份[安装器](../../../install/README-CN.md#文件)。本机绑定与发现链接在安装时创建。包外签名覆盖随包 Skill。

签名时为 GPG 和 Pinentry 选择本机可用的 UTF-8 locale，校验和处理仍使用 C locale。打包机使用 `sh`、`tar`、`shasum`、`gpg` 和 `gpgv`。macOS 系统 tar 直接压缩两种格式；使用 GNU tar 的打包机还需 `xz` 和 `gzip`。

脚本不会覆盖已有输出目录。再次制作同版本时，先将旧包另行归档为证据，或指定新的输出路径。签名失败时保留原内层清单和签名，不进入打包；签名成功而压缩失败时，保留有效的新内层签名，不发布半成品包目录。

失败恢复或自动化场景可使用同一脚本的分步模式：

```sh
# 只签署程序清单。
./make-sha-asc.sh --sign-only

# 沿用已签清单，只重试打包。
./make-sha-asc.sh --package-only

# 指定独立输入目录和新的输出目录。
./make-sha-asc.sh "$version" "$payload_dir" "$output_dir"
```

自定义目录参数前须给出版本。显式输出目录必须位于源码和输入目录之外，父目录须已存在。`--sign-only` 可接受版本和输入目录，不接受输出目录。旧 `scripts/package-release.py` 接口转调 `--package-only`，不会签署程序。仅更新 Skill 或随附声明时，可用 `./make-sha-asc.sh --package-only 0.13.2` 复用已验证的程序和内层签名。重新生成两份平台包与 macOS 分片，再签署新包外清单。

进入输出目录，运行其中生成的签名脚本。它按 `ARCHIVE-SHA256SUMS` 核对两个压缩包，再用发布密钥生成 `ARCHIVE-SHA256SUMS.asc`。若该签名已存在，脚本会停止并保留原文件；旧包外签名仅对应其原始清单。

```sh
cd packages-0.13.2
./make-sha-asc.sh
```

直接从 `target/packages-<version>/` 收录两个压缩包、macOS `.parts` 清单及其列出的全部 `.part-*` 文件、`ARCHIVE-SHA256SUMS`、`ARCHIVE-SHA256SUMS.asc` 和 `TAFFISH-RELEASE-KEY.asc`，在 GitHub 和 Gitee 使用同一版本标签及目录。签名助手留在本地。

在该标签的 GitHub Release 中同时上传两个平台完整包、`ARCHIVE-SHA256SUMS`、`ARCHIVE-SHA256SUMS.asc` 和 `TAFFISH-RELEASE-KEY.asc`。逐件确认这五个附件可下载且与标签内文件逐字节一致。两端分别从 GitHub 默认来源用 `--verify gpg` 安装，确认日志显示 `GitHub Release`，包外、包内两份清单均通过验签。

两份签名平台包就位后，按[冒烟测试的账户与许可要求](#二进制冒烟测试)，在两个平台分别以普通账户从仓库根目录执行以下命令。对于 0.13.2，脚本会核验两个完整包，用 Python 3 检查 macOS 分片的名称、顺序和摘要，并将每片与已验签的 macOS 整包中对应位置的内容逐字节比较。

脚本会在临时目录中安装两次本机平台包。自定义前缀安装为外测提供程序。另一次按个人默认路径安装，核对 Skill 链接、文件内容、执行权限和 MCP 启动脚本。[Skill 测试说明](../../../test/README.md#bundled-skill)

```sh
scratch=$(mktemp -d) &&
  bash test/ci-release-payloads.sh "$scratch/release" &&
  test/run-tests.sh --target-dir "$scratch/release/target"
```

在两个平台分别验证干净安装，以及从已签名的 0.13.1 沿用原范围和前缀升级。核对三个命令的版本、收据、随包 Skill 和原有用户设置。发布后再测试两个固定标签入口的匿名下载。[安装器说明](../../../install/README-CN.md)

## 当前公开 API 边界

`compile-taf-program` 不是完成态公开 API。稳定的用户侧编译路径是 `taffish` 命令，以及 `taffish-mcp` 暴露的 source/file compile tools。除非模块文档明确标为稳定，否则更底层的实验性入口应视为实现细节。

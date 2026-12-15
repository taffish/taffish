# Han Lisp

[English](README.md) · [文档](docs/README.zh-CN.md) · [快速开始](#加载并试用) · [设计哲学](#设计哲学) · [包与分工](#包与分工) · [运行测试](#运行测试)

Han 是一个用于编写命令行工具的 Common Lisp 基础库。它能解析参数、读写文件、监管子进程、处理 JSON、计算摘要和按需读取 ZIP 成员。一个 ASDF 系统 `han` 加载全部十一个包。

## 文档

- **[用户手册](docs/user/README.zh-CN.md)** 介绍怎样在自己的项目里加载 Han，以及怎样组合使用各个包，例如读取外部命令输出的 JSON。
- **[公开符号参考](docs/reference/README.zh-CN.md)** 可以按包浏览，也可以用[字母索引](docs/reference/symbols.zh-CN.md)按名称查找。每个条目都说明用法，附有能在 REPL 里运行的示例。函数条目还说明参数和返回值。通过语言链接可以打开同一条目的英文版。
- **[开发者手册](docs/developer/README.zh-CN.md)** 说明各包怎样协作，并用一次命令行参数冲突演示怎样从行为找到源码、确定该改哪个包。具体的修改和验证步骤见[开发流程](docs/developer/workflow.zh-CN.md)。

## 加载并试用

Han 面向 Apple Silicon macOS 和 x86-64 Linux 上的 SBCL、LispWorks、启用 Unicode 的 ECL 26.5.5 和 64 位 Clozure CL（CCL）1.14。在 Apple Silicon 上用 CCL 启动子进程时，请留意[偶发的进程退出异常](docs/developer/README.zh-CN.md#apple-silicon-上的-ccl-进程退出)。

从 0.5.1 起，x86-64 Linux 的四种实现从源码构建 Han 时都需要 C11 编译器（`cc`）、系统开发头文件、可写的构建和临时目录，并且能调用 `getrandom`。构建时会把进程启动模块编入镜像，交付后无需另装编译器或随程序分发辅助文件。[旧版 glibc 与内核要求](docs/upgrade-0.5.zh-CN.md)

0.5 新增[进程监管](docs/user/process.zh-CN.md)和[受控文件读写](docs/user/host.zh-CN.md)。从旧版迁移时请检查[升级说明](docs/upgrade-0.5.zh-CN.md)，尤其是共享文件和锁的路径。

宿主字节读写使用 Unix 字面文件名。JSON、摘要与 ZIP 的文件接口使用 Common Lisp 路径指示符。跨接口传递文件名前，请先看[文件用法](docs/user/host.zh-CN.md)。

从 [GitHub Releases](https://github.com/HermitHan/han-lisp/releases) 下载并解压所选版本的源码，也可以使用已有的源码目录。在 `han.asd` 所在目录启动 REPL 并加载 Han。下面以 SBCL 为例，其他实现见[各实现的加载方法](docs/user/README.zh-CN.md#把-han-加载到自己的程序里)。

```sh
sbcl --load load-han.lisp
```

在 REPL 里读一份配置。它明确关闭了重试，但没有指定超时时间。用 `multiple-value-list` 可以一起看到每次查询的两个返回值。

```lisp
(let ((settings (han.json:parse-json "{\"retry\":false}")))
  (list (multiple-value-list (han.json:get-json settings "retry"))
        (multiple-value-list (han.json:get-json settings "timeout"))))
;; => ((NIL T) (NIL NIL))
```

`get-json` 返回字段的值以及键是否存在。两次查询的第一个值都是 `NIL`，第二个值则区分了“显式设为假”和“没有设置”。

要在自己的 ASDF 系统中使用 Han，让 ASDF 能找到本仓库，再把 `"han"` 加入系统的 `:depends-on` 列表。[在程序中加载 Han](docs/user/README.zh-CN.md#把-han-加载到自己的程序里)

## 监管一个外部程序

需要文本时可以直接用 [`han.os:run-program`](docs/reference/os/run-program.zh-CN.md)。如果要限制运行时间和输出大小，使用 [`han.process`](docs/user/process.zh-CN.md)。下例给程序五秒钟，stdout 和 stderr 合计最多收集 1,024 字节。

```lisp
(let ((r (han.process:run-program-supervised
          '("/usr/bin/printf" "%s" "OK")
          :timeout 5 :max-output-bytes 1024)))
  (list (han.process:result-reason r)
        (han.process:result-code r)
        (han.process:result-stdout-status r)
        (coerce (han.process:result-stdout r) 'list)))
;; => (:COMPLETED 0 :COMPLETE (79 75))
```

`:completed` 表示子进程已结束，两条管道都已读到末端。这里的退出码是 0，stdout 完整，两个字节正好是 `OK`。处理结果前要分别检查结束原因、退出状态和所需通道的完整性。

## 读取 ZIP 中的一个文件

随源码提供的[示例 ZIP](zip/fixtures/README.zh-CN.md) 中，`data/repeat.bin` 用 DEFLATE 压缩了十次重复的 `abc`。下面只读取这个成员，对解码后的 30 个字节计算 SHA-256，无需将文件解压到磁盘。

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (han.digest:sha256-octets (han.zip:read-entry archive "data/repeat.bin"))))
;; => "ebae678bcd141cc9b9d532b264f854096b645af41490c787218299e1bbc6510e"
```

`read-entry` 在返回前核对该成员的长度和 CRC。处理大文件时可以[逐块计算摘要](docs/user/zip.zh-CN.md#在校验-crc-的同时计算-sha-256)。

## 设计哲学

除 `han.host` 外，十个运行时包在所有平台和 Lisp 实现上共用一套 ANSI Common Lisp 源码。实现专属调用、操作系统约定，以及 `#+`、`#-` 这类平台或实现条件分支，统一放在 `han.host`。ASDF 选择 SBCL、LispWorks、ECL 或 CCL 适配器。例如，`han.json` 负责解析四位十六进制数、合并代理对。宿主层负责把所得 Unicode 标量映射为 Lisp 字符，以及用 UTF-8 打开文件。

Han 明确调用方可以依赖的行为。例如，`han.path:->namestring` 返回文件名字符串，宿主无法表示该 pathname 时发出文件错误。CLI 请求成功退出时，若刷新标准输出失败，退出码改为 1。程序查找仍遵循本机的搜索顺序，子进程的最终状态需等它结束后获取。具体保证见[开发者手册的可移植性边界](docs/developer/README.zh-CN.md#可移植性边界)。

每新增一种宿主实现，就与已有后端一起回归。调整已有后端时，先复现具体缺陷。交付前还会把候选 Han 源码放进 TAFFISH 副本的 `vendor/han`，验证实际调用效果。[开发流程](docs/developer/workflow.zh-CN.md#验证-taffish-消费方)

[摘要](docs/user/digest.zh-CN.md)、[DEFLATE 解码](docs/user/deflate.zh-CN.md)与 [ZIP 读取](docs/user/zip.zh-CN.md)均由库内的 Common Lisp 源码实现。加载和使用这些包无需在线安装依赖，也无需外部解压命令或密码库。

## 包与分工

| 包手册 | 负责的事 | 示例条目 |
| --- | --- | --- |
| [`han.args`](docs/user/args.zh-CN.md) | 声明选项与位置参数，绑定输入并检查诊断信息。 | [`get-arg`](docs/reference/args/get-arg.zh-CN.md) |
| [`han.path`](docs/user/path.zh-CN.md) | 构造路径、列举目录、复制文件。 | [`join-path`](docs/reference/path/join-path.zh-CN.md) |
| [`han.os`](docs/user/os.zh-CN.md) | 读取文本、查询环境变量、获取外部命令的输出。 | [`run-program`](docs/reference/os/run-program.zh-CN.md) |
| [`han.process`](docs/user/process.zh-CN.md) | 分别收集 stdout 和 stderr 的原始字节，限制输出和运行时间，或启动独立后台程序。 | [`run-program-supervised`](docs/reference/process/run-program-supervised.zh-CN.md) |
| [`han.host`](docs/user/host.zh-CN.md) | 查询终端状态、控制子进程、限量读取普通文件、原子更新文件。 | [`atomic-replace-file`](docs/reference/host/atomic-replace-file.zh-CN.md) |
| [`han.json`](docs/user/json.zh-CN.md) | 解析和写出 JSON，按键查询对象字段。 | [`get-json`](docs/reference/json/get-json.zh-CN.md) |
| [`han.digest`](docs/user/digest.zh-CN.md) | 计算字节向量、二进制流和文件的 SHA-256 或 CRC-32。 | [`sha256-file`](docs/reference/digest/sha256-file.zh-CN.md) |
| [`han.deflate`](docs/user/deflate.zh-CN.md) | 在指定输入范围和输出上限内解码原始 DEFLATE 流。 | [`inflate-octets`](docs/reference/deflate/inflate-octets.zh-CN.md) |
| [`han.zip`](docs/user/zip.zh-CN.md) | 按名称读取 ZIP 成员，核对长度和 CRC。 | [`read-entry`](docs/reference/zip/read-entry.zh-CN.md) |
| [`han.source`](docs/user/source.zh-CN.md) | 编写文本解析器时移动字符游标、保存位置、截取原文。 | [`source-reset`](docs/reference/source/source-reset.zh-CN.md) |
| [`han.test`](docs/user/test.zh-CN.md) | 定义用例、编写断言、运行已登记的测试。 | [`deftest`](docs/reference/test/deftest.zh-CN.md) |

## 运行测试

推送到 `main`、创建或更新 PR，或手动触发 [Han tests](.github/workflows/ci.yml) 时，GitHub Actions 在 macOS 和 Linux 上分别测试 SBCL、启用 Unicode 的 ECL 和 CCL。发版验收另在两个平台上实测 LispWorks。

在仓库根目录用 SBCL 复现各项检查。文档链接与手册示例、ZIP 样例、独立程序及差分检查使用 Python 3.10 及以上版本的标准库。加载和使用 Han 无需 Python。

| 检查 | 命令 |
| --- | --- |
| [库测试](docs/developer/workflow.zh-CN.md#从仓库运行全套测试) | `sbcl --script scripts/check-suite.lisp` |
| [独立程序的进程监管测试](docs/developer/workflow.zh-CN.md#验证进程监管) | `python3 scripts/check-supervision.py sbcl` |
| [双语符号参考与示例](docs/developer/workflow.zh-CN.md#验证符号参考) | `sbcl --script scripts/check-reference.lisp` |
| [文档链接、README 与手册示例](docs/developer/workflow.zh-CN.md#验证文档导航和手册示例) | `python3 scripts/check-docs.py` |
| [ZIP 样例文件](zip/fixtures/README.zh-CN.md) | `python3 zip/fixtures/build-fixtures.py` |
| [摘要、DEFLATE 和 ZIP 差分测试](docs/developer/workflow.zh-CN.md#验证摘要和压缩数据) | `python3 scripts/check-data.py` |

## 来源与许可

Han 最初是 TAFFISH 的 `vendor/han` 基础库。独立项目以 [TAFFISH v0.11.0 中的源码](https://github.com/taffish/taffish/tree/4697321b9b8570e5b9862423c62620191bd21522/vendor/han) 为起点，采用 [MIT 许可证](LICENSE)。

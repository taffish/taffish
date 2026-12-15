# 在程序中使用 Han

[English](README.md) · [项目总览](../../README.zh-CN.md) · [公开符号参考](../reference/README.zh-CN.md) · [从 Han 0.4 升级](../upgrade-0.5.zh-CN.md)

## 把 Han 加载到自己的程序里

在 x86-64 Linux 上请保留完整的 `host/`，包括 `child-linux.c`。从源码构建时，四种实现都需要 C11 编译器 `cc`、系统开发头文件、可写的缓存和临时目录。为私有构建目录生成名称时还需调用 `getrandom`。即使只使用一个包，构建 Han 也有这些要求。交付后的受控进程启动无需编译器或可写临时目录。[运行条件](../upgrade-0.5.zh-CN.md)

下面的命令会加载 Han 的十一个包。使用终端时，请先进入 Han 仓库中 `han.asd` 所在的目录。

| Lisp 实现 | 加载方法 |
| --- | --- |
| SBCL | `sbcl --load load-han.lisp` |
| LispWorks | 在 Listener 中求值 `(load "/path/to/han-lisp/load-han.lisp")`，将示例路径换为实际路径。 |
| 启用 Unicode 的 ECL 26.5.5 | `ecl -norc -load load-han.lisp` |
| 64 位 Clozure CL 1.14 | 把 `CCL_BIN` 设为 CCL 发行目录中内核的绝对路径，Apple Silicon macOS 使用 `darm64cl`，x86-64 Linux 使用 `lx86cl64`。运行 `"$CCL_BIN" --no-init --load load-han.lisp`。 |

也可以直接用 ASDF 加载。在仓库目录下的 REPL 中依次求值。

```lisp manual
(require :asdf)
(asdf:load-asd (truename "han.asd"))
(asdf:load-system "han")
```

在自己的 ASDF 项目里，把 `"han"` 加到系统的 `:depends-on` 列表。如果源码放在 ASDF 搜索路径之外，在当前 REPL 中先执行 `(asdf:load-asd (truename "/path/to/han-lisp/han.asd"))`，把示例路径换成本机的实际路径，再加载自己的系统。

调用函数时写出包名，例如 `han.os:run-program`。在 REPL 里可以用 `(han.os:help)` 查看已加载版本的帮助；把流参数传为 `nil`，可以只取回帮助字符串。

## 读取外部程序输出的 JSON

外部程序即使成功也可能向 stderr 写日志。分别接收两个输出流，先判断退出码，再把 stdout 送进 JSON 解析器。下面用 Unix 的 `printf` 模拟一个用 JSON 报告状态的工具。

```lisp
(multiple-value-bind (out err code)
    (han.os:run-program '("/usr/bin/printf" "%s" "{\"ready\":false}"))
  (unless (eql code 0)
    (error "Command exited with ~S: ~A" code err))
  (multiple-value-list (han.json:get-json (han.json:parse-json out) "ready")))
;; => (NIL T)
```

第二个值说明这个字段确实存在。把 JSON 换成 `"{}"` 就会得到 `(NIL NIL)`。命令采用字符串列表，每个列表元素都是单独的参数，带空格的内容也能原样传递。

## 选择字节接口

- 读取有大小上限的普通文件时，使用 [`read-regular-file-octets`](../reference/host/read-regular-file-octets.zh-CN.md)。它拒绝末端符号链接。要校验刚读到的内容，可把返回的字节向量交给 [`sha256-octets`](../reference/digest/sha256-octets.zh-CN.md)，省去再次按路径打开文件的步骤。
- 对外部程序生成的二进制数据，用 [`run-program-supervised`](../reference/process/run-program-supervised.zh-CN.md) 同时读取 stdout 和 stderr，分别检查两路是否完整。
- 对本地原始文件计算摘要，直接用 [`sha256-file`](../reference/digest/sha256-file.zh-CN.md)。文本读写可能改变换行。只有要对字符串的 UTF-8 编码计算摘要时才用 [`sha256-string`](../reference/digest/sha256-string.zh-CN.md)。
- 要读 ZIP 中的文件，使用 [`han.zip`](zip.zh-CN.md)。它负责查找成员、选择解码方式、核对长度和 CRC。大成员可[逐块交给摘要上下文](zip.zh-CN.md#在校验-crc-的同时计算-sha-256)，回调收到的数据要等最后校验通过才能使用。
- 如果调用方已经知道原始 DEFLATE 的输入范围，直接用 [`han.deflate`](deflate.zh-CN.md)。它不解析 ZIP、gzip 或 zlib 的容器头。

## 按任务查接口

| 我想做什么 | 包手册 |
| --- | --- |
| 解析开关、位置参数或命名参数块，并报告输入错误 | [han.args](args.zh-CN.md) |
| 读取文本行、查环境变量或获取命令输出 | [han.os](os.zh-CN.md) |
| 限制子进程的时间和输出、取消任务或启动后台程序 | [han.process](process.zh-CN.md) |
| 构造路径、列举目录或复制文件 | [han.path](path.zh-CN.md) |
| 管理子进程、查询终端状态、为文件加锁或原子替换文件 | [han.host](host.zh-CN.md) |
| 读取配置或写出 JSON，保留假值与空值的区别 | [han.json](json.zh-CN.md) |
| 计算字节向量、二进制流和文件的 SHA-256 或 CRC-32 | [han.digest](digest.zh-CN.md) |
| 在指定输入范围和输出上限内解码原始 DEFLATE 流 | [han.deflate](deflate.zh-CN.md) |
| 按名称读取 ZIP 成员，核对长度和 CRC | [han.zip](zip.zh-CN.md) |
| 向前查看字符、回到保存的位置或取出刚识别的一段原文 | [han.source](source.zh-CN.md) |
| 定义测试用例，用 Lisp 检查预期结果 | [han.test](test.zh-CN.md) |

各包手册都链接到具体的符号条目。已经知道名称时，可以直接查[字母索引](../reference/symbols.zh-CN.md)。要运行 Han 自带的测试或修改实现，请转到[开发流程](../developer/workflow.zh-CN.md)。

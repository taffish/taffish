# 开发 Han

[English](README.md) · [项目总览](../../README.zh-CN.md) · [修改与测试](workflow.zh-CN.md) · [公开符号参考](../reference/README.zh-CN.md) · [从 Han 0.4 升级](../upgrade-0.5.zh-CN.md)

Han 把命令行程序反复面对的问题放在各自的包里。决定一段新代码的归属，可以先看谁拥有它操作的数据、谁能解释结果。例如“取得子进程的退出码”由宿主层实现，“把非零退出码显示成哪句提示”由运行这个程序的应用决定。

## 系统怎样装配

[han.asd](../../han.asd) 按 `test → host → process → digest → deflate → zip → source → os → path → json → args` 串行加载运行系统。实际调用中，`han.process` 用 `han.host` 的公开接口监管子进程。`han.os` 通过宿主层捕获命令文本，`han.path` 通过它操作文件系统。`han.args` 可以向宿主查询 argv，也可以接收一组显式实参供 REPL 重放。JSON 解析器用字符串和整数偏移量递归下降。`han.source` 则是供解析器作者选用的独立游标。

各包在 `package.lisp` 声明导出符号并提供 REPL 的 `help` 和 `version`。运行文件和适配器选择只在 `han.asd` 中维护。[han.dev.asd](../../han.dev.asd) 依赖 `han` 和 UIOP，只列测试文件。应用可以单独使用 `han.test`，不必加载 Han 自测。

## 可移植性边界

除 `han.host` 外，十个运行时包共用一套 ANSI Common Lisp 源码。读入期条件分支、具体实现的包和操作系统约定都放在[宿主层](../../host/)。`han.asd` 的条件分支只选择宿主文件。标准 CL 已定义、且含义由本包决定的操作可以留在本包，例如生成 JSON、拼接 pathname 组件、分配字节预算。审查改动时先问两件事。**谁定义这条规则？调用方可以依赖什么？**

| 操作 | 上层保证 | 宿主职责与保留的差异 |
| --- | --- | --- |
| JSON 与 UTF-8 文件 | [JSON 包](../../json/core.lisp)负责 ASCII 语法、转义、代理对和十进制数。[文本读取](../../os/io.lisp)也接受调用方已经打开的字符流。 | [字符映射](../../host/characters.lisp)只转换可表示的 Unicode 标量；非法转义和无法映射的字符在 JSON 层发出 `han.json:json-error`。[UTF-8 文件入口](../reference/host/with-open-utf8-file.zh-CN.md)指定外部编码；传入的流沿用自身编码。非法文件字节由流解码器处理。浮点数的精度以及合法的输出写法可以因实现而异。 |
| 摘要、DEFLATE 与 ZIP | [文件摘要](../reference/digest/sha256-file.zh-CN.md)按原始字节计算。[字符串摘要](../reference/digest/sha256-string.zh-CN.md)与 [ZIP 名称](../user/zip.zh-CN.md)的 UTF-8 规则分别由所属包实现。DEFLATE 只处理字节。 | [宿主层](../../host/characters.lisp)负责字符与 Unicode 标量之间的映射。摘要和解码器要求二进制流报告的元素类型与 `(unsigned-byte 8)` 等价。实现可能把较窄的请求拓宽到 8 位，因此要检查打开后的流。 |
| 程序查找与 shell 选择 | [han.os](../../os/)决定调用方得到文本、行列表还是进程句柄。显式传入 argv 列表时，各参数按原值传递。 | [程序查找](../reference/host/find-executable.zh-CN.md)负责 Unix 的 PATH 分隔符、空条目和备用目录，按搜索顺序返回每个匹配的名称字符串，相同字符串只返回一次。执行权限由操作系统在启动时判定。[shell 参数构造](../reference/host/shell-command-argv.zh-CN.md)负责选取 shell 和传入 `-c`。本机 PATH、安装的软件和实际 shell 的行为都可能不同。 |
| 工作目录与路径 | [han.path](../../path/core.lisp)按 pathname 组件拼接、比较路径；字符串形式的目录组件表示一级绝对目录。 | 相对路径需要默认基准时会[取得工作目录 pathname](../reference/host/working-directory-pathname.zh-CN.md)，失败会报错；[cwd](../reference/host/cwd.zh-CN.md)则返回名称字符串或 `nil`。若逻辑路径需要上行，[relative-path](../reference/path/relative-path.zh-CN.md) 返回绝对目标。向系统传递具体物理路径时使用 [native-namestring](../reference/host/native-namestring.zh-CN.md)。通配支持和目录内容取决于宿主。对于有名称的物理文件，若显式的 `:unspecific` 类型导致转换失败，`han.path` 用缺省类型重试；仍无法表示时发出 `file-error`。这条规则在包内用 ANSI CL 实现。[路径转字符串](../reference/path/to-namestring.zh-CN.md) |
| 原子替换普通文件 | 应用决定哪些条目允许覆盖，写好暂存文件，并保护目录项及其父目录，避免其他写入者在切换期间改动它们。 | [`atomic-replace-file`](../reference/host/atomic-replace-file.zh-CN.md) 接受两个字面文件名字符串。宿主层的共用代码检查已有条目的类型与文件标识，适配器通过一次文件系统重命名把暂存文件切换到准确的目标名称。已打开旧文件的读者可继续读旧内容。要保证断电持久化，还需要分别同步文件和目录。 |
| 文件读取与发布 | 调用方控制目录分量，决定接受的属主、硬链接数、上限和覆盖范围。 | [读取](../reference/host/read-regular-file-octets.zh-CN.md)在同一打开对象上检查普通文件类型、属性和大小，并核对路径身份。只报告检查时可观察的变化。[原子写入](../reference/host/write-file-octets-atomically.zh-CN.md)默认同步暂存文件，再关闭并替换。目录同步另行处理。 |
| 进程监管 | [han.process](../user/process.zh-CN.md) 用单调时间计算期限，同时读取两路字节并分别限制单路和合计大小。直接子进程退出和管道 EOF 可以先后发生。 | [宿主](../reference/host/start-child.zh-CN.md)负责创建、获取实际状态、发信号、读取就绪管道和安排回收。终止请求不能证明后代程序已经结束。 |
| 同步命令 | 使用默认捕获设置时，`han.os:run-program` 依次返回标准输出、标准错误和退出状态。默认模式返回非零状态，严格模式（`:ignore-error-status nil`）遇到非零状态会触发 `simple-error`。以 argv 直接指定程序时，启动失败在两种模式下都会报错。 | Han 保留工具正常退出时给出的退出码和写到标准错误的文本。同一操作在不同系统上可以产生不同的退出码或诊断。[同步进程契约](../reference/host/run-program-sync.zh-CN.md) |
| `host-process` 与信号 | 读取最终退出状态前，先等待子进程结束。被信号终止会得到非零状态，同样适用严格模式的错误规则。 | 信号终止沿用原有约定，SBCL 返回信号编号，LispWorks、ECL 和 CCL 返回 128 加该编号（SIGTERM 对应 15 和 143）。查询运行中进程时，SBCL、ECL 和 CCL 将观察到的暂停状态报告为 `:unknown`，LispWorks 在取得退出码之前报告为 `:running`。[退出状态](../reference/host/process-exit-code.zh-CN.md) · [即时状态](../reference/host/process-status.zh-CN.md) |

在可执行程序入口，[with-cli-error-boundary](../reference/host/with-cli-error-boundary.zh-CN.md) 会在 SBCL、ECL 和 CCL 收到中断时报告原因，并以 1 退出。一般错误尽可能写到标准错误；若标准错误也写不进去，就结束报告。退出时，标准输出的结果未能写出会让成功变成失败；应用已处理的可选进度提示写入失败，退出时重试不应改变成功状态。LispWorks 交付的程序收到 SIGINT 时保留运行时在标准输出上的中断提示，以 1 退出。这描述的是收到 Ctrl-C 的进程。父进程等待另一个被信号终止的子进程时，`host-process` 沿用表中的信号约定。受控子进程单独报告 `:signaled` 和信号编号。[退出与待刷新输出](../reference/host/quit.zh-CN.md)

新增后端时，能实现同一操作，就应保留原有返回值、返回值个数和错误行为。对调用方可见的限制，要写入对应符号页，并用测试验证调用方依赖的保证。测试覆盖 Apple Silicon macOS 和 x86-64 Linux 上的 SBCL、LispWorks、启用 Unicode 的 ECL 26.5.5 和 64 位 Clozure CL（CCL）1.14。运行系统按 Lisp 实现选择后端。对 Darwin 或 Linux 上的 ECL，还要求具备 `unicode` 特性。对这两个系统上的 CCL，还要求具备 `64-bit-target` 特性。没有匹配适配器的构建走备用入口。Unix 文件锁直接调用操作系统的 `flock` 函数。[测试流程](workflow.zh-CN.md#从仓库运行全套测试) · [备用入口](../../host/unsupported.lisp) · [文件锁](../reference/host/call-with-exclusive-file-lock.zh-CN.md)

### 文本命令和 `host-process` 的后端差异

同步捕获文本时，CCL 用 UTF-8 读写。SBCL、LispWorks 和 ECL 用实现的默认外部编码读取捕获文件。使用 Latin-1 的 LispWorks 镜像可能把 UTF-8 输出的每个字节解码成一个字符。要核对工具实际输出的字节，可用[进程监管](../user/process.zh-CN.md)，也可以重定向到文件，再按八位字节读取。[同步进程输入输出](../reference/host/run-program-sync.zh-CN.md)

ECL 适配器使用 `posix_spawn`，启动失败会直接传给调用方，包括可执行脚本存在但其解释器缺失的情况。读入 OS 字符串时，按实际读到的字符数截取 UTF-8 解码结果，包括跨缓冲区的长字符串。传出操作系统参数和环境字符串时采用 UTF-8，子进程 PID 保存在 ECL 的原生进程对象中，用于查询状态和等待。显式指定工作目录时，适配器会在系统 C 库中查找 `posix_spawn_file_actions_addchdir` 和它的 `_np` 变体。如果两者都不存在，调用会触发启动错误。[ECL 适配器](../../host/ecl.lisp) · [进程接口](../reference/host/run-program.zh-CN.md)

CCL 1.14 的 Unix 进程接口没有指定子进程目录的关键字。CCL 适配器通过 POSIX spawn 操作设置子进程目录和文件描述符，直接执行目标程序，保留调用方传入的程序名、UTF-8 参数和显式环境。等待进程及查询状态使用 CCL 的原生进程对象。[CCL 适配器](../../host/ccl.lisp) · [进程句柄](../reference/host/host-process-native-handle.zh-CN.md)

LispWorks 用原生进程接口直接启动目标程序。显式指定工作目录时，Linux 后端打开目录，并将 ASCII 形式的 `/proc/self/fd` 路径传给原生接口。这要求调用方有读取和进入该目录的权限，并能访问 `/proc/self/fd`。macOS 后端只在发起调用的线程上设置目录，在调用返回或出错时恢复该线程原来的设置。[LispWorks 原生进程接口](https://www.lispworks.com/documentation/lw81/lw/lw-sys-115.htm) · [工作目录与启动错误](../reference/host/run-program.zh-CN.md)

在 macOS 和 Linux 上，LispWorks 后端应在指定的子进程目录启动调用方选定的程序。测试 `"./worker"` 和 `:directory` 时，在父、子目录分别放入不同的同名程序，并验证实际启动了哪一个。还要向原生程序核对原始 `argv[0]`、环境变量和 PID。单看正常退出码无法区分两个程序。[LispWorks 适配器](../../host/lispworks.lisp) · [异步进程接口](../reference/host/run-program.zh-CN.md)

### Apple Silicon 上的 CCL 进程退出

在 Apple Silicon Mac 上用 macOS 26.6.2 和 CCL 1.14 执行[子进程示例](../reference/host/host-process-error-stream.zh-CN.md)时，运行示例的 Lisp 进程偶尔会在输出预期结果后异常退出。一次记录中，校验器收到了示例通过标记，同时记录到 `Fatal error: Mach exception`、`exception stack exhausted (deep nested faults)` 和进程退出码 255。该状态来自运行示例的 Lisp 进程，示例内的 shell 是另一个进程。故障的初始触发点尚未确认。

检查进程退出状态和输出两项。即便重跑通过，也请保留首次异常的标准输出、标准错误、退出状态、示例、系统版本和 CCL 版本。任务可能已经产生外部效果，自动重试前要先判断重复执行是否安全。

### 受控子进程的所有权

新调用从 [`start-child`](../reference/host/start-child.zh-CN.md) 获取专属句柄，由一个调用方负责。句柄拥有状态记录和捕获管道。不要从旧 `host-process`、数字 PID 或流重建句柄。`han.process` 只调用公开的 `han.host` 操作，原生等待对象留在宿主层。每个子进程只有一个最终回收者。

管道失败后仍须等待，必要时按原期限升级终止。分别保留原始条件、首个收尾错误和最终关闭错误。关闭错误中的句柄归调用方。非局部退出无法交付结果，监管层会请求 `:defer-on-error t`。宿主在锁保护下暂存异常等待，在下次启动或显式检查时再查询。LispWorks 直接持有自己的等待记录。针对单次调用注入故障，避免改写全局函数。

受控启动只接受绝对程序路径。[公共宿主代码](../../host/child-native.lisp)准备 UTF-8 参数、环境和管道，负责登记等待记录。macOS 使用 `posix_spawn`、子目录动作和 `POSIX_SPAWN_CLOEXEC_DEFAULT`。上文 ECL、CCL 对传统文本进程接口的说明独立适用。

在 x86-64 Linux 上，[ASDF 构建步骤](../../host/child-linux.lisp)把固定的 [C 启动模块](../../host/child-linux.c)编入镜像。每次启动只在本次调用内加载模块，先封印匿名文件，再由系统加载器通过 `/proc/self/fd` 打开。交付镜像不保存原生函数地址。无法加载时，在执行目标程序前报告 `:launcher`。构建与运行条件见[升级说明](../upgrade-0.5.zh-CN.md)。

构建时调用 `make-private-directory`，为目录名读取 16 字节系统随机数。构建机和运行目标都要核查 `getrandom`。启动模块在创建受控子进程时才使用 `memfd_create`。

`fork` 后子进程只执行原生准备工作，建立会话、切换目录、连接三路标准流，按自己的描述符表关闭多余项，恢复信号设置，再调用 `execve`。父进程在创建前枚举描述符会漏掉并发打开的文件。带 `CLOEXEC` 的管道把准备或执行失败的 errno 传回父进程。父进程回收启动失败的子进程，已经执行的程序则交给原有等待逻辑，即使它退出 127。不得在结果不明确时再次启动。

[文件适配器](../../host/files-native.lisp)在 Linux x86-64 通过 `syscall` 调用阻塞式 `getrandom`，macOS 保留 `getentropy`。短读继续填充，中断重试，零进度或其他失败触发 `:entropy`。移植时重新核对系统调用编号、文件属性布局、信号及描述符 ABI。

ECL 26.5.5 退出时可能尝试中断刚刚结束的等待线程。首次移交时，Han 启动一个[共用的等待线程](../../host/child-native.lisp)，收到就绪信号后才交给它处理。每轮逐一检查所有待回收的 PID，轮次之间短暂休眠，空闲时阻塞在信号量上。测试时覆盖父进程立刻退出和短任务先于长任务结束的情况，同时检查退出码以及通过标记之后是否出现额外诊断。

LispWorks 适配器将子进程登记到运行时的等待机制，依赖实现内部接口。在 x86-64 Linux 上，子进程先等管道通知，直到运行时为该 PID 登记好等待记录。否则短命进程可能在登记前就丢失退出状态。登记中途取消时，子进程直接停止，不会执行目标命令。[交付探针](../../scripts/build-cli-probe.lisp)覆盖登记延迟和中途取消两种情况。

升级 LispWorks 时要在 Listener 和交付程序中复查立即退出、两路均接空设备、长时间存活的父进程和重复等待。其他后端按子进程身份等候。不要再给同一个子进程注册第二个 monitor 或终结器。

读管道时把“这次无事件”和“这个通道已经关闭”分开。收到退出状态后继续读取遗留字节。超过尾部等待期限，将数据标记为不完整。上层需要根据[结果](../reference/process/result.zh-CN.md)中的实际状态、结束原因及各通道的完整性决定是否可以消费数据。代码修改后的验证见[进程监管测试](workflow.zh-CN.md#验证进程监管)。

## 各包的设计与边界

| 包 | 设计依据、源码位置及扩展边界 |
| --- | --- |
| [han.host](../../host/) | [common.lisp](../../host/common.lisp) 准备同步捕获和清理。[SBCL](../../host/sbcl.lisp)、[LispWorks](../../host/lispworks.lisp)、[ECL](../../host/ecl.lisp) 和 [CCL](../../host/ccl.lisp) 提供已有文本和流接口的适配。新受控子进程的状态与系统操作分在 [child.lisp](../../host/child.lisp) 和 [child-native.lisp](../../host/child-native.lisp)。[files.lisp](../../host/files.lisp) 组织属性核对与发布顺序，[files-native.lisp](../../host/files-native.lisp) 负责系统调用。新增操作同时检查[原后备入口](../../host/unsupported.lisp)和[受控进程后备入口](../../host/child-unsupported.lisp)。 |
| [han.process](../../process/) | [supervise.lisp](../../process/supervise.lisp) 决定何时停止、等待和回收。[result.lisp](../../process/result.lisp) 记录字节与限额、结束原因、真实状态及清理错误。子进程以外的工作、审批和重试策略由应用负责。 |
| [han.os](../../os/) | 面向“这次操作要拿到什么”。[run-shell.lisp](../../os/run-shell.lisp) 调用宿主层选择的 shell，把输出分行或返回字符串。[io.lisp](../../os/io.lisp) 处理读取，[env.lisp](../../os/env.lisp) 为环境查询提供默认值，将可执行文件查找交给宿主层。属于某个工具的环境变量名和退出策略留在该工具中。 |
| [han.path](../../path/core.lisp) | 面向 pathname 的目录部分、名称、类型和相对关系。`directory-pathname` 可把输入解释成目录；验证目录确实存在要调用 `directory-exists-p`。拼接或规范化规则放在这里，实际探测、枚举和复制沿用 host 的实现。 |
| [han.source](../../source/char-source.lisp) | 将字符移动和位置记账放在同一处。每个游标持有输入的副本与自己的标识。标记保存索引、行、列，区间保存同一来源的起止偏移。修改跨行读取或回退时要同时检查这三项。引号、注释或其他词法规则由使用游标的解析器解释。 |
| [han.args](../../args/) | 保留规格、原始输入、绑定结果三种可单独检查的对象。分词只认识 argv 的形状，绑定才结合规格解释它，查询再解析引用型默认值。应用决定如何展示诊断、怎样从环境构造内置绑定。各步对应的文件见下例。 绑定器在收齐候选后沿直接引用检查必需值，保留原表达式。拼接求值和循环报错仍留到查询阶段。 |
| [han.json](../../json/core.lisp) | 编解码共享一套 Lisp 表示。对象是字符串键的哈希表，数组是向量，假值是 `nil`，空值是 `:null`。查询保留存在标志，写对象时按键排序。格式错误在这一层报告为 `json-error`；“配置必须含有哪个字段”由读取该配置的应用验证。 |
| [han.digest](../../digest/) | [SHA-256](../../digest/sha256.lisp) 的上下文复用工作数组，只缓存不足一块的输入。[CRC-32 和十六进制转换](../../digest/core.lisp)处理字节。只有字符串摘要进行 UTF-8 编码。文件是否可信由应用判断。 |
| [han.deflate](../../deflate/) | [位读取与码表](../../deflate/codes.lisp)和[块解码](../../deflate/inflate.lisp)只处理原始 DEFLATE。维护 32 KiB 滑动窗口，向调用者借出只读缓冲区。输入范围和输出上限由调用者给出。 |
| [han.zip](../../zip/) | [目录解析](../../zip/directory.lisp)验证文件名、本地头和区间。[读取器](../../zip/reader.lisp)持有文件流并组合解码器与 CRC。成员名始终是包内字符串，不交给宿主路径解析器。 |
| [han.test](../../test/core.lisp) | 用一个可动态绑定的用例表保存名字和函数。重新定义同名符号会替换登记项，适合在 REPL 中修改后重跑。断言和运行器归此包，具体行为的回归用例放在被测模块的 `test.lisp`，例如 [args/test.lisp](../../args/test.lisp)。 |

## 从 ZIP 目录追到成员内容

打开归档时，在文件尾查找唯一符合注释长度的结束记录，检查中央目录的大小和条目数。每个成员都要与本地头核对，再按偏移排序排除重叠。声明的展开大小先受单项与总量限制。此时尚未验证成员正文，目录可复用于多次查询。

读取器核对本地头与中央目录中的时间、日期和所需解压版本。它允许未指定文件类型的成员，但无论创建平台为何，都会拒绝显式非普通文件类型、设备与重解析点。调用方可以检查[归档注释长度](../reference/zip/archive-comment-length.zh-CN.md)与成员的 [32 位外部属性](../reference/zip/entry-external-attributes.zh-CN.md)，进一步要求归档无注释或成员显式标为普通文件。

读取方法 8 的成员时，文件位置和压缩字节数限定解码器的输入。位读取器可以在这个区间内预读，但只有实际存在的位能组成有效码。短结束码后可以有末字节剩余位，不能多出整字节。字面量、未压缩块和回溯复制在写入前检查预算。重叠复制要按产生顺序向前进行，允许使用本次匹配刚写入的字节。[RFC 1951 第 3 节](https://www.rfc-editor.org/rfc/rfc1951.html#section-3)

STORE 和 DEFLATE 统一走逐块 CRC 与长度校验。回调只在调用期间借用缓冲区。读完之前，外部写入或计算结果都应保存在临时状态。同一句柄可顺序读取多个成员，同一时刻只能进行一次内容读取，回调中再次读取或关闭该句柄会报错。异常展开时解除忙碌状态，后续读取重新定位。新增格式支持时先查 [ZIP 规范](https://pkware.cachefly.net/webdocs/casestudies/APPNOTE.TXT)，同时更新目录检查、读取路径、限额、损坏输入测试和[用户手册](../user/zip.zh-CN.md)。

## 跟一次参数冲突

假设规格 `(--/-n)name=world` 只接受一个值，而用户同时传入 `-n Ada --name Lin`。两个拼法单独使用都有效。只有在对照规格之后，库才能知道它们指向同一个参数。

| 阶段 | 此例中发生的事 |
| --- | --- |
| [规格](../../args/spec.lisp) | `parse-arg-spec` 建立同一个名字的长短选项，`parse-args-spec` 汇总并检查整组规格。 |
| [分词](../../args/lexer.lisp) | `parse-args-input` 把命令名与 argv 分开，为两个选项及其值保留原文和位置。 |
| [绑定](../../args/bind.lisp) | 选项与块共用的解析分支发现两个候选，产生 `:conflict` 绑定与同名诊断。词法消息保留原序，接着按 token 位置给出输入诊断，最后按各名称首次声明的次序报告缺参。 |
| [查询](../../args/query.lisp) | `get-arg` 返回 `nil` 和 `:conflict`。调用方可取 `args-result-diagnostics` 来生成界面消息，也可以在测试里直接断言诊断代码。 |

若要让一种新的选项拼法被识别，先检查分词器对该输入的分类。若要调整两个候选值之间的选择规则，改动属于绑定器。可运行的冲突例子和针对性测试见[修改与测试](workflow.zh-CN.md)。

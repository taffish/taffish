# han.host

[用户手册](README.zh-CN.md) · [English](host.md) · [本包符号参考](../reference/README.zh-CN.md#host)

需要控制子进程、查询进程是否连接终端，或用系统文件锁协调多个写入者时，使用 `han.host`。它提供 SBCL、LispWorks、Clozure CL（CCL）1.14 和启用了 Unicode 的 ECL 的宿主适配。日常执行命令和拼接路径可分别从 [han.os](os.zh-CN.md) 和 [han.path](path.zh-CN.md) 入手。下文省略包名前缀的符号均属于 `han.host`。

## 运行子进程

需要命令的最终结果时，将程序和参数放在一个非空字符串列表里。可以分别捕获标准输出和标准错误，从第三返回值取得退出码。

```lisp
(multiple-value-list
 (han.host:run-program-sync
  '("/bin/sh" "-c" "printf result; printf detail >&2; exit 7")))
;; => ("result" "detail" 7)
```

需要在子进程运行时读数据，则传入已有可执行文件路径和参数列表，从进程句柄取流，最后等待结束。示例子进程只向标准输出写一条短消息，标准错误没有数据。

```lisp
(let ((child (han.host:run-program "/bin/sh"
                                   :arguments '("-c" "printf ready"))))
  (unwind-protect
       (let ((message (read-line (han.host:host-process-output-stream child) nil)))
         (han.host:process-wait child)
         (list message (han.host:process-exit-code child)))
    (han.host:process-close child)))
;; => ("ready" 0)
```

| 操作 | 用法与返回值 |
| --- | --- |
| [`run-program-sync command &key input (output :string) (error-output :string) (ignore-error-status t)`](../reference/host/run-program-sync.zh-CN.md) | 等待命令结束。列表直接传入程序和参数，字符串作为 shell 命令。两个捕获通道分别返回字符串，第三值是正常退出时的整数状态码。传 `:ignore-error-status nil` 时，非零整数退出码会触发错误。 |
| [`run-program program &key arguments input directory environment`](../reference/host/run-program.zh-CN.md) | 启动子进程并返回 [`host-process`](../reference/host/host-process.zh-CN.md)。`program` 必须指向已有文件，需要按名称查找程序时可用 `han.os:find-executable`。传 `directory` 可使子进程在指定的已有目录运行，父进程保留原工作目录。省略 `environment` 会继承父环境，显式传入时各宿主接受的形式见符号页。 |
| [`process-status process`](../reference/host/process-status.zh-CN.md)、[`process-exit-code process`](../reference/host/process-exit-code.zh-CN.md) | 查询时不阻塞。状态依后端可能为 `:running`、`:exited` 或 `:unknown`。退出码尚不可用时返回 `nil`。 |
| [`process-wait process`](../reference/host/process-wait.zh-CN.md)、[`process-close process`](../reference/host/process-close.zh-CN.md) | 等待函数在子进程结束后返回原句柄。关闭函数释放本地资源和流，返回 `nil`，不会请求终止子进程。 |

**同步输入输出。** `input` 缺省时子进程读到 EOF，传字符流时提供其剩余内容，传 `t` 时使用 `*standard-input*`。也可传文件名指定输入文件。两个输出通道可分别设置，`:string` 捕获文本，`t` 或字符输出流会在命令结束后重放该通道的文本，相应返回值为 `nil`。捕获和重放使用临时文件，运行时需要可写的临时目录。

省略 `:input` 或传入 `nil` 时，Han 通过空临时文件提供 EOF。即使两个输出通道都直接写入指定文件，这种输入方式也需要可写的临时目录。

在 LispWorks、ECL 和 CCL 上传入 `"./worker"` 和子进程目录时，执行的是该目录中的文件。如果要在多个目录中运行同一份程序，可以传入可执行文件的绝对路径。显式提供的 `PWD` 和 `OLDPWD` 会作为环境变量传给子进程。在 Linux 的 LispWorks 8.1.2 中使用 `:directory` 时，需要有读取和进入指定目录的权限，还要能访问 `/proc/self/fd`。[工作目录与启动错误](../reference/host/run-program.zh-CN.md)

**异步管道。** 子进程写满任一输出管道时就可能阻塞。使用 `run-program` 时要同时读取两路，并用 `unwind-protect` 清理句柄。需要按字节收集两路输出、限制大小和运行时间时，优先使用 [han.process](process.zh-CN.md)。

| 句柄 API | 含义 |
| --- | --- |
| `host-process`、[`make-host-process &key backend native-handle pid input-stream output-stream error-stream exit-code signal-code`](../reference/host/make-host-process.zh-CN.md) | 结构体类型与构造器。一般使用 `run-program` 返回的已有句柄。 |
| [`host-process-backend process`](../reference/host/host-process-backend.zh-CN.md)、[`host-process-native-handle process`](../reference/host/host-process-native-handle.zh-CN.md) | 返回宿主关键字和由该 Lisp 实现管理的原生句柄。 |
| [`host-process-pid process`](../reference/host/host-process-pid.zh-CN.md) | 如后端提供，返回子进程的系统 PID。 |
| [`host-process-input-stream process`](../reference/host/host-process-input-stream.zh-CN.md)、[`host-process-output-stream process`](../reference/host/host-process-output-stream.zh-CN.md)、[`host-process-error-stream process`](../reference/host/host-process-error-stream.zh-CN.md) | 输入槽的值取决于宿主和启动参数，后两个访问器给出可读取的子进程标准输出与标准错误管道。 |

## 直接管理受控子进程

如果调用方有自己的事件循环，可用 [`start-child`](../reference/host/start-child.zh-CN.md) 获取受控句柄和诊断用 PID。后续操作都传这个句柄。每个句柄只交给一个调用方驱动。切勿用 `host-process`、自行构造的结构或 PID 代替句柄。

x86-64 Linux 上，`start-child` 及其两种上层调用均使用同一条启动路径。设置工作目录只改变子进程。缺少目标程序或工作目录时，启动条件的操作为 `:spawn`。如果系统不允许加载内嵌模块，操作为 `:launcher`。[部署要求](../upgrade-0.5.zh-CN.md)

程序使用绝对路径，每项参数保持独立，可指定子进程工作目录。默认继承父环境。用 `:environment-mode :merge` 加入或覆盖指定的变量，或用 `:replace` 只传指定的变量。两者都接收名称与值组成的字符串点对表，例如 `:environment '(("LANG" . "C") ("TAG" . ""))`。搭配 `:replace` 时传 `nil` 得到空环境。默认 stdin 接空设备，stdout 和 stderr 各接一条管道。

`:input` 可设为 `:null` 或 `:inherit`，不提供 stdin 管道。`:output` 和 `:error-output` 除这两者外还各自接受 `:pipe`。继承时传递对应的系统描述符，其他描述符在启动时关闭。若程序要启动自己的另一个实例，请提供可信的绝对路径。原命令行的首项可能指向解释器或使用别名。

| 操作 | 用法与返回值 |
| --- | --- |
| [`read-child-events`](../reference/host/read-child-events.zh-CN.md) | 一次观察两条管道，按 stdout、stderr 的顺序分别返回一个字节块、`:eof` 或 `nil`。`nil` 仅表示本次没有事件。记住每条管道的 EOF，继续读取另一条。 |
| [`child-status`](../reference/host/child-status.zh-CN.md) | 返回状态、退出码或信号编号、等待是否超时。默认立即查询。等待超时不会终止程序。在排空管道前不要无限期等待程序结束。 |
| [`monotonic-time`](../reference/host/monotonic-time.zh-CN.md) | 用两次读数的秒数差计算经过时间，避免把等待期限与日历时间混用。 |
| [`terminate-child`](../reference/host/terminate-child.zh-CN.md) | 向仍在运行的直接子进程请求终止，`:force t` 请求强制终止。随后另查状态，不能据此推断后代进程已经结束。 |
| [`close-child`](../reference/host/close-child.zh-CN.md) | 释放本地管道，必要时移交回收工作。可以重复关闭，不会请求终止。关闭前先取得所需的状态和数据。 |
| [`reap-pending-children`](../reference/host/reap-pending-children.zh-CN.md) | 查询异常收尾后暂存的等待记录。下次启动前也会查询一次。非局部退出时无法带回句柄，可在关闭时传 `:defer-on-error t`。 |

捕获 [`child-process-error`](../reference/host/child-process-error.zh-CN.md) 后，用 [`child-error-operation`](../reference/host/child-error-operation.zh-CN.md) 和 [`child-error-errno`](../reference/host/child-error-errno.zh-CN.md) 判断失败的操作和可用的系统错误号。启动失败和程序实际退出 127 是两种不同结果。若 [`child-error-token`](../reference/host/child-error-token.zh-CN.md) 返回句柄，程序已启动，移交回收时失败。保留句柄，等待结束或重试关闭，切勿重新启动。

## 查询或配置当前 Lisp 进程

| 操作 | 用法与返回值 |
| --- | --- |
| [`argv &optional keep-first`](../reference/host/argv.zh-CN.md) | 默认从宿主的参数列表中去掉首项，传真值可保留代表程序的首项。ECL 按 UTF-8 解码每个完整的操作系统实参，包括空字符串和长参数，CCL 的列表保留内核处理后仍可见的启动选项。以 `--` 分隔脚本实参时，应用实参在此分隔符之后。 |
| [`getenv name`](../reference/host/getenv.zh-CN.md)、[`cwd`](../reference/host/cwd.zh-CN.md)、[`current-process-id`](../reference/host/current-process-id.zh-CN.md) | 分别返回环境变量的字符串值或 `nil`、当前目录名称字符串或 `nil`、当前 Lisp 进程的系统 PID。 |
| [`working-directory-pathname`](../reference/host/working-directory-pathname.zh-CN.md)、[`pathname-directory-list`](../reference/host/pathname-directory-list.zh-CN.md) | 前者解析 Lisp 工作目录，失败时报错；后者取得 pathname 的目录层级，无须访问文件系统。 |
| [`current-user`](../reference/host/current-user.zh-CN.md)、[`home-directory`](../reference/host/home-directory.zh-CN.md) | 分别取得用户名和已存在的主目录名称字符串；无法取得时返回 `nil`。 |
| [`find-executable`](../reference/host/find-executable.zh-CN.md)、[`shell-command-argv`](../reference/host/shell-command-argv.zh-CN.md) | 查找程序时以多个值返回不同的候选路径；需要 shell 解释命令时构造对应的 argv。 |
| [`with-open-utf8-file`](../reference/host/with-open-utf8-file.zh-CN.md) | 打开 UTF-8 字符文件，流的作用域和宏体返回值与 `with-open-file` 一致。 |
| [`unicode-scalar-char`](../reference/host/unicode-scalar-char.zh-CN.md)、[`char-unicode-scalar`](../reference/host/char-unicode-scalar.zh-CN.md) | 在 Unicode 标量和 Lisp 字符之间转换；没有映射时返回 `nil`。 |
| [`standard-input-terminal-p`](../reference/host/standard-input-terminal-p.zh-CN.md)、[`standard-output-terminal-p`](../reference/host/standard-output-terminal-p.zh-CN.md)、[`standard-error-terminal-p`](../reference/host/standard-error-terminal-p.zh-CN.md) | 判断文件描述符 0、1 或 2 是否连接终端。重新绑定 Lisp 的标准流不会影响查询结果。 |
| [`prepare-runtime-io`](../reference/host/prepare-runtime-io.zh-CN.md)（宏）、[`configure-runtime-io`](../reference/host/configure-runtime-io.zh-CN.md) | 在交付的 CLI 入口先调用 prepare，再调用 configure。LispWorks 下前者设置完整字符类型和 UTF-8 控制台策略，后者还将 `*standard-output*`、`*error-output*` 和 `*trace-output*` 绑定到实际文件描述符，trace 写入标准错误。SBCL、ECL 和 CCL 下二者均返回 `t`，保留原流。 |
| [`with-character-output-to-string (stream) &body body`](../reference/host/with-character-output-to-string.zh-CN.md) | 宏。将字符写入局部输出流，返回完整字符类型的字符串，可以保留非 ASCII 字符。 |
| [`escape-sh-token value`](../reference/host/escape-sh-token.zh-CN.md) | 返回能作为 POSIX shell 单个参数的引号形式，保留参数中的单引号，`nil` 表示空参数。 |
| [`quit &optional (code 0)`](../reference/host/quit.zh-CN.md) | 刷新标准输出和标准错误后退出。刷新标准输出报错时，请求的成功状态 0 改为 1，显式指定的非零状态按原值返回。最后一次刷新标准错误只尽力写出，适用于可选进度提示。 |
| [`*supported-implementations*`](../reference/host/var-supported-implementations.zh-CN.md)、[`unsupported-host-function`](../reference/host/unsupported-host-function.zh-CN.md) | 变量列出 `"SBCL"`、`"LispWorks"`、`"ECL"` 和 `"CCL"`。所有适配器都定义此错误类型。回退后端在调用未支持的原语时触发该条件。 |
| [`help &optional stream`](../reference/host/help.zh-CN.md)、[`version &optional stream`](../reference/host/version.zh-CN.md) | 返回帮助文本或版本字符串，默认同时写到 `*standard-output*`，传 `nil` 只取字符串。 |

在可执行程序最外层使用 [`with-cli-error-boundary`](../reference/host/with-cli-error-boundary.zh-CN.md)。正常完成时保留全部返回值，未处理错误会先尝试写到标准错误，再请求以状态 1 退出。库函数不应主动决定整个进程的退出策略。进程构造器和原生句柄属于高级接口，原生句柄只能由所属后端解释。

## 文件名的两种表示

| 操作 | 文件名的传法 |
| --- | --- |
| `file-info`、字节读写、锁、追加行和外部程序参数 | 保留原始 Unix 文件名。持有物理 pathname 时，用 `native-namestring` 转换。 |
| `with-open-utf8-file`、JSON 文件读写、文件摘要和打开 ZIP | 使用 CL 路径指示符。字符串按 CL 名称字符串解析，转义可能选中另一个文件，通配语法可能触发错误。 |
| `home-directory` 和 `temporary-directory` | 环境变量按 Unix 字面目录名读取，跳过空值。前者返回 CL 名称字符串或 `nil`，后者返回目录 pathname。 |

要把非空的 CL 名称字符串 `s` 交给操作系统，用 `(han.host:native-namestring (pathname s))`。直接把字符串传给 `native-namestring` 会保留全部转义字符。部分实现无法将某些原生文件名表示为具体 pathname。例如，ECL 26.5.5 会把目录名中的反斜杠视为通配字符。环境目录被解析为通配 pathname 时，Han 会发出 `file-error`。

CL 解析器可能把字面文件名 `letter\a.json` 解析为 `lettera.json`。可以用原始文件名读写字节，再将内容交给摘要和 JSON 接口。下面两个数字都是 ASCII 字符。处理一般 JSON 文本时，应先按 UTF-8 解码。

```lisp
(let* ((root (han.host:make-private-directory (han.host:temporary-directory)))
       (name (concatenate 'string root "letter\\a.json"))
       (data (han.digest:hex-to-octets "3131")))
  (unwind-protect
       (progn
         (han.host:write-file-octets-exclusive name data)
         (let ((bytes (han.host:read-regular-file-octets name :max-bytes 2)))
           (list (equal (han.digest:sha256-octets bytes)
                        (han.digest:sha256-octets data))
                 (han.json:parse-json (map 'string #'han.host:unicode-scalar-char bytes)))))
    (han.host:delete-directory-tree-checked root)))
;; => (T 11)
```

## 在文件锁保护下追加记录

`(append-utf8-line path line)` 创建缺少的父目录，将字符串以 UTF-8 追加到文件，再写入一个换行符，最后返回文件 pathname。字符串路径按操作系统文件名处理。`line` 中已有的换行会保留，需要每次恰好追加一行时，记录本身应去掉行终止符。[追加 UTF-8 文本行](../reference/host/append-utf8-line.zh-CN.md)

`(call-with-exclusive-file-lock lock-path function :timeout 5)` 获取独占文件锁，调用无参函数，返回该函数的全部返回值。所有合作进程须始终使用同一个锁文件，两次调用之间也应保留它。例如，写事件日志的各进程可传入 `(lambda () (han.host:append-utf8-line log-path record))`。函数正常返回或报错均会释放锁。等待时间以秒计，必须非负，默认五秒，传零只尝试一次。超时仍未取得锁则报错。此操作在 macOS 和 Linux 的受支持 Lisp 实现上使用 `flock`。[独占文件锁](../reference/host/call-with-exclusive-file-lock.zh-CN.md)

[`file-lock-timeout`](../reference/host/file-lock-timeout.zh-CN.md) 是 [`file-lock-error`](../reference/host/file-lock-error.zh-CN.md) 和 `simple-error` 的子类。用[操作](../reference/host/file-lock-error-operation.zh-CN.md)、[原始路径](../reference/host/file-lock-error-path.zh-CN.md)和[系统错误编号](../reference/host/file-lock-error-errno.zh-CN.md)区分打开失败、获取失败和超时。回调自己发出的错误会原样传播，包括内层锁的错误。

需要将物理 pathname 交给操作系统时，使用 [`native-namestring`](../reference/host/native-namestring.zh-CN.md)。已有字面文件名字符串直接传原串。CL 表示中多出的转义字符可能指向另一个文件。使用特殊字符路径的并发写入者升级前，应先停下旧写入者，核对各版本的锁文件是否一致。

## 读取和发布二进制文件

在自己控制的目录中写一份记录，再检查输入是否只有一个硬链接。写入接口接收 `(vector (unsigned-byte 8))`。读取接口在同一打开对象上确认文件类型、核对上限并复查属性，额外核对路径身份。

```lisp
(let* ((dir (han.host:make-private-directory (han.host:temporary-directory)))
       (path (concatenate 'string dir "journal")))
  (unwind-protect
       (progn
         (han.host:write-file-octets-atomically
          path (make-array 3 :element-type '(unsigned-byte 8)
                             :initial-contents '(0 255 10)))
         (multiple-value-bind (data info)
             (han.host:read-regular-file-octets
              path :max-bytes 1024 :check (lambda (m) (= (getf m :nlink) 1)))
           (list (coerce data 'list) (getf info :size))))
    (han.host:delete-directory-tree-checked dir)))
;; => ((0 255 10) 3)
```

这些操作接受 Unix 原始文件名或具体物理 pathname。读取会拒绝末端符号链接。调用者须控制父目录及中间路径，并防止发布和改权限期间目录项被调换。读取只能发现检查点可见的变化。写入采用原始字节。`:sync t` 在关闭前对同一文件执行 `fsync`，不包含父目录同步，也不承诺断电后的完整持久性。

| 操作 | 约定 |
| --- | --- |
| [`make-private-directory parent`](../reference/host/make-private-directory.zh-CN.md) | 新建私有目录，权限为 0700。返回以 `/` 结尾的字面路径字符串。 |
| [`create-directory path &key mode`](../reference/host/create-directory.zh-CN.md) | 独占创建一级目录，父目录须已存在。默认权限为 0700。 |
| [`file-info path &key follow-links`](../reference/host/file-info.zh-CN.md) | 返回属性列表。默认查看末端链接本身，指定 `:follow-links t` 查看目标。 |
| [`read-regular-file-octets path &key max-bytes check`](../reference/host/read-regular-file-octets.zh-CN.md) | 必须给出非负字节上限。可先用谓词核对属性。返回原始字节与已核对的属性。 |
| [`write-file-octets-exclusive path octets &key mode sync`](../reference/host/write-file-octets-exclusive.zh-CN.md) | 独占创建文件，同名项已存在就失败。默认权限为 0600，默认不做文件同步。 |
| [`write-file-octets-atomically path octets &key mode sync`](../reference/host/write-file-octets-atomically.zh-CN.md) | 在同目录写好暂存文件，再原子替换。默认权限为 0600，默认先同步文件。 |
| [`set-file-permissions path mode`](../reference/host/set-file-permissions.zh-CN.md) | 设置普通文件或目录的权限，范围 0000–0777。 |
| [`user-id &key effective`](../reference/host/user-id.zh-CN.md) | 获取真实用户的数字 ID，指定 `:effective t` 可获取有效用户 ID。 |
| [`secure-random-bytes count`](../reference/host/secure-random-bytes.zh-CN.md) | 从系统随机源获取指定数量的字节，无法完成时明确报错。 |

捕获 [`file-operation-error`](../reference/host/file-operation-error.zh-CN.md) 后，用 [`file-operation-error-operation`](../reference/host/file-operation-error-operation.zh-CN.md) 判断失败阶段，用 [`file-operation-error-errno`](../reference/host/file-operation-error-errno.zh-CN.md) 读取可用的系统错误号。原子替换阶段继续使用 [`atomic-replacement-error`](../reference/host/atomic-replacement-error.zh-CN.md)。

## 文件系统操作

替换失败时，仍可按 `file-error` 捕获 [`atomic-replacement-error`](../reference/host/atomic-replacement-error.zh-CN.md)，也可读取具体的[错误原因](../reference/host/atomic-replacement-error-reason.zh-CN.md)。

发布文件时，先在目标所在的文件系统上写好并关闭暂存的普通文件。把暂存文件名和确切的目标文件名作为字面字符串传给 `(han.host:atomic-replace-file source target)`，例如用 `staged.tmp` 替换无后缀的 `launcher`。目标沿用暂存文件的权限位，因此应在调用前给暂存的启动器设置可执行权限。已经打开旧文件的读者可以继续读完，切换之后打开目标文件的读者会读到完整的新内容。

哪些文件允许覆盖由应用决定。调用期间，应用还须确保其他写入者不会更换源和目标的目录项或其父目录。两个文件的父目录都必须已经存在。跨文件系统或目标为目录时，函数发出 `file-error` 并保留两边原状。符号页附有创建目标、在旧读者仍持有文件时执行替换，以及处理错误的可运行示例。[原子替换文件](../reference/host/atomic-replace-file.zh-CN.md)

| 操作 | 用法与返回值 |
| --- | --- |
| [`file-exists-p path`](../reference/host/file-exists-p.zh-CN.md)、[`directory-exists-p path`](../reference/host/directory-exists-p.zh-CN.md) | 返回符合类型的文件或目录 pathname，未探测到时返回 `nil`。 |
| [`directory-files directory`](../reference/host/directory-files.zh-CN.md)、[`subdirectories directory`](../reference/host/subdirectories.zh-CN.md) | 分别返回直接子文件和子目录的 pathname 列表。 |
| [`copy-file source target`](../reference/host/copy-file.zh-CN.md) | 按字节复制，创建父目录，覆盖已有目标，返回传入的 target。 |
| [`atomic-replace-file source target`](../reference/host/atomic-replace-file.zh-CN.md) | 将准备好的普通文件原子迁移到指定名称。目标可以不存在或为已有普通文件，成功返回 `t`。 |
| [`delete-directory-tree-checked directory &key (if-does-not-exist :ignore)`](../reference/host/delete-directory-tree-checked.zh-CN.md) | 删除由调用方管理的目录树。拒绝末段为符号链接的路径，带尾斜线时也拒绝。调用方必须控制父目录并排除路径被并发替换的情况。 |
| [`delete-directory-tree directory &key (validate t) (if-does-not-exist :ignore)`](../reference/host/delete-directory-tree.zh-CN.md) | 通过 Unix `rm` 递归删除目录，成功返回 `t`。默认校验会拒绝文件系统根目录。目标不存在时，`:ignore` 返回 `nil`，`:error` 报错。 |
| [`temporary-directory`](../reference/host/temporary-directory.zh-CN.md) | 依次选用 `TMPDIR`、`TEMP`、`TMP` 中第一个非空的 Unix 字面目录名，默认 `/tmp/`，返回目录 pathname。 |

实现细节和更多例子见[包定义](../../host/package.lisp)、[共用实现](../../host/common.lisp)、[SBCL 适配](../../host/sbcl.lisp)、[LispWorks 适配](../../host/lispworks.lisp)、[ECL 适配](../../host/ecl.lisp)、[CCL 适配](../../host/ccl.lisp)、[受控子进程](../../host/child.lisp)、[文件操作](../../host/files.lisp)、[宿主测试](../../host/test.lisp)和[文件测试](../../tests/files.lisp)。

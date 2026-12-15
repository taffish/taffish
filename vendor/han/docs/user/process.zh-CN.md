# han.process · 监管子进程和启动后台程序

[用户手册](README.zh-CN.md) · [English](process.md) · [包的符号索引](../reference/README.zh-CN.md#process)

| 需要什么 | 使用哪个入口 |
| --- | --- |
| 以文本形式得到 stdout、stderr 和退出码 | [`han.os:run-program`](../reference/os/run-program.zh-CN.md) |
| 限制时间和字节数，在运行中取消，按通道取得字节和状态 | [`run-program-supervised`](../reference/process/run-program-supervised.zh-CN.md) |
| 独立启动，无需读取输出或等待结束 | [`start-background-program`](../reference/process/start-background-program.zh-CN.md) |
| 自行驱动事件循环并管理管道 | [`han.host:start-child`](../reference/host/start-child.zh-CN.md) |

## 把程序退出和收集结束分开看

本包的监管入口负责读取管道、等待以及回收直接子进程。它返回一个 [`result`](../reference/process/result.zh-CN.md) 对象。程序即使以非零状态退出，两个通道的数据也可能完整。下例显式启动 shell，向 stdout 写两个非文本字节，向 stderr 写一条诊断，最后以状态 7 退出。

```lisp
(let ((r (han.process:run-program-supervised
          '("/bin/sh" "-c" "printf '\\000\\377'; printf warn >&2; exit 7")
          :timeout 5 :max-output-bytes 64)))
  (list (han.process:result-reason r)
        (han.process:result-state r)
        (han.process:result-code r)
        (han.process:result-stdout-status r)
        (coerce (han.process:result-stdout r) 'list)
        (han.process:result-stderr-status r)
        (coerce (han.process:result-stderr r) 'list)))
;; => (:COMPLETED :EXITED 7 :COMPLETE (0 255) :COMPLETE (119 97 114 110))
```

| 要核对的内容 | 如何解读 |
| --- | --- |
| [`result-reason`](../reference/process/result-reason.zh-CN.md) | `:completed` 表示已观察到退出或信号终止，捕获的通道也都已读到 EOF。其他原因有 `:output-limit`、`:cancelled`、`:timeout`、`:drain-timeout` 和 `:error`。 |
| [`result-state`](../reference/process/result-state.zh-CN.md) | `:exited` 时查看 [`result-code`](../reference/process/result-code.zh-CN.md)，`:signaled` 时查看 [`result-signal`](../reference/process/result-signal.zh-CN.md)。其余情况相应字段为 `nil`。`:running` 或 `:unknown` 表示未确认终止。 |
| [`result-stdout`](../reference/process/result-stdout.zh-CN.md)、[`result-stderr`](../reference/process/result-stderr.zh-CN.md) | 每路返回各自的字节向量。捕获到空输出时向量长度为零，未捕获时返回 `nil`。只保证每一路内部的顺序。 |
| [`result-stdout-status`](../reference/process/result-stdout-status.zh-CN.md)、[`result-stderr-status`](../reference/process/result-stderr-status.zh-CN.md) | 只有 `:complete` 表示完整。`:truncated` 表示有超出限额的字节，`:incomplete` 表示尚未见到 EOF。两者只能提供前缀。`:uncaptured` 表示该通道未接捕获管道。 |
| [`result-reaped-p`](../reference/process/result-reaped-p.zh-CN.md) | 反映本次调用是否已确认回收直接子进程。后代进程的状态要另行核实。 |

## 限制输出

为每条捕获管道提供非负整数上限。可设总量 `:max-output-bytes`，或按通道设 `:max-stdout-bytes` 和 `:max-stderr-bytes`。两种限制可以同时使用。零允许空输出。恰好填满可以成功，再多一个字节就停止收集。[`result-limit`](../reference/process/result-limit.zh-CN.md) 记录先触发的 `:stdout`、`:stderr` 或 `:combined`。同一个字节同时越过两种限制时记录通道限制。同一轮两路都有数据时，stdout 先使用共享预算。

```lisp
(let ((r (han.process:run-program-supervised
          '("/usr/bin/printf" "%s" "ABCD")
          :timeout 5 :max-stdout-bytes 3 :error-output :null)))
  (list (han.process:result-reason r)
        (han.process:result-limit r)
        (han.process:result-stdout-status r)
        (coerce (han.process:result-stdout r) 'list)
        (han.process:result-stderr-status r)))
;; => (:OUTPUT-LIMIT :STDOUT :TRUNCATED (65 66 67) :UNCAPTURED)
```

## 指定程序、环境和管道

x86-64 Linux 上，监管与后台启动共用内嵌的启动模块。无需在工作目录、HOME 或临时目录写文件。系统无法加载模块时，`child-process-error` 的操作为 `:launcher`，目标程序尚未执行。受监管程序启动后主动退出 127 时，`result-state` 为 `:exited`，`result-code` 为 127。后台启动成功只返回 PID。详见[部署要求](../upgrade-0.5.zh-CN.md)。

两种启动入口都接收非空列表。首项是可执行文件的绝对路径，后面各项是独立字符串。空格、空参数和特殊字符按原样传递。Han 不搜索 PATH，也不自动拼成 shell 命令。`:directory` 只设置子进程的工作目录。

- `:environment-mode :inherit` 是默认值，不能附带非空覆盖表。
- 用 `:merge` 增补或覆盖继承的变量，例如 `:environment '(("LANG" . "C") ("LABEL" . ""))`。
- 用 `:replace` 只传指定项，配合 `:environment nil` 得到空环境。键必须非空、唯一且不含等号。值可以为空或含等号。传给系统的字符串都不能含 NUL。

监管时 stdin 默认接空设备，stdout 和 stderr 默认各接一条管道。`:input` 可选 `:null` 或 `:inherit`，`:output` 和 `:error-output` 还可选 `:pipe`。继承使用相应的系统描述符。Han 0.5 不提供异步 stdin 管道。字节如何解码、消息如何分段由应用决定。

## 超时、取消和收尾

期限以非负实数秒表示。`:timeout` 默认 `nil`，没有运行期限。从确认启动后计时，零只给一次即时观察的机会。`:cancel-p` 接受一个无参函数，返回真请求取消。它在调用线程中执行，应迅速返回，避免阻塞。

- 两路先结束，仍要等子进程。若子进程先退出，可能有后代进程仍持有管道。`:drain-timeout` 默认再给一秒读尾部，原有运行期限继续生效。超时后检查每路的完整性。
- 每轮先检查是否超限。若子进程状态未知，以 `:error` 结束收集。已确认完整结束就停止。其他情况下，同轮观察到的取消优先于运行超时，运行超时优先于尾部超时。
- 提前停止时只向仍在运行的直接子进程请求 TERM。`:grace-period` 默认一秒。宽限后仍在运行则请求 KILL，再等至多一秒。收尾时不再保留新字节。启动、应用回调和收尾都可能使总耗时超过 `:timeout`。

## 启动后台程序

后台启动建立独立会话，三路标准描述符都接空设备，关闭其他描述符，由宿主负责回收。父程序退出后，后台任务仍可继续运行。返回的 PID 仅供诊断。需要确认工作完成时，使用应用自己的回执。

```lisp
(plusp (han.process:start-background-program
        '("/usr/bin/true") :environment-mode :replace :environment nil))
;; => T
```

在 ECL 上，首次需要移交等待时，Han 会启动一个共用线程。长任务仍在运行时，它也能回收已经退出的短任务。线程在空闲时休眠，保留到 Lisp 进程退出。

## 处理错误

- 无效参数或缺少输出上限会在启动前报错。捕获 [`han.host:child-process-error`](../reference/host/child-process-error.zh-CN.md) 后，先看 [`child-error-token`](../reference/host/child-error-token.zh-CN.md)。若非空，程序已启动，但移交回收失败。保留该句柄，按[宿主操作](host.zh-CN.md)等待或重试关闭，切勿重新启动。不确定是否已经执行时，先核对外部结果。
- 监管期间宿主操作或收尾失败可能触发 [`supervision-error`](../reference/process/supervision-error.zh-CN.md)。从 [`supervision-error-cause`](../reference/process/supervision-error-cause.zh-CN.md) 取原始错误，从 [`supervision-error-result`](../reference/process/supervision-error-result.zh-CN.md) 取部分结果，再用 [`result-cleanup-error`](../reference/process/result-cleanup-error.zh-CN.md) 查看收尾阶段的首个错误。取消回调自行发出的错误或非局部退出在收尾后继续传播。
- 单独检查 [`result-close-error`](../reference/process/result-close-error.zh-CN.md)。若条件带有句柄，完成等待后再次关闭。宽限期内管道出错仍按原期限收尾。若回调非局部退出，无法返回结果，且等待移交失败，宿主会暂存等待记录。长期服务若不再启动子进程，可定期调用 [`reap-pending-children`](../reference/host/reap-pending-children.zh-CN.md)。

目标平台为 Apple Silicon macOS 与 x86-64 Linux。原生启动依赖系统 C 库提供的操作，移植或更新 Lisp 实现时要复查[进程回收和描述符继承](../developer/README.zh-CN.md#受控子进程的所有权)。Apple Silicon 上的 CCL 曾发生[宿主进程偶发退出异常](../developer/README.zh-CN.md#apple-silicon-上的-ccl-进程退出)。调用程序的退出状态和它启动的子进程状态要分开验证。

在 REPL 使用 [`help`](../reference/process/help.zh-CN.md) 和 [`version`](../reference/process/version.zh-CN.md) 查询用法与版本。[实现](../../process/supervise.lisp) · [测试](../../process/test.lisp)

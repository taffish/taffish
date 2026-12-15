# `han.process:start-background-program`

[English](start-background-program.md)

*函数*

## 语法

```text
(han.process:start-background-program command &key directory
                                      (environment-mode :inherit) environment) → pid
```

## 说明

以独立会话启动绝对路径的可执行程序。三个标准流均连接空设备，其他描述符关闭。环境和目录选项沿用 `han.host:start-child`。父进程存活时宿主负责回收，父进程退出后工作程序可以继续。返回 PID 只标识这次启动，不能据此判断任务完成或发送信号。交接结果不明时不要自动重发。

若转交回收责任失败，从 `:reaper` 条件中用 `han.host:child-error-token` 取回令牌，完成等待后重试关闭。此时程序已启动。

[进程监管](../../user/process.zh-CN.md)

x86-64 Linux 在准备内嵌模块失败时会在目标执行前报告 `:launcher`，缺少程序或工作目录时报告 `:spawn`。后台接口不返回退出状态。[运行要求](../../upgrade-0.5.zh-CN.md)

在 ECL 上，首次移交尚未完成的等待时会启动一个共用的 Lisp 线程。它会保留到 Lisp 退出，空闲时休眠。

## 示例

启动静默工作程序。

```lisp
(plusp (han.process:start-background-program '("/usr/bin/true")))
;; => t
```

请求空环境。

```lisp
(integerp (han.process:start-background-program '("/usr/bin/true")
                                                :directory "/" :environment-mode :replace))
;; => t
```

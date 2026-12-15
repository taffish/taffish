# `han.process:run-program-supervised`

[English](run-program-supervised.md)

*函数*

## 语法

```text
(han.process:run-program-supervised command &key directory (environment-mode :inherit)
    environment (input :null) (output :pipe) (error-output :pipe)
    max-output-bytes max-stdout-bytes max-stderr-bytes
    timeout cancel-p (grace-period 1) (drain-timeout 1)) → result
```

## 说明

运行绝对路径程序，逐项传入字面参数。目录、环境和通道使用 `han.host:start-child` 的约定。每个捕获通道都需要非负整数的单独或合计字节预算。超过限制一个字节即停止收集，未设所需上限发出 `simple-error`。分别检查两路字节向量和完整性。

TIMEOUT 以秒为单位，自启动成功起计，默认 `nil` 不设置运行期限。无参非阻塞函数 CANCEL-P 返回真时请求取消。进程退出后给尾部数据 DRAIN-TIMEOUT 秒。提前结束时先请求 TERM，等 GRACE-PERIOD 秒后仍运行则请求 KILL，再等至多一秒。非零退出和信号体现在结果中。宿主启动失败发出 `han.host:child-process-error`，监管失败可通过 `supervision-error` 取得部分结果。回调自己的错误在清理后原样传播。

[进程监管](../../user/process.zh-CN.md)

若取得部分结果，还要检查 [`result-close-error`](result-close-error.zh-CN.md)。后续移交失败的条件可能携带唯一可继续等待的句柄。

x86-64 Linux 上，准备内嵌模块失败时会报告 `:launcher`，缺少程序或工作目录时报告 `:spawn`。程序成功启动后主动退出 127 时，返回结果的 `result-code` 为 127。[运行要求](../../upgrade-0.5.zh-CN.md)

## 示例

读取有上限的二进制结果。

```lisp
(coerce (han.process:result-stdout
         (han.process:run-program-supervised '("/usr/bin/printf" "AB") :max-output-bytes 64)) 'list)
;; => (65 66)
```

观察非零退出。

```lisp
(han.process:result-code
 (han.process:run-program-supervised '("/bin/sh" "-c" "exit 12") :max-output-bytes 64))
;; => 12
```

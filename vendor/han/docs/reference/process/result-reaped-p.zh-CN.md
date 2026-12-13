# `han.process:result-reaped-p`

[English](result-reaped-p.md)

*读取函数*

## 语法

```text
(han.process:result-reaped-p result) → boolean
```

## 说明

仅当已回收直接子进程时返回真。此值不能说明后代进程是否已结束。

[进程监管](../../user/process.zh-CN.md)

若取得部分结果，还要检查 [`result-close-error`](result-close-error.zh-CN.md)。后续移交失败的条件可能携带唯一可继续等待的句柄。

## 示例

观察无输出程序。

```lisp
(han.process:result-reaped-p
 (han.process:run-program-supervised '("/usr/bin/true") :max-output-bytes 64))
;; => t
```

观察信号终止。

```lisp
(han.process:result-reaped-p
 (han.process:run-program-supervised '("/bin/sh" "-c" "kill -TERM $$") :max-output-bytes 64))
;; => t
```

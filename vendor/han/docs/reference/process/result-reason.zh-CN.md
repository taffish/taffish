# `han.process:result-reason`

[English](result-reason.md)

*读取函数*

## 语法

```text
(han.process:result-reason result) → keyword
```

## 说明

说明停止收集的原因，取值为 `:completed`、`:timeout`、`:cancelled`、`:output-limit`、`:drain-timeout` 或 `:error`。自然结束仍须检查退出码。

[进程监管](../../user/process.zh-CN.md)

## 示例

令程序以 12 退出。

```lisp
(han.process:result-reason
 (han.process:run-program-supervised '("/bin/sh" "-c" "exit 12") :max-output-bytes 64))
;; => :completed
```

超过合计预算。

```lisp
(han.process:result-reason
 (han.process:run-program-supervised '("/usr/bin/printf" "AB") :max-output-bytes 1))
;; => :output-limit
```

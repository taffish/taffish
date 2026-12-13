# `han.process:result-stderr-status`

[English](result-stderr-status.md)

*读取函数*

## 语法

```text
(han.process:result-stderr-status result) → keyword
```

## 说明

标准错误独立记录 `:complete`、`:truncated`、`:incomplete` 或 `:uncaptured`。只有 `:complete` 确认完整读到 EOF。

[进程监管](../../user/process.zh-CN.md)

## 示例

写入标准错误。

```lisp
(han.process:result-stderr-status
 (han.process:run-program-supervised '("/bin/sh" "-c" "printf Z >&2") :max-output-bytes 64))
;; => :complete
```

丢弃两路输出。

```lisp
(han.process:result-stderr-status
 (han.process:run-program-supervised '("/usr/bin/true") :output :null :error-output :null))
;; => :uncaptured
```

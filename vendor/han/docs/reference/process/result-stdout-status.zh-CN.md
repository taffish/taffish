# `han.process:result-stdout-status`

[English](result-stdout-status.md)

*读取函数*

## 语法

```text
(han.process:result-stdout-status result) → keyword
```

## 说明

标准输出在 EOF 时为 `:complete`，超限截断为 `:truncated`，未读到 EOF 为 `:incomplete`，未捕获为 `:uncaptured`。

[进程监管](../../user/process.zh-CN.md)

## 示例

观察无输出程序。

```lisp
(han.process:result-stdout-status
 (han.process:run-program-supervised '("/usr/bin/true") :max-output-bytes 64))
;; => :complete
```

超过合计预算。

```lisp
(han.process:result-stdout-status
 (han.process:run-program-supervised '("/usr/bin/printf" "AB") :max-output-bytes 1))
;; => :truncated
```

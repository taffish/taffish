# `han.process:result-limit`

[English](result-limit.md)

*读取函数*

## 语法

```text
(han.process:result-limit result) → keyword or nil
```

## 说明

输出超限时指出 `:stdout`、`:stderr` 或 `:combined`。其他情况返回 `nil`。同一字节同时触发单路和合计限制时，优先报告单路。

[进程监管](../../user/process.zh-CN.md)

## 示例

超过合计预算。

```lisp
(han.process:result-limit
 (han.process:run-program-supervised '("/usr/bin/printf" "AB") :max-output-bytes 1))
;; => :combined
```

分别设置限额。

```lisp
(han.process:result-limit
 (han.process:run-program-supervised '("/usr/bin/printf" "AB") :max-stdout-bytes 0 :max-stderr-bytes 0))
;; => :stdout
```

# `han.process:result-limit`

[简体中文](result-limit.zh-CN.md)

*Reader*

## Syntax

```text
(han.process:result-limit result) → keyword or nil
```

## Description

For an output limit, identifies `:stdout`, `:stderr` or `:combined`. Otherwise returns `nil`. A per-channel limit wins a tie on the same byte.

[Process supervision](../../user/process.md)

## Examples

Exceed the shared budget.

```lisp
(han.process:result-limit
 (han.process:run-program-supervised '("/usr/bin/printf" "AB") :max-output-bytes 1))
;; => :combined
```

Set individual limits.

```lisp
(han.process:result-limit
 (han.process:run-program-supervised '("/usr/bin/printf" "AB") :max-stdout-bytes 0 :max-stderr-bytes 0))
;; => :stdout
```

# `han.process:result-reason`

[简体中文](result-reason.zh-CN.md)

*Reader*

## Syntax

```text
(han.process:result-reason result) → keyword
```

## Description

Why collection stopped. Values are `:completed`, `:timeout`, `:cancelled`, `:output-limit`, `:drain-timeout` or `:error`. Completion alone does not imply exit code zero.

[Process supervision](../../user/process.md)

## Examples

Let a program exit with code 12.

```lisp
(han.process:result-reason
 (han.process:run-program-supervised '("/bin/sh" "-c" "exit 12") :max-output-bytes 64))
;; => :completed
```

Exceed the shared budget.

```lisp
(han.process:result-reason
 (han.process:run-program-supervised '("/usr/bin/printf" "AB") :max-output-bytes 1))
;; => :output-limit
```

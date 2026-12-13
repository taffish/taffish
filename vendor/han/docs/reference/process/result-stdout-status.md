# `han.process:result-stdout-status`

[简体中文](result-stdout-status.zh-CN.md)

*Reader*

## Syntax

```text
(han.process:result-stdout-status result) → keyword
```

## Description

Standard output can be `:complete` at EOF, `:truncated` after exceeding a limit, `:incomplete` before EOF or `:uncaptured` for a non-pipe.

[Process supervision](../../user/process.md)

## Examples

Observe a silent program.

```lisp
(han.process:result-stdout-status
 (han.process:run-program-supervised '("/usr/bin/true") :max-output-bytes 64))
;; => :complete
```

Exceed the shared budget.

```lisp
(han.process:result-stdout-status
 (han.process:run-program-supervised '("/usr/bin/printf" "AB") :max-output-bytes 1))
;; => :truncated
```

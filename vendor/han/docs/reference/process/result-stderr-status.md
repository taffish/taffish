# `han.process:result-stderr-status`

[简体中文](result-stderr-status.zh-CN.md)

*Reader*

## Syntax

```text
(han.process:result-stderr-status result) → keyword
```

## Description

Standard error can be `:complete`, `:truncated`, `:incomplete` or `:uncaptured` independently of standard output. Only `:complete` confirms EOF without truncation.

[Process supervision](../../user/process.md)

## Examples

Write to standard error.

```lisp
(han.process:result-stderr-status
 (han.process:run-program-supervised '("/bin/sh" "-c" "printf Z >&2") :max-output-bytes 64))
;; => :complete
```

Discard both channels.

```lisp
(han.process:result-stderr-status
 (han.process:run-program-supervised '("/usr/bin/true") :output :null :error-output :null))
;; => :uncaptured
```

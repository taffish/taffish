# `han.process:result-signal`

[简体中文](result-signal.zh-CN.md)

*Reader*

## Syntax

```text
(han.process:result-signal result) → integer or nil
```

## Description

The signal number for `:signaled`, otherwise `nil`. No inference from a numeric exit code is performed.

[Process supervision](../../user/process.md)

## Examples

Observe a signal.

```lisp
(han.process:result-signal
 (han.process:run-program-supervised '("/bin/sh" "-c" "kill -TERM $$") :max-output-bytes 64))
;; => 15
```

Let a program exit with code 12.

```lisp
(han.process:result-signal
 (han.process:run-program-supervised '("/bin/sh" "-c" "exit 12") :max-output-bytes 64))
;; => nil
```

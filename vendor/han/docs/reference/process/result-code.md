# `han.process:result-code`

[简体中文](result-code.zh-CN.md)

*Reader*

## Syntax

```text
(han.process:result-code result) → integer or nil
```

## Description

The actual exit code, including a nonzero code. Returns `nil` unless the state is `:exited`.

[Process supervision](../../user/process.md)

## Examples

Let a program exit with code 12.

```lisp
(han.process:result-code
 (han.process:run-program-supervised '("/bin/sh" "-c" "exit 12") :max-output-bytes 64))
;; => 12
```

Observe a signal.

```lisp
(han.process:result-code
 (han.process:run-program-supervised '("/bin/sh" "-c" "kill -TERM $$") :max-output-bytes 64))
;; => nil
```

# `han.host:child-error-operation`

[简体中文](child-error-operation.zh-CN.md)

*Reader*

## Syntax

```text
(han.host:child-error-operation condition) → value
```

## Description

Return the operation keyword from a `child-process-error`. Validation can fail before a process exists.

[Process supervision](../../user/process.md)

## Examples

Check a relative path.

```lisp
(handler-case (han.host:start-child '("relative"))
  (han.host:child-process-error (c) (han.host:child-error-operation c)))
;; => :invalid-command
```

Observe a failed launch.

```lisp
(handler-case (han.host:start-child '("/han-missing/example"))
  (han.host:child-process-error (c) (han.host:child-error-operation c)))
;; => :spawn
```

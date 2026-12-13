# `han.host:child-error-errno`

[简体中文](child-error-errno.zh-CN.md)

*Reader*

## Syntax

```text
(han.host:child-error-errno condition) → value
```

## Description

Return a native integer error number when available. Validation errors have no OS error number.

[Process supervision](../../user/process.md)

## Examples

Check a relative path.

```lisp
(handler-case (han.host:start-child '("relative"))
  (han.host:child-process-error (c) (han.host:child-error-errno c)))
;; => nil
```

Observe a failed launch.

```lisp
(handler-case (han.host:start-child '("/han-missing/example"))
  (han.host:child-process-error (c) (integerp (han.host:child-error-errno c))))
;; => t
```

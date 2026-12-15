# `han.host:child-process-error`

[简体中文](child-process-error.zh-CN.md)

*Condition type*

## Syntax

```text
han.host:child-process-error → condition type
```

## Description

An `error` for invalid launch data, an invalid token state or a failed OS operation. Inspect the operation and optional errno. The message omits argv and environment contents.

[Process supervision](../../user/process.md)

On x86-64 Linux, the `:launcher` operation can have no errno if the system loader refused the embedded module. The target has not started. [Runtime requirements](../../upgrade-0.5.md)

## Examples

Check a relative path.

```lisp
(handler-case (han.host:start-child '("relative"))
  (han.host:child-process-error (c) (typep c 'han.host:child-process-error)))
;; => t
```

Observe a failed launch.

```lisp
(handler-case (han.host:start-child '("/han-missing/example"))
  (han.host:child-process-error (c) (typep c 'han.host:child-process-error)))
;; => t
```

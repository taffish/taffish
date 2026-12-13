# `han.process:result-cleanup-error`

[简体中文](result-cleanup-error.zh-CN.md)

*Reader*

## Syntax

```text
(han.process:result-cleanup-error result) → condition or nil
```

## Description

The first error during cleanup, if any. Inspect it on the partial result of a `supervision-error`. Nonzero exits alone do not cause a cleanup error.

[Process supervision](../../user/process.md)

On a partial result, also inspect [`result-close-error`](result-close-error.md). A later failed handoff can carry the only token for completing the wait.

## Examples

Let a program exit with code 12.

```lisp
(han.process:result-cleanup-error
 (han.process:run-program-supervised '("/bin/sh" "-c" "exit 12") :max-output-bytes 64))
;; => nil
```

Exceed the shared budget.

```lisp
(han.process:result-cleanup-error
 (han.process:run-program-supervised '("/usr/bin/printf" "AB") :max-output-bytes 1))
;; => nil
```

# `han.process:result-reaped-p`

[简体中文](result-reaped-p.zh-CN.md)

*Reader*

## Syntax

```text
(han.process:result-reaped-p result) → boolean
```

## Description

True only when the direct child was collected. This says nothing about the status of descendants.

[Process supervision](../../user/process.md)

On a partial result, also inspect [`result-close-error`](result-close-error.md). A later failed handoff can carry the only token for completing the wait.

## Examples

Observe a silent program.

```lisp
(han.process:result-reaped-p
 (han.process:run-program-supervised '("/usr/bin/true") :max-output-bytes 64))
;; => t
```

Observe a signal.

```lisp
(han.process:result-reaped-p
 (han.process:run-program-supervised '("/bin/sh" "-c" "kill -TERM $$") :max-output-bytes 64))
;; => t
```

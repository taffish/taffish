# `han.process:result`

[简体中文](result.zh-CN.md)

*Structure type*

## Syntax

```text
han.process:result → structure type
```

## Description

The outcome of a supervised command. Its read-only slots separate the child status, collection reason, output completeness and cleanup. The returned byte vectors belong to the caller.

[Process supervision](../../user/process.md)

On a partial result, also inspect [`result-close-error`](result-close-error.md). A later failed handoff can carry the only token for completing the wait.

## Examples

Test the result type.

```lisp
(typep (han.process:run-program-supervised '("/usr/bin/true") :max-output-bytes 64) 'han.process:result)
;; => t
```

Inspect a stopped collection.

```lisp
(han.process:result-reason
 (han.process:run-program-supervised '("/usr/bin/printf" "AB") :max-output-bytes 1))
;; => :output-limit
```

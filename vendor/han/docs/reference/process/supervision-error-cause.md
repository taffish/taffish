# `han.process:supervision-error-cause`

[简体中文](supervision-error-cause.zh-CN.md)

*Reader*

## Syntax

```text
(han.process:supervision-error-cause condition) → value
```

## Description

Return the original error object. If collection and cleanup both failed, inspect the result for the separate cleanup error. The examples use synthetic errors.

[Process supervision](../../user/process.md)

On a partial result, also inspect [`result-close-error`](result-close-error.md). A later failed handoff can carry the only token for completing the wait.

## Examples

Model a read failure.

```lisp
(let* ((cause (make-condition 'han.host:child-process-error :operation :read :errno 5))
       (r (han.process:run-program-supervised '("/usr/bin/true") :max-output-bytes 64))
       (condition (make-condition 'han.process:supervision-error :cause cause :result r)))
  (han.host:child-error-operation (han.process:supervision-error-cause condition)))
;; => :read
```

Model a polling failure.

```lisp
(let* ((cause (make-condition 'han.host:child-process-error :operation :poll :errno 5))
       (r (han.process:run-program-supervised '("/bin/sh" "-c" "exit 12") :max-output-bytes 64))
       (condition (make-condition 'han.process:supervision-error :cause cause :result r)))
  (han.host:child-error-operation (han.process:supervision-error-cause condition)))
;; => :poll
```

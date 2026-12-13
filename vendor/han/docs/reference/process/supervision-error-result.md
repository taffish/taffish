# `han.process:supervision-error-result`

[简体中文](supervision-error-result.zh-CN.md)

*Reader*

## Syntax

```text
(han.process:supervision-error-result condition) → value
```

## Description

Return the partial result, including any known status and retained bytes. Treat each incomplete channel as a prefix. The examples construct a condition from a sample result.

[Process supervision](../../user/process.md)

On a partial result, also inspect [`result-close-error`](result-close-error.md). A later failed handoff can carry the only token for completing the wait.

## Examples

Model a read failure.

```lisp
(let* ((cause (make-condition 'han.host:child-process-error :operation :read :errno 5))
       (r (han.process:run-program-supervised '("/usr/bin/true") :max-output-bytes 64))
       (condition (make-condition 'han.process:supervision-error :cause cause :result r)))
  (han.process:result-code (han.process:supervision-error-result condition)))
;; => 0
```

Model a polling failure.

```lisp
(let* ((cause (make-condition 'han.host:child-process-error :operation :poll :errno 5))
       (r (han.process:run-program-supervised '("/bin/sh" "-c" "exit 12") :max-output-bytes 64))
       (condition (make-condition 'han.process:supervision-error :cause cause :result r)))
  (han.process:result-code (han.process:supervision-error-result condition)))
;; => 12
```

# `han.process:supervision-error`

[简体中文](supervision-error.zh-CN.md)

*Condition type*

## Syntax

```text
han.process:supervision-error → condition type
```

## Description

An `error` reported when the supervisor catches a host operation failure after launch or encounters a cleanup error. Inspect the cause and partial result. The examples construct conditions without damaging any live resource.

[Process supervision](../../user/process.md)

On a partial result, also inspect [`result-close-error`](result-close-error.md). A later failed handoff can carry the only token for completing the wait.

## Examples

Model a read failure.

```lisp
(let* ((cause (make-condition 'han.host:child-process-error :operation :read :errno 5))
       (r (han.process:run-program-supervised '("/usr/bin/true") :max-output-bytes 64))
       (condition (make-condition 'han.process:supervision-error :cause cause :result r)))
  (not (null (typep condition 'error))))
;; => t
```

Model a polling failure.

```lisp
(let* ((cause (make-condition 'han.host:child-process-error :operation :poll :errno 5))
       (r (han.process:run-program-supervised '("/bin/sh" "-c" "exit 12") :max-output-bytes 64))
       (condition (make-condition 'han.process:supervision-error :cause cause :result r)))
  (not (null (typep condition 'error))))
;; => t
```

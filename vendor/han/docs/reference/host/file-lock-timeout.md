# `han.host:file-lock-timeout`

[简体中文](file-lock-timeout.zh-CN.md)

*Condition type*

## Syntax

```text
han.host:file-lock-timeout → condition type
```

## Description

A subtype of `file-lock-error` raised when an independent acquisition cannot obtain the lock by the deadline. With `:timeout 0` the caller tries once. The operation is `:timeout` and the errno reader returns `nil`. Code catching `simple-error` still sees this condition.

## Examples

Inspect the operation after a nonblocking attempt.

```lisp
(uiop:with-temporary-file (:pathname lock)
  (han.host:call-with-exclusive-file-lock
   lock (lambda ()
          (handler-case
              (han.host:call-with-exclusive-file-lock lock (constantly :entered) :timeout 0)
            (han.host:file-lock-timeout (e) (han.host:file-lock-error-operation e))))))
;; => :TIMEOUT
```

Recognize the more specific type in a legacy handler.

```lisp
(uiop:with-temporary-file (:pathname lock)
  (han.host:call-with-exclusive-file-lock
   lock (lambda ()
          (handler-case
              (han.host:call-with-exclusive-file-lock lock (constantly :entered) :timeout 0)
            (simple-error (e) (typep e 'han.host:file-lock-timeout))))))
;; => T
```

[`han.host:file-lock-error`](file-lock-error.md) · [`han.host:call-with-exclusive-file-lock`](call-with-exclusive-file-lock.md) · [common.lisp](../../../host/common.lisp) · [Index](../README.md)

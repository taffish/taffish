# `han.host:file-lock-error`

[简体中文](file-lock-error.zh-CN.md)

*Condition type*

## Syntax

```text
han.host:file-lock-error → condition type
```

## Description

This subtype of `simple-error` reports failure to open or lock the lock file, including a [timeout](file-lock-timeout.md). Inspect the original path, operation and available errno with the readers below. Argument errors, errors preparing directories and errors raised by the callback propagate unchanged. A callback that takes other locks can raise its own lock condition.

## Examples

Identify an attempt to open a directory for writing.

```lisp
(uiop:with-temporary-file (:pathname file)
  (let ((dir (uiop:pathname-directory-pathname file)))
    (handler-case (han.host:call-with-exclusive-file-lock dir (constantly :entered))
      (han.host:file-lock-error (e) (han.host:file-lock-error-operation e)))))
;; => :OPEN
```

Handle contention in an existing handler for lock failures.

```lisp
(uiop:with-temporary-file (:pathname lock)
  (han.host:call-with-exclusive-file-lock
   lock (lambda ()
          (handler-case
              (han.host:call-with-exclusive-file-lock lock (constantly :entered) :timeout 0)
            (han.host:file-lock-error (e) (typep e 'han.host:file-lock-timeout))))))
;; => T
```

[`han.host:call-with-exclusive-file-lock`](call-with-exclusive-file-lock.md) · [`han.host:file-lock-error-path`](file-lock-error-path.md) · [`han.host:file-lock-error-operation`](file-lock-error-operation.md) · [`han.host:file-lock-error-errno`](file-lock-error-errno.md) · [common.lisp](../../../host/common.lisp) · [Index](../README.md)

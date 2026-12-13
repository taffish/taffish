# `han.host:file-lock-error-operation`

[简体中文](file-lock-error-operation.zh-CN.md)

*Reader*

## Syntax

```text
(han.host:file-lock-error-operation condition) → keyword
```

## Description

Reads a [`file-lock-error`](file-lock-error.md). Returns `:open` for a failed descriptor open, `:lock` for a non-retryable lock error or `:timeout` when the deadline expires.

## Examples

Inspect a timeout while a lock is already held.

```lisp
(uiop:with-temporary-file (:pathname lock)
  (han.host:call-with-exclusive-file-lock
   lock (lambda ()
          (handler-case
              (han.host:call-with-exclusive-file-lock lock (constantly :entered) :timeout 0)
            (han.host:file-lock-timeout (e) (han.host:file-lock-error-operation e))))))
;; => :TIMEOUT
```

Inspect a failed open on a directory.

```lisp
(uiop:with-temporary-file (:pathname file)
  (let ((dir (uiop:pathname-directory-pathname file)))
    (handler-case (han.host:call-with-exclusive-file-lock dir (constantly :entered))
      (han.host:file-lock-error (e) (han.host:file-lock-error-operation e)))))
;; => :OPEN
```

[`han.host:file-lock-error`](file-lock-error.md) · [`han.host:file-lock-timeout`](file-lock-timeout.md) · [`han.host:call-with-exclusive-file-lock`](call-with-exclusive-file-lock.md) · [common.lisp](../../../host/common.lisp) · [Index](../README.md)

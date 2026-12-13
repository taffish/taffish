# `han.host:file-lock-error-errno`

[简体中文](file-lock-error-errno.zh-CN.md)

*Reader*

## Syntax

```text
(han.host:file-lock-error-errno condition) → integer or nil
```

## Description

Reads a [`file-lock-error`](file-lock-error.md). Returns the OS errno for `:open` and `:lock`, or `nil` for a timeout. The numeric codes depend on the platform.

## Examples

Inspect a timeout while a lock is already held.

```lisp
(uiop:with-temporary-file (:pathname lock)
  (han.host:call-with-exclusive-file-lock
   lock (lambda ()
          (handler-case
              (han.host:call-with-exclusive-file-lock lock (constantly :entered) :timeout 0)
            (han.host:file-lock-timeout (e) (han.host:file-lock-error-errno e))))))
;; => NIL
```

Inspect a failed open on a directory.

```lisp
(uiop:with-temporary-file (:pathname file)
  (let ((dir (uiop:pathname-directory-pathname file)))
    (handler-case (han.host:call-with-exclusive-file-lock dir (constantly :entered))
      (han.host:file-lock-error (e) (plusp (han.host:file-lock-error-errno e))))))
;; => T
```

[`han.host:file-lock-error`](file-lock-error.md) · [`han.host:file-lock-timeout`](file-lock-timeout.md) · [`han.host:call-with-exclusive-file-lock`](call-with-exclusive-file-lock.md) · [common.lisp](../../../host/common.lisp) · [Index](../README.md)

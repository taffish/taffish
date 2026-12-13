# `han.host:file-lock-error-path`

[简体中文](file-lock-error-path.zh-CN.md)

*Reader*

## Syntax

```text
(han.host:file-lock-error-path condition) → path
```

## Description

Reads a [`file-lock-error`](file-lock-error.md). The original lock designator, preserving whether the caller passed a filename string or a pathname.

## Examples

Inspect a timeout while a lock is already held.

```lisp
(uiop:with-temporary-file (:pathname lock)
  (han.host:call-with-exclusive-file-lock
   lock (lambda ()
          (handler-case
              (han.host:call-with-exclusive-file-lock lock (constantly :entered) :timeout 0)
            (han.host:file-lock-timeout (e) (equal lock (han.host:file-lock-error-path e)))))))
;; => T
```

Inspect a failed open on a directory.

```lisp
(uiop:with-temporary-file (:pathname file)
  (let ((dir (uiop:pathname-directory-pathname file)))
    (handler-case (han.host:call-with-exclusive-file-lock dir (constantly :entered))
      (han.host:file-lock-error (e) (equal dir (han.host:file-lock-error-path e))))))
;; => T
```

[`han.host:file-lock-error`](file-lock-error.md) · [`han.host:file-lock-timeout`](file-lock-timeout.md) · [`han.host:call-with-exclusive-file-lock`](call-with-exclusive-file-lock.md) · [common.lisp](../../../host/common.lisp) · [Index](../README.md)

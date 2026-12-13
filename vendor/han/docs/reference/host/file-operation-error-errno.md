# `han.host:file-operation-error-errno`

[简体中文](file-operation-error-errno.zh-CN.md)

*Reader*

## Syntax

```text
(han.host:file-operation-error-errno condition) → integer-or-nil
```

## Description

Return the positive system error number saved at the failure, or `nil` when the operation has no system error number. A rejected input or changed attributes can fail a check even when every system call succeeded. Inspect the operation as well. Meanings of numeric codes can differ by platform.

## Examples

An exclusive create reports a system error on conflict.

```lisp
(let ((dir (han.host:make-private-directory (han.host:temporary-directory))))
  (unwind-protect
       (handler-case (han.host:create-directory dir)
         (han.host:file-operation-error (e)
           (plusp (han.host:file-operation-error-errno e))))
    (han.host:delete-directory-tree-checked dir)))
;; => T
```

An application veto has no system errno.

```lisp
(let* ((dir (han.host:make-private-directory (han.host:temporary-directory)))
       (path (concatenate 'string dir "sample")))
  (unwind-protect
       (progn
         (han.host:write-file-octets-exclusive path
                                               (make-array 0 :element-type '(unsigned-byte 8)))
         (handler-case
             (han.host:read-regular-file-octets path :max-bytes 0 :check (constantly nil))
           (han.host:file-operation-error (e)
             (han.host:file-operation-error-errno e))))
    (han.host:delete-directory-tree-checked dir)))
;; => NIL
```

[`han.host:file-operation-error`](file-operation-error.md) · [`han.host:file-operation-error-operation`](file-operation-error-operation.md) · [Source](../../../host/files.lisp) · [Index](../README.md)

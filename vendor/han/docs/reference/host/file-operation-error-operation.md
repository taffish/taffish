# `han.host:file-operation-error-operation`

[简体中文](file-operation-error-operation.zh-CN.md)

*Reader*

## Syntax

```text
(han.host:file-operation-error-operation condition) → keyword
```

## Description

Return the operation or check that failed. System operations include `:open`, `:lstat`, `:stat`, `:fstat`, `:read`, `:write`, `:sync`, `:close`, `:mkdir`, `:chmod` and `:entropy`. Checks include `:invalid-name`, `:not-regular`, `:wrong-type`, `:size-limit`, `:rejected`, `:changed`, `:permissions` and `:name-collision`. A path change may be detected by a failed system call or by the identity check.

## Examples

Inspect a failed lookup without following links.

```lisp
(let* ((dir (han.host:make-private-directory (han.host:temporary-directory)))
       (path (concatenate 'string dir "sample")))
  (unwind-protect
       (progn
         (handler-case (han.host:file-info path)
           (han.host:file-operation-error (e)
             (han.host:file-operation-error-operation e))))
    (han.host:delete-directory-tree-checked dir)))
;; => :LSTAT
```

Identify an input that exceeds the byte budget.

```lisp
(let* ((dir (han.host:make-private-directory (han.host:temporary-directory)))
       (path (concatenate 'string dir "sample")))
  (unwind-protect
       (progn
         (let ((bytes (make-array 2 :element-type '(unsigned-byte 8) :initial-contents '(0 255))))
           (han.host:write-file-octets-exclusive path bytes))
         (handler-case (han.host:read-regular-file-octets path :max-bytes 0)
           (han.host:file-operation-error (e)
             (han.host:file-operation-error-operation e))))
    (han.host:delete-directory-tree-checked dir)))
;; => :SIZE-LIMIT
```

[`han.host:file-operation-error`](file-operation-error.md) · [`han.host:file-operation-error-errno`](file-operation-error-errno.md) · [Source](../../../host/files.lisp) · [Index](../README.md)

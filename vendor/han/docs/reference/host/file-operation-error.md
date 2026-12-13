# `han.host:file-operation-error`

[简体中文](file-operation-error.zh-CN.md)

*Condition type*

## Syntax

```text
han.host:file-operation-error → condition type
```

## Description

A `file-error` subtype for the checked binary file, directory, permission, metadata and random source operations. Use `file-error-pathname` for the affected name, or `nil` for a random source failure. The operation and optional numeric errno are accessible separately. The condition may refer to a staging file during an atomic update. Errors in the rename step use `atomic-replacement-error`. Type errors and application callback errors retain their own types.

## Examples

Inspect an application policy rejection.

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
             (list (equal path (file-error-pathname e))
                   (han.host:file-operation-error-operation e)))))
    (han.host:delete-directory-tree-checked dir)))
;; => (T :REJECTED)
```

Catch a missing input in a general file handler.

```lisp
(let* ((dir (han.host:make-private-directory (han.host:temporary-directory)))
       (path (concatenate 'string dir "sample")))
  (unwind-protect
       (progn
         (handler-case (han.host:file-info path)
           (file-error (e) (typep e 'han.host:file-operation-error))))
    (han.host:delete-directory-tree-checked dir)))
;; => T
```

[`han.host:file-operation-error-operation`](file-operation-error-operation.md) · [`han.host:file-operation-error-errno`](file-operation-error-errno.md) · [`han.host:atomic-replacement-error`](atomic-replacement-error.md) · [Source](../../../host/files.lisp) · [Index](../README.md)

# `han.host:write-file-octets-exclusive`

[简体中文](write-file-octets-exclusive.zh-CN.md)

*Function*

## Syntax

```text
(han.host:write-file-octets-exclusive path octets &key (mode #o600) (sync nil)) → t
```

## Description

Create an ordinary file at a literal Unix name or concrete physical pathname. The parent must exist and be under the caller's control. Any existing final entry, including a dangling symlink, makes creation fail. `octets` must be a vector of `(unsigned-byte 8)` and `mode` an integer from `0` to `#o777`. Invalid arguments signal `type-error`.

The file starts with at most the requested owner read/write bits. Han writes the bytes without text conversion, sets and verifies the requested permissions, optionally calls `fsync` on that descriptor, closes it and returns `t`. Failures signal `file-error`. Cleanup of the new file is best effort and checks its identity. A reader may observe an incomplete file during writing. For complete old-or-new visibility use `write-file-octets-atomically`.

## Examples

Write binary data and synchronize it before closing.

```lisp
(let* ((dir (han.host:make-private-directory (han.host:temporary-directory)))
       (path (concatenate 'string dir "sample")))
  (unwind-protect
       (progn
         (let ((bytes (make-array 2 :element-type '(unsigned-byte 8) :initial-contents '(0 255))))
           (han.host:write-file-octets-exclusive path bytes :sync t))
         (getf (han.host:file-info path) :size))
    (han.host:delete-directory-tree-checked dir)))
;; => 2
```

A second creation fails without replacing the first file.

```lisp
(let* ((dir (han.host:make-private-directory (han.host:temporary-directory)))
       (path (concatenate 'string dir "sample")))
  (unwind-protect
       (progn
         (han.host:write-file-octets-exclusive path
                                               (make-array 0 :element-type '(unsigned-byte 8)))
         (handler-case
             (han.host:write-file-octets-exclusive path (han.host:secure-random-bytes 4))
           (file-error () (getf (han.host:file-info path) :size))))
    (han.host:delete-directory-tree-checked dir)))
;; => 0
```

[`han.host:write-file-octets-atomically`](write-file-octets-atomically.md) · [`han.host:read-regular-file-octets`](read-regular-file-octets.md) · [`han.host:file-operation-error`](file-operation-error.md) · [Source](../../../host/files.lisp) · [Index](../README.md)

# `han.host:read-regular-file-octets`

[简体中文](read-regular-file-octets.zh-CN.md)

*Function*

## Syntax

```text
(han.host:read-regular-file-octets path &key max-bytes check) → octets, properties
```

## Description

Supply `:max-bytes` as a nonnegative integer. The function opens a literal Unix filename or concrete physical pathname once with nonblocking, no-follow flags. It rejects final symlinks, directories and special files. A FIFO without a writer cannot block the open. The initial size must fit the limit and a Lisp vector. Optional `check` receives a copy of the initial `file-info` plist before any read. Return true to continue or false to reject the file. Its own errors propagate.

Returns a fresh octet vector and the checked attributes. The reader uses the same descriptor throughout, probes for one extra byte at the expected end and compares attributes again on the descriptor and path. A failed inspection, early EOF, excess data or an observable change signals `file-operation-error`. An absent or invalid limit signals `type-error`.

Keep intermediate path components under your control. The checks cannot detect every same-size rewrite, a change undone between checks or changes after the final check. Validate the returned bytes against any application digest.

## Examples

Read two binary bytes and check their hard link count before reading.

```lisp
(let* ((dir (han.host:make-private-directory (han.host:temporary-directory)))
       (path (concatenate 'string dir "sample")))
  (unwind-protect
       (progn
         (let ((bytes (make-array 2 :element-type '(unsigned-byte 8) :initial-contents '(0 255))))
           (han.host:write-file-octets-exclusive path bytes))
         (multiple-value-bind (data m)
             (han.host:read-regular-file-octets
              path :max-bytes 2 :check (lambda (p) (= (getf p :nlink) 1)))
           (list (coerce data 'list) (getf m :size))))
    (han.host:delete-directory-tree-checked dir)))
;; => ((0 255) 2)
```

Inspect the reason for rejecting an oversized input.

```lisp
(let* ((dir (han.host:make-private-directory (han.host:temporary-directory)))
       (path (concatenate 'string dir "sample")))
  (unwind-protect
       (progn
         (let ((bytes (make-array 2 :element-type '(unsigned-byte 8) :initial-contents '(0 255))))
           (han.host:write-file-octets-exclusive path bytes))
         (handler-case (han.host:read-regular-file-octets path :max-bytes 1)
           (han.host:file-operation-error (e)
             (han.host:file-operation-error-operation e))))
    (han.host:delete-directory-tree-checked dir)))
;; => :SIZE-LIMIT
```

[`han.host:file-info`](file-info.md) · [`han.host:file-operation-error`](file-operation-error.md) · [`han.host:write-file-octets-atomically`](write-file-octets-atomically.md) · [Source](../../../host/files.lisp) · [Index](../README.md)

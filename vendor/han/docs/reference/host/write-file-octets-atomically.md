# `han.host:write-file-octets-atomically`

[简体中文](write-file-octets-atomically.zh-CN.md)

*Function*

## Syntax

```text
(han.host:write-file-octets-atomically path octets &key (mode #o600) (sync t)) → t
```

## Description

Publish a vector of `(unsigned-byte 8)` at a literal Unix name or concrete physical pathname. The existing parent directory and the relevant directory entries must be under the caller's control. Create an exclusive sibling temporary file, write all bytes, set its permissions, synchronize that file by default, close it and then call `atomic-replace-file`. `mode` is the new file's permission bits from `0` through `#o777`. Existing target permissions are not copied. Invalid byte vectors or modes signal `type-error`.

Han uses 16 bytes of system randomness for the temporary name. On x86-64 Linux this can wait for `getrandom` to initialize. A random source failure signals `file-operation-error` with operation `:entropy` before creating the temporary file.

Returns `t` on success. The target may be absent or an ordinary file. Readers opening it across a replacement see either complete version. An error before the rename leaves the old target intact and triggers best-effort cleanup of the identified temporary file. The rename keeps its own `atomic-replacement-error` condition. Catch `file-error` for file failures across all stages. `:sync t` requests file `fsync`, with no parent directory sync or guarantee after power loss. Use a lock if multiple writers must coordinate.

## Examples

Publish a read-only file with no extension.

```lisp
(let* ((dir (han.host:make-private-directory (han.host:temporary-directory)))
       (path (concatenate 'string dir "record")))
  (unwind-protect
       (progn
         (let ((bytes (make-array 2 :element-type '(unsigned-byte 8) :initial-contents '(0 255))))
           (han.host:write-file-octets-atomically path bytes :mode #o444))
         (= #o444 (getf (han.host:file-info path) :mode)))
    (han.host:delete-directory-tree-checked dir)))
;; => T
```

Replace a previous result with an empty file, skipping file sync.

```lisp
(let* ((dir (han.host:make-private-directory (han.host:temporary-directory)))
       (path (concatenate 'string dir "sample")))
  (unwind-protect
       (progn
         (let ((bytes (make-array 2 :element-type '(unsigned-byte 8) :initial-contents '(0 255))))
           (han.host:write-file-octets-exclusive path bytes))
         (han.host:write-file-octets-atomically
          path (make-array 0 :element-type '(unsigned-byte 8)) :sync nil)
         (length (han.host:read-regular-file-octets path :max-bytes 0)))
    (han.host:delete-directory-tree-checked dir)))
;; => 0
```

[`han.host:atomic-replace-file`](atomic-replace-file.md) · [`han.host:write-file-octets-exclusive`](write-file-octets-exclusive.md) · [`han.host:call-with-exclusive-file-lock`](call-with-exclusive-file-lock.md) · [Source](../../../host/files.lisp) · [Index](../README.md)

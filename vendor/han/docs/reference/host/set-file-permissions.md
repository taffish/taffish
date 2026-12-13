# `han.host:set-file-permissions`

[简体中文](set-file-permissions.zh-CN.md)

*Function*

## Syntax

```text
(han.host:set-file-permissions path mode) → t
```

## Description

Set the permission bits of a regular file or directory. Pass an integer `mode` from `0` through `#o777`. This sets the full permission field, including clearing any special bits. Invalid modes signal `type-error`. A final symlink or special file is rejected. Verify the identity and mode after the change and return `t` on success.

The call uses a literal Unix path or a concrete physical pathname and requires control of the relevant directory entries throughout the operation. A failed verification signals `file-operation-error` and cannot undo a change already made. All hard links to an inode share its permissions.

## Examples

Make a new file read-only for its owner.

```lisp
(let* ((dir (han.host:make-private-directory (han.host:temporary-directory)))
       (path (concatenate 'string dir "sample")))
  (unwind-protect
       (progn
         (han.host:write-file-octets-exclusive path
                                               (make-array 0 :element-type '(unsigned-byte 8)))
         (han.host:set-file-permissions path #o400)
         (= #o400 (getf (han.host:file-info path) :mode)))
    (han.host:delete-directory-tree-checked dir)))
;; => T
```

Reject a mode that includes special permission bits.

```lisp
(let ((dir (han.host:make-private-directory (han.host:temporary-directory))))
  (unwind-protect
       (handler-case (han.host:set-file-permissions dir #o1000)
         (type-error () :invalid-mode))
    (han.host:delete-directory-tree-checked dir)))
;; => :INVALID-MODE
```

[`han.host:file-info`](file-info.md) · [`han.host:create-directory`](create-directory.md) · [`han.host:write-file-octets-exclusive`](write-file-octets-exclusive.md) · [Source](../../../host/files.lisp) · [Index](../README.md)

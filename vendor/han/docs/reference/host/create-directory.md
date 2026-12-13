# `han.host:create-directory`

[简体中文](create-directory.zh-CN.md)

*Function*

## Syntax

```text
(han.host:create-directory path &key (mode #o700)) → t
```

## Description

Create a single directory under an existing, caller-controlled parent. Pass a literal Unix path or concrete physical pathname. The last entry must not exist. Initially allow only the requested owner permissions. Set and verify the final `mode` without changing the process umask. Return `t` on success. An invalid mode outside the integer range `0` through `#o777` signals `type-error`. File errors, including an existing directory, signal `file-error`. On failure Han attempts to remove the new directory only if its identity is still known and it is empty.

## Examples

Create a directory readable by other users subject to parent permissions.

```lisp
(let* ((dir (han.host:make-private-directory (han.host:temporary-directory)))
       (path (concatenate 'string dir "sample")))
  (unwind-protect
       (progn
         (han.host:create-directory path :mode #o755)
         (= #o755 (getf (han.host:file-info path) :mode)))
    (han.host:delete-directory-tree-checked dir)))
;; => T
```

Distinguish a naming conflict from a successful creation.

```lisp
(let ((dir (han.host:make-private-directory (han.host:temporary-directory))))
  (unwind-protect
       (handler-case (han.host:create-directory dir)
         (han.host:file-operation-error (e)
           (han.host:file-operation-error-operation e)))
    (han.host:delete-directory-tree-checked dir)))
;; => :MKDIR
```

[`han.host:make-private-directory`](make-private-directory.md) · [`han.host:set-file-permissions`](set-file-permissions.md) · [`han.host:file-info`](file-info.md) · [Source](../../../host/files.lisp) · [Index](../README.md)

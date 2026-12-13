# `han.host:delete-directory-tree-checked`

[简体中文](delete-directory-tree-checked.zh-CN.md)

*Function*

## Syntax

```text
(han.host:delete-directory-tree-checked directory &key (if-does-not-exist :ignore)) → t or nil
```

## Description

Removes a directory using its literal Unix name or a concrete physical pathname. A missing directory returns `nil` by default, or signals `file-error` with `:if-does-not-exist :error`. Rejects roots, empty names, a final `.` or `..` component, ordinary files and final symbolic links (including dangling links and links with trailing slashes). Successful removal returns `t`.

Use this only under a trusted parent that you control. Choose an authorized location and exclude concurrent changes to the path. The final component is inspected before running `/bin/rm`. Parent symlinks and changes between the check and removal remain the caller’s responsibility.

## Examples

Remove a newly created private directory once.

```lisp
(let ((dir (uiop:run-program '("mktemp" "-d") :output :line)))
  (list (han.host:delete-directory-tree-checked dir)
        (han.host:delete-directory-tree-checked dir)))
;; => (T NIL)
```

Reject a regular file and leave it in place.

```lisp
(uiop:with-temporary-file (:pathname file)
  (handler-case (han.host:delete-directory-tree-checked file)
    (file-error () (not (null (probe-file file))))))
;; => T
```

[`han.host:delete-directory-tree`](delete-directory-tree.md) · [`han.host:temporary-directory`](temporary-directory.md) · [common.lisp](../../../host/common.lisp) · [Index](../README.md)

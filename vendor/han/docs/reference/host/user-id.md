# `han.host:user-id`

[简体中文](user-id.zh-CN.md)

*Function*

## Syntax

```text
(han.host:user-id &key (effective nil)) → uid
```

## Description

Return the process's real numeric user ID. With a true `effective` argument return its effective ID. The two can differ. Choose the appropriate identity for your ownership policy. The value is a nonnegative integer independent of environment variables such as `USER`.

## Examples

Read the numeric real user ID.

```lisp
(typep (han.host:user-id) '(integer 0))
;; => T
```

Compare the owner of a fresh local directory with the effective user.

```lisp
(let ((dir (han.host:make-private-directory (han.host:temporary-directory))))
  (unwind-protect
       (= (han.host:user-id :effective t)
          (getf (han.host:file-info dir) :uid))
    (han.host:delete-directory-tree-checked dir)))
;; => T
```

[`han.host:current-user`](current-user.md) · [`han.host:file-info`](file-info.md) · [Source](../../../host/files.lisp) · [Index](../README.md)

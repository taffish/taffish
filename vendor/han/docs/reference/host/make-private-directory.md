# `han.host:make-private-directory`

[简体中文](make-private-directory.zh-CN.md)

*Function*

## Syntax

```text
(han.host:make-private-directory parent) → name
```

## Description

Create a new directory with mode 0700 under `parent`. Supply an existing trusted directory as a literal Unix name or concrete physical pathname. Han obtains 16 bytes of system randomness for the name and uses exclusive directory creation. A collision or random source failure signals a file error. Existing entries are never reused.

On x86-64 Linux, name generation can wait for `getrandom` to initialize. A random source failure signals `file-operation-error` with operation `:entropy` before directory creation.

The single result is a literal string ending in `/`. A relative parent gives a relative name. Save the result and arrange cleanup with `unwind-protect`. Protect intermediate components and directory entries against concurrent replacement during use and cleanup.

## Examples

Check the new directory's mode before cleanup.

```lisp
(let ((dir (han.host:make-private-directory (han.host:temporary-directory))))
  (unwind-protect
       (= #o700 (getf (han.host:file-info dir) :mode))
    (han.host:delete-directory-tree-checked dir)))
;; => T
```

Create a private subdirectory under another one.

```lisp
(let ((dir (han.host:make-private-directory (han.host:temporary-directory))))
  (unwind-protect
       (let ((child (han.host:make-private-directory dir)))
         (and (char= #\/ (char child (1- (length child))))
              (eq :directory (getf (han.host:file-info child) :type))))
    (han.host:delete-directory-tree-checked dir)))
;; => T
```

[`han.host:temporary-directory`](temporary-directory.md) · [`han.host:create-directory`](create-directory.md) · [`han.host:delete-directory-tree-checked`](delete-directory-tree-checked.md) · [`han.host:secure-random-bytes`](secure-random-bytes.md) · [Source](../../../host/files.lisp) · [Index](../README.md)

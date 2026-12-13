# `han.path:temporary-directory`

[简体中文](temporary-directory.zh-CN.md)

*Function*

## Syntax

```text
(han.path:temporary-directory) → directory-pathname
```

## Description

Uses the first nonempty value of `TMPDIR`, `TEMP` or `TMP` as a literal Unix directory, falling back to `/tmp/` if none is set to a nonempty value. Returns a directory pathname with or without a trailing slash in the input. Han does not create the directory, check access or reserve a unique name.

If the selected path produces a wild or logical pathname, Han signals `file-error`. ECL 26.5.5 treats `\`, `*` and `?` in directory names as wild.

## Examples

Check that the temporary directory is returned as a directory pathname.

```lisp
(han.path:directory-pathname-p (han.path:temporary-directory))
;; => T
```

Build an absolute scratch filename underneath the selected temporary root without creating it.

```lisp
(let* ((dir (han.path:absolute-pathname (han.path:temporary-directory)))
       (output (han.path:join-path dir "stage" "table.tsv")))
  (han.path:->namestring (han.path:relative-path output dir)))
;; => "stage/table.tsv"
```

Reserve a file under the chosen directory and verify the filesystem location.

```lisp
(uiop:with-temporary-file (:directory (han.path:temporary-directory) :pathname file)
  (string= (namestring (truename (han.path:parent-directory-pathname file)))
           (namestring (truename (han.path:temporary-directory)))))
;; => T
```

[`han.path:directory-pathname`](directory-pathname.md) · [`han.path:join-path`](join-path.md) · [`han.host:temporary-directory`](../host/temporary-directory.md) · [Source](../../../path/core.lisp) · [Index](../README.md)

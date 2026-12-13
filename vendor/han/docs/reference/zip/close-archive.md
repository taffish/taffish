# `han.zip:close-archive`

[简体中文](close-archive.zh-CN.md)

*Function*

## Syntax

```text
(han.zip:close-archive archive) → t
```

## Description

Close the input file associated with `archive`. Repeated closes are safe and return `t`. Reading from a closed archive or closing the handle inside its own read callback signals [`zip-state-error`](zip-state-error.md). Prefer `with-open-archive` when the lifetime is confined to one form.

## Examples

Closing twice is harmless.

```lisp
(let ((archive (han.zip:open-archive (asdf:system-relative-pathname "han" "zip/fixtures/empty.zip"))))
  (list (han.zip:close-archive archive)
        (han.zip:close-archive archive)))
;; => (T T)
```

Reading after close fails even when the member exists.

```lisp
(let ((archive (han.zip:open-archive (asdf:system-relative-pathname "han" "zip/fixtures/example.zip"))))
  (han.zip:close-archive archive)
  (han.zip:read-entry archive "note.txt"))
;; signals han.zip:zip-error
```

[`open-archive`](open-archive.md) · [`with-open-archive`](with-open-archive.md) · [`zip-error`](zip-error.md) · [Source](../../../zip/reader.lisp) · [Index](../README.md)

# `han.zip:with-open-archive`

[简体中文](with-open-archive.zh-CN.md)

*Macro*

## Syntax

```text
(han.zip:with-open-archive (archive path &rest options) &body body) → values of the body
```

## Description

Open `path` with the keyword arguments accepted by `open-archive`. Bind `archive` for the body and close it on both normal and nonlocal exit. A normal return preserves all values of the last form. Each example uses a file in the Han checkout. Use [`zip-limit-kind`](zip-limit-kind.md) to identify the limit that was exceeded.

The archive path is a CL pathname designator. A string can contain CL escapes or wildcards. For an OS filename, use a physical pathname that preserves the file identity. If that is impossible, stage a copy under a representable name before opening. Member names are strings inside the archive and do not use pathname syntax.

## Examples

Verify all entries and retain both the count and the total length.

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (han.zip:verify-archive archive)))
;; => values (3 33)
```

Set an inclusive per-entry limit while opening the file.

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path :max-entry-size 30)
    (length (han.zip:read-entry archive "data/repeat.bin"))))
;; => 30
```

[`open-archive`](open-archive.md) · [`close-archive`](close-archive.md) · [`verify-archive`](verify-archive.md) · [Source](../../../zip/reader.lisp) · [Index](../README.md)

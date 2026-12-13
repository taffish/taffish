# `han.zip:zip-limit-kind`

[简体中文](zip-limit-kind.zh-CN.md)

*Function*

## Syntax

```text
(han.zip:zip-limit-kind condition) → keyword
```

## Description

Return the option that stopped `open-archive`. The result is one of `:max-archive-size`, `:max-directory-size`, `:max-entries`, `:max-entry-size` or `:max-total-size`. When multiple limits would fail, the reader reports the first one it reaches.

## Examples

Identify a member-count limit.

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (handler-case
      (han.zip:with-open-archive (archive path :max-entries 2)
        (han.zip:list-entries archive))
    (han.zip:zip-limit-error (e) (han.zip:zip-limit-kind e))))
;; => :MAX-ENTRIES
```

Identify the limit on one decoded member.

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (handler-case
      (han.zip:with-open-archive (archive path :max-entry-size 29)
        (han.zip:list-entries archive))
    (han.zip:zip-limit-error (e) (han.zip:zip-limit-kind e))))
;; => :MAX-ENTRY-SIZE
```

[`zip-limit-error`](zip-limit-error.md) · [`zip-limit-value`](zip-limit-value.md) · [`zip-limit-maximum`](zip-limit-maximum.md) · [`open-archive`](open-archive.md) · [Source](../../../zip/package.lisp) · [Index](../README.md)

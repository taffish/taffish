# `han.zip:zip-limit-error`

[简体中文](zip-limit-error.zh-CN.md)

*Condition type*

## Syntax

```text
han.zip:zip-limit-error  <:  han.zip:zip-error
```

## Description

Signals that the archive exceeds a configured limit on file size, central directory bytes, entry count, decoded entry size or total decoded size. Opening checks declared sizes before delivering member data. Repeated reads of one member do not increase the declared archive total. Inspect [`zip-limit-kind`](zip-limit-kind.md), [`zip-limit-value`](zip-limit-value.md) and [`zip-limit-maximum`](zip-limit-maximum.md) for the option, observed amount and configured maximum.

## Examples

The largest member has 30 decoded bytes and exceeds a limit of 29.

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path :max-entry-size 29)
    (han.zip:list-entries archive)))
;; signals han.zip:zip-limit-error
```

Each member fits, but the 33-byte total is too large for this budget.

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path :max-entry-size 30 :max-total-size 32)
    (han.zip:verify-archive archive)))
;; signals han.zip:zip-limit-error
```

[`open-archive`](open-archive.md) · [`with-open-archive`](with-open-archive.md) · [`zip-error`](zip-error.md) · [Source](../../../zip/package.lisp) · [Index](../README.md)

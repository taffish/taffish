# `han.zip:zip-limit-maximum`

[简体中文](zip-limit-maximum.zh-CN.md)

*Function*

## Syntax

```text
(han.zip:zip-limit-maximum condition) → integer
```

## Description

Return the maximum in effect when the archive exceeded a configured limit. `:max-entries` uses a count, all other limits use bytes. The reader accepts values equal to the maximum.

## Examples

Inspect the configured archive byte budget.

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (handler-case
      (han.zip:with-open-archive (archive path :max-archive-size 300)
        (han.zip:list-entries archive))
    (han.zip:zip-limit-error (e) (han.zip:zip-limit-maximum e))))
;; => 300
```

Zero members are permitted by this policy.

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (handler-case
      (han.zip:with-open-archive (archive path :max-entries 0)
        (han.zip:list-entries archive))
    (han.zip:zip-limit-error (e) (han.zip:zip-limit-maximum e))))
;; => 0
```

[`zip-limit-error`](zip-limit-error.md) · [`zip-limit-kind`](zip-limit-kind.md) · [`zip-limit-value`](zip-limit-value.md) · [`open-archive`](open-archive.md) · [Source](../../../zip/package.lisp) · [Index](../README.md)

# `han.zip:zip-limit-value`

[简体中文](zip-limit-value.zh-CN.md)

*Function*

## Syntax

```text
(han.zip:zip-limit-value condition) → integer
```

## Description

Return the amount that exceeded the configured maximum. For `:max-entries` this is a count. All size options use bytes. For `:max-total-size` the value is the accumulated declared size at the first crossing. Later members may increase the final total.

## Examples

Read the member count from the directory.

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (handler-case
      (han.zip:with-open-archive (archive path :max-entries 1)
        (han.zip:list-entries archive))
    (han.zip:zip-limit-error (e) (han.zip:zip-limit-value e))))
;; => 3
```

Inspect the cumulative size as soon as it exceeds two bytes.

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (handler-case
      (han.zip:with-open-archive (archive path :max-total-size 2)
        (han.zip:list-entries archive))
    (han.zip:zip-limit-error (e) (han.zip:zip-limit-value e))))
;; => 3
```

[`zip-limit-error`](zip-limit-error.md) · [`zip-limit-kind`](zip-limit-kind.md) · [`zip-limit-maximum`](zip-limit-maximum.md) · [`open-archive`](open-archive.md) · [Source](../../../zip/package.lisp) · [Index](../README.md)

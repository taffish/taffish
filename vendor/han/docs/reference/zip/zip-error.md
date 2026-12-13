# `han.zip:zip-error`

[简体中文](zip-error.zh-CN.md)

*Condition type*

## Syntax

```text
han.zip:zip-error  <:  simple-error
```

## Description

Catch this condition for ZIP reader errors, including missing entries and attempts to read a closed archive. More specific subtypes distinguish malformed structures, unsupported features, integrity failures and resource limits. File access errors can still propagate separately. Catch [`zip-entry-not-found`](zip-entry-not-found.md) or [`zip-state-error`](zip-state-error.md) first to distinguish a missing member from a handle error.

## Examples

Reading a missing member signals an error. For an optional lookup use `find-entry`.

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (han.zip:read-entry archive "missing.txt")))
;; signals han.zip:zip-error
```

Catch all ZIP reader errors while preserving the distinction from file access failures.

```lisp
(handler-case
    (let ((path (asdf:system-relative-pathname "han" "zip/fixtures/bad-crc.zip")))
      (han.zip:with-open-archive (archive path)
        (han.zip:verify-archive archive)))
  (han.zip:zip-error () :invalid-archive))
;; => :INVALID-ARCHIVE
```

[`zip-format-error`](zip-format-error.md) · [`zip-integrity-error`](zip-integrity-error.md) · [`unsupported-zip-feature`](unsupported-zip-feature.md) · [`zip-limit-error`](zip-limit-error.md) · [Source](../../../zip/package.lisp) · [Index](../README.md)

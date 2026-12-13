# `han.zip:zip-integrity-error`

[简体中文](zip-integrity-error.zh-CN.md)

*Condition type*

## Syntax

```text
han.zip:zip-integrity-error  <:  han.zip:zip-error
```

## Description

Signals that a member failed content verification, for example because raw DEFLATE data is invalid, the decoded length differs or the CRC does not match. Opening the archive validates headers and ranges. It does not guarantee that every payload will pass this check.

## Examples

Read the damaged first member and catch the CRC failure.

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/bad-crc.zip")))
  (han.zip:with-open-archive (archive path)
    (handler-case (han.zip:read-entry archive "note.txt")
      (han.zip:zip-integrity-error () :discard))))
;; => :DISCARD
```

A different member remains readable, but checking the whole archive detects the damage.

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/bad-crc.zip")))
  (han.zip:with-open-archive (archive path)
    (assert (= 30 (length (han.zip:read-entry archive "data/repeat.bin"))))
    (han.zip:verify-archive archive)))
;; signals han.zip:zip-integrity-error
```

[`read-entry`](read-entry.md) · [`verify-archive`](verify-archive.md) · [`zip-error`](zip-error.md) · [Source](../../../zip/package.lisp) · [Index](../README.md)

# `han.zip:verify-archive`

[简体中文](verify-archive.zh-CN.md)

*Function*

## Syntax

```text
(han.zip:verify-archive archive) → entry-count, byte-count
```

## Description

Read and verify every entry, checking the compressed boundary, decoded length and CRC-32 of each member. Return the number of verified entries and the sum of their decoded sizes. The first corrupt member signals `zip-integrity-error` and stops verification. The reader does not retain all payloads or extract files. The check covers ZIP integrity. A trusted external digest is needed to establish that a specific archive was received. Calling this on a closed archive signals [`zip-state-error`](zip-state-error.md).

## Examples

Count all entries, including the empty file.

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (han.zip:verify-archive archive)))
;; => values (3 33)
```

An empty archive has zero entries and zero decoded bytes.

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/empty.zip")))
  (han.zip:with-open-archive (archive path)
    (han.zip:verify-archive archive)))
;; => values (0 0)
```

A corrupt member prevents a successful archive-wide result.

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/bad-crc.zip")))
  (han.zip:with-open-archive (archive path)
    (han.zip:verify-archive archive)))
;; signals han.zip:zip-integrity-error
```

[`read-entry`](read-entry.md) · [`map-entry-chunks`](map-entry-chunks.md) · [`zip-integrity-error`](zip-integrity-error.md) · [`han.digest:sha256-file`](../digest/sha256-file.md) · [Source](../../../zip/reader.lisp) · [Index](../README.md)

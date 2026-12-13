# `han.zip:read-entry`

[简体中文](read-entry.zh-CN.md)

*Function*

## Syntax

```text
(han.zip:read-entry archive name) → octets
```

## Description

Return a fresh octet vector for the member whose name matches the supplied string exactly. Only that member is decoded. Han checks its compressed boundary, decoded length and CRC-32 before returning the bytes. A missing member signals [`zip-entry-not-found`](zip-entry-not-found.md). Corrupt payload data signals `zip-integrity-error`. Use `map-entry-chunks` for results too large to retain in memory. Calling this on a closed archive signals [`zip-state-error`](zip-state-error.md).

## Examples

Read the three stored bytes without applying a text encoding.

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (coerce (han.zip:read-entry archive "note.txt") 'list)))
;; => (72 97 110)
```

Read and checksum a DEFLATE member by its full name.

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (han.digest:crc32-octets (han.zip:read-entry archive "data/repeat.bin"))))
;; => #x48B1FC81
```

The stored payload was changed after its CRC was recorded.

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/bad-crc.zip")))
  (han.zip:with-open-archive (archive path)
    (han.zip:read-entry archive "note.txt")))
;; signals han.zip:zip-integrity-error
```

[`find-entry`](find-entry.md) · [`map-entry-chunks`](map-entry-chunks.md) · [`verify-archive`](verify-archive.md) · [`zip-integrity-error`](zip-integrity-error.md) · [Source](../../../zip/reader.lisp) · [Index](../README.md)

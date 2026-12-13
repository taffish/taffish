# `han.zip:entry-crc32`

[简体中文](entry-crc32.zh-CN.md)

*Function*

## Syntax

```text
(han.zip:entry-crc32 entry) → checksum
```

## Description

Return the unsigned 32-bit CRC-32/ISO-HDLC value recorded for the original bytes. The directory supplies this value. Reading the entry or verifying the archive computes the actual CRC and checks it against the recorded value.

## Examples

Inspect the recorded checksum without reading the payload.

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (han.zip:entry-crc32 (han.zip:find-entry archive "note.txt"))))
;; => #x572413D3
```

Compute the checksum again from the bytes returned by the reader.

```lisp
(let ((path (asdf:system-relative-pathname "han" "zip/fixtures/example.zip")))
  (han.zip:with-open-archive (archive path)
    (let ((name "data/repeat.bin"))
      (= (han.zip:entry-crc32 (han.zip:find-entry archive name))
         (han.digest:crc32-octets (han.zip:read-entry archive name))))))
;; => T
```

[`read-entry`](read-entry.md) · [`verify-archive`](verify-archive.md) · [`han.digest:crc32-octets`](../digest/crc32-octets.md) · [Source](../../../zip/directory.lisp) · [Index](../README.md)

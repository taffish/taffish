# `han.digest:crc32-octets`

[简体中文](crc32-octets.zh-CN.md)

*Function*

## Syntax

```text
(han.digest:crc32-octets bytes &key (start 0) end) → checksum
```

## Description

Compute the ZIP-compatible CRC-32/ISO-HDLC of a byte range. The input must be a `(vector (unsigned-byte 8))`. The range includes `start` and excludes `end`, which defaults to the active length of the vector. An invalid range signals an error. The result is an unsigned 32-bit integer. Byte order matters only when you encode or read a field in a file.

## Examples

Verify the standard check value for ASCII `123456789`.

```lisp
(han.digest:crc32-octets (han.digest:hex-to-octets "313233343536373839"))
;; => #xCBF43926
```

Skip the outer frame bytes and checksum the two-byte payload.

```lisp
(let ((frame (han.digest:hex-to-octets "aa00ffbb")))
  (han.digest:crc32-octets frame :start 1 :end 3))
;; => #x6CDBFD72
```

[`crc32-update`](crc32-update.md) · [`crc32-stream`](crc32-stream.md) · [`hex-to-octets`](hex-to-octets.md) · [Source](../../../digest/core.lisp) · [Index](../README.md)

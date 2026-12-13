# `han.digest:crc32-finalize`

[简体中文](crc32-finalize.zh-CN.md)

*Function*

## Syntax

```text
(han.digest:crc32-finalize context) → checksum
```

## Description

Finish the checksum for all bytes submitted in order. The result is an unsigned 32-bit integer. Byte order matters only when you encode or read a field in a file. Calling this function again returns the same value. Further updates signal an error.

## Examples

Check that reading the result twice leaves the checksum unchanged.

```lisp
(let ((ctx (han.digest:make-crc32-context)))
  (han.digest:crc32-update ctx (han.digest:hex-to-octets "616263"))
  (list (han.digest:crc32-finalize ctx) (han.digest:crc32-finalize ctx)))
;; => (#x352441C2 #x352441C2)
```

Split the number into little-endian bytes for a ZIP field.

```lisp
(let ((ctx (han.digest:make-crc32-context)))
  (han.digest:crc32-update ctx (han.digest:hex-to-octets "313233343536373839"))
  (let ((crc (han.digest:crc32-finalize ctx)))
    (loop for shift below 32 by 8 collect (ldb (byte 8 shift) crc))))
;; => (#x26 #x39 #xF4 #xCB)
```

[`make-crc32-context`](make-crc32-context.md) · [`crc32-update`](crc32-update.md) · [Source](../../../digest/core.lisp) · [Index](../README.md)

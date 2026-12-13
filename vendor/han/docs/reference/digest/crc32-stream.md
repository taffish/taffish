# `han.digest:crc32-stream`

[简体中文](crc32-stream.zh-CN.md)

*Function*

## Syntax

```text
(han.digest:crc32-stream stream) → checksum
```

## Description

Compute CRC-32/ISO-HDLC from the current position of a binary input stream to EOF. The stream must report an element type equivalent to `(unsigned-byte 8)`. Character streams and streams that retain a narrower element type signal an error before reading. Reads are buffered and the caller closes the stream. The result is an unsigned 32-bit integer. Byte order matters only when you encode or read a field in a file.

## Examples

Read an application tag separately and checksum the remaining bytes.

```lisp
(uiop:with-temporary-file (:pathname path :stream out
                           :element-type '(unsigned-byte 8))
  (write-sequence (han.digest:hex-to-octets "fe00ff") out)
  :close-stream
  (with-open-file (in path :element-type '(unsigned-byte 8))
    (list (read-byte in) (han.digest:crc32-stream in))))
;; => (254 #x6CDBFD72)
```

At EOF the empty suffix has checksum zero.

```lisp
(uiop:with-temporary-file (:pathname path :stream out
                           :element-type '(unsigned-byte 8))
  (write-sequence (han.digest:hex-to-octets "616263") out)
  :close-stream
  (with-open-file (in path :element-type '(unsigned-byte 8))
    (list (han.digest:crc32-stream in)
          (han.digest:crc32-stream in)
          (open-stream-p in))))
;; => (#x352441C2 0 T)
```

[`crc32-file`](crc32-file.md) · [`crc32-update`](crc32-update.md) · [`crc32-finalize`](crc32-finalize.md) · [Source](../../../digest/core.lisp) · [Index](../README.md)

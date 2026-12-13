# `han.digest:crc32-file`

[简体中文](crc32-file.zh-CN.md)

*Function*

## Syntax

```text
(han.digest:crc32-file path) → checksum
```

## Description

Compute CRC-32/ISO-HDLC by reading the file at `path` in binary chunks. Han closes the stream on exit. File access errors propagate. The result is an unsigned 32-bit integer. Byte order matters only when you encode or read a field in a file.

File arguments follow Common Lisp `open` rules. A string is a CL namestring and may contain escape or wildcard syntax. Use a concrete pathname that identifies the intended file. For a literal Unix filename, use [read-regular-file-octets](../host/read-regular-file-octets.md) with a size limit and hash the result with [crc32-octets](crc32-octets.md).

## Examples

Check a file with a CRLF sequence.

```lisp
(uiop:with-temporary-file (:pathname path :stream out
                           :element-type '(unsigned-byte 8))
  (write-sequence (han.digest:hex-to-octets "0d0a") out)
  :close-stream
  (han.digest:crc32-file path))
;; => #x14A285AC
```

Verify the file against a checksum recorded before writing.

```lisp
(let* ((bytes (han.digest:hex-to-octets "000102ff"))
       (expected (han.digest:crc32-octets bytes)))
  (uiop:with-temporary-file (:pathname path :stream out
                             :element-type '(unsigned-byte 8))
    (write-sequence bytes out)
    :close-stream
    (= expected (han.digest:crc32-file path))))
;; => T
```

[`crc32-stream`](crc32-stream.md) · [`crc32-octets`](crc32-octets.md) · [`sha256-file`](sha256-file.md) · [Source](../../../digest/core.lisp) · [Index](../README.md)

# `han.digest:sha256-file`

[简体中文](sha256-file.zh-CN.md)

*Function*

## Syntax

```text
(han.digest:sha256-file path &key (format :hex)) → digest
```

## Description

Open `path` for binary input, hash the entire file in chunks and close it on exit. Every byte counts, including any BOM and line endings. File access errors propagate. The default `:format :hex` returns 64 lowercase hexadecimal digits. Use `:format :octets` for a fresh vector of 32 bytes. Other formats signal `type-error`.

File arguments follow Common Lisp `open` rules. A string is a CL namestring and may contain escape or wildcard syntax. Use a concrete pathname that identifies the intended file. For a literal Unix filename, use [read-regular-file-octets](../host/read-regular-file-octets.md) with a size limit and hash the result with [sha256-octets](sha256-octets.md).

## Examples

Hash a file containing a zero byte and an FF byte.

```lisp
(uiop:with-temporary-file (:pathname path :stream out
                           :element-type '(unsigned-byte 8))
  (write-sequence (han.digest:hex-to-octets "00ff") out)
  :close-stream
  (han.digest:sha256-file path))
;; => "06eb7d6a69ee19e5fbdf749018d3d2abfa04bcbd1365db312eb86dc7169389b8"
```

Compare the binary digest of a file with the digest of the original text.

```lisp
(uiop:with-temporary-file (:pathname path :stream out
                           :element-type '(unsigned-byte 8))
  (write-sequence (han.digest:hex-to-octets "616263") out)
  :close-stream
  (equalp (han.digest:sha256-file path :format :octets)
          (han.digest:sha256-string "abc" :format :octets)))
;; => T
```

[`sha256-stream`](sha256-stream.md) · [`sha256-octets`](sha256-octets.md) · [`crc32-file`](crc32-file.md) · [Source](../../../digest/sha256.lisp) · [Index](../README.md)

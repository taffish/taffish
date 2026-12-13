# `han.digest:sha256-stream`

[简体中文](sha256-stream.zh-CN.md)

*Function*

## Syntax

```text
(han.digest:sha256-stream stream &key (format :hex)) → digest
```

## Description

Read octets from the current position to EOF in chunks. The stream must report an element type equivalent to `(unsigned-byte 8)`. Character streams and streams that retain a narrower element type signal an error before reading. Han leaves the stream open at EOF on success. The default `:format :hex` returns 64 lowercase hexadecimal digits. Use `:format :octets` for a fresh vector of 32 bytes. An invalid format signals `type-error` before Han reads from the stream.

## Examples

Consume the header before hashing the payload.

```lisp
(uiop:with-temporary-file (:pathname path :stream out
                           :element-type '(unsigned-byte 8))
  (write-sequence (han.digest:hex-to-octets "ff616263") out)
  :close-stream
  (with-open-file (in path :element-type '(unsigned-byte 8))
    (read-byte in)
    (han.digest:sha256-stream in)))
;; => "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
```

A second call at EOF hashes zero bytes. The caller can still use the stream.

```lisp
(uiop:with-temporary-file (:pathname path :stream out
                           :element-type '(unsigned-byte 8))
  (write-sequence (han.digest:hex-to-octets "00ff") out)
  :close-stream
  (with-open-file (in path :element-type '(unsigned-byte 8))
    (han.digest:sha256-stream in :format :octets)
    (list (open-stream-p in) (han.digest:sha256-stream in))))
;; => (T "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
```

[`sha256-file`](sha256-file.md) · [`sha256-update`](sha256-update.md) · [`sha256-finalize`](sha256-finalize.md) · [Source](../../../digest/sha256.lisp) · [Index](../README.md)

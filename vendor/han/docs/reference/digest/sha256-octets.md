# `han.digest:sha256-octets`

[简体中文](sha256-octets.zh-CN.md)

*Function*

## Syntax

```text
(han.digest:sha256-octets bytes &key (start 0) end (format :hex)) → digest
```

## Description

Compute SHA-256 over a range of raw bytes. The input must be a `(vector (unsigned-byte 8))`. The range includes `start` and excludes `end`, which defaults to the active length of the vector. An invalid range signals an error. The default `:format :hex` returns 64 lowercase hexadecimal digits. Use `:format :octets` for a fresh vector of 32 bytes. Other formats signal `type-error`.

## Examples

Check the three ASCII bytes for `abc`.

```lisp
(han.digest:sha256-octets (han.digest:hex-to-octets "616263"))
;; => "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
```

Exclude a one-byte header and trailer. Inspect the first four bytes of the binary result.

```lisp
(let* ((frame (han.digest:hex-to-octets "ff61626300"))
       (hash (han.digest:sha256-octets frame :start 1 :end 4 :format :octets)))
  (coerce (subseq hash 0 4) 'list))
;; => (186 120 22 191)
```

An empty range gives the digest of zero bytes.

```lisp
(han.digest:sha256-octets (han.digest:hex-to-octets "ff") :start 1)
;; => "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
```

[`sha256-string`](sha256-string.md) · [`sha256-stream`](sha256-stream.md) · [`sha256-update`](sha256-update.md) · [`hex-to-octets`](hex-to-octets.md) · [Source](../../../digest/sha256.lisp) · [Index](../README.md)

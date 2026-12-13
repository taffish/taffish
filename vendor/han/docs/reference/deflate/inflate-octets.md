# `han.deflate:inflate-octets`

[简体中文](inflate-octets.zh-CN.md)

*Function*

## Syntax

```text
(han.deflate:inflate-octets bytes &key (start 0) end (max-output-size 67108864) expected-output-size) → octets, consumed
```

## Description

Decode one raw DEFLATE stream from a `(vector (unsigned-byte 8))`. The selected interval includes `start` and excludes `end`, which defaults to the active length of the vector. An invalid interval signals an error before decoding. Supply only compressed data, without a gzip or zlib wrapper. On success the function returns the decoded octet vector and the exact number of compressed bytes consumed.

The default output limit is 64 MiB. An optional `expected-output-size` must match the exact decoded length. A malformed or truncated stream, a trailing whole byte or a length mismatch signals `deflate-error`. Crossing the output limit or requesting an expected size above it signals `deflate-limit-error`.

## Examples

Decode a short final Huffman code and inspect the compressed length.

```lisp
(let ((bytes (han.digest:hex-to-octets "9b3071d2e4295301")))
  (multiple-value-bind (data used)
      (han.deflate:inflate-octets bytes :expected-output-size 6)
    (list (han.digest:octets-to-hex data) used)))
;; => ("909192939495" 8)
```

Leave the outer bytes of a frame out of the input interval.

```lisp
(let ((frame (han.digest:hex-to-octets "ff4b4c4a0600ee")))
  (coerce (han.deflate:inflate-octets frame :start 1 :end 6) 'list))
;; => (97 98 99)
```

The compressed empty message ends after two bytes. An extra byte inside the selected interval is an error.

```lisp
(han.deflate:inflate-octets (han.digest:hex-to-octets "030000"))
;; signals han.deflate:deflate-error
```

[`inflate-stream`](inflate-stream.md) · [`map-inflated-chunks`](map-inflated-chunks.md) · [`deflate-error`](deflate-error.md) · [`deflate-limit-error`](deflate-limit-error.md) · [Source](../../../deflate/inflate.lisp) · [Index](../README.md)

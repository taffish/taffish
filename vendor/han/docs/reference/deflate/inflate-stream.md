# `han.deflate:inflate-stream`

[简体中文](inflate-stream.zh-CN.md)

*Function*

## Syntax

```text
(han.deflate:inflate-stream input output input-size &key (max-output-size 67108864) expected-output-size) → written, consumed
```

## Description

Decode exactly `input-size` bytes of raw DEFLATE from the current position of the binary input stream and write octets to the binary output stream. The caller owns both streams. The two values count decoded bytes written and compressed bytes consumed. The decoder never reads beyond the specified interval. On failure it does not rewind the input or guarantee that it has reached the end of the interval.

The default output limit is 64 MiB. An optional `expected-output-size` must match the exact decoded length. A malformed or truncated stream, a trailing whole byte or a length mismatch signals `deflate-error`. Crossing the output limit or requesting an expected size above it signals `deflate-limit-error`. A failure can leave a prefix in `output`. Publish the destination only after a successful return.

Both streams must report an element type equivalent to `(unsigned-byte 8)`. Character streams and streams that retain a narrower element type signal an error before input is read.

## Examples

Decode a stored block. The final byte belongs to the next record and remains available.

```lisp
(uiop:with-temporary-file (:pathname path :stream out
                           :element-type '(unsigned-byte 8))
  (write-sequence (han.digest:hex-to-octets "010300fcff414243ee") out)
  :close-stream
  (with-open-file (in path :element-type '(unsigned-byte 8))
    (uiop:with-temporary-file (:stream out :element-type '(unsigned-byte 8))
      (multiple-value-bind (written used) (han.deflate:inflate-stream in out 8)
        (list written used (read-byte in))))))
;; => (3 8 238)
```

The block declares three literal bytes but contains just one. A short read signals an error.

```lisp
(uiop:with-temporary-file (:pathname path :stream out
                           :element-type '(unsigned-byte 8))
  (write-sequence (han.digest:hex-to-octets "010300fcff41") out)
  :close-stream
  (with-open-file (in path :element-type '(unsigned-byte 8))
    (uiop:with-temporary-file (:stream out :element-type '(unsigned-byte 8))
      (han.deflate:inflate-stream in out 6))))
;; signals han.deflate:deflate-error
```

A compressed empty message is valid with a zero output limit.

```lisp
(uiop:with-temporary-file (:pathname path :stream out
                           :element-type '(unsigned-byte 8))
  (write-sequence (han.digest:hex-to-octets "0300") out)
  :close-stream
  (with-open-file (in path :element-type '(unsigned-byte 8))
    (uiop:with-temporary-file (:stream out :element-type '(unsigned-byte 8))
      (multiple-value-list (han.deflate:inflate-stream in out 2 :max-output-size 0)))))
;; => (0 2)
```

[`map-inflated-chunks`](map-inflated-chunks.md) · [`inflate-octets`](inflate-octets.md) · [`deflate-error`](deflate-error.md) · [Source](../../../deflate/inflate.lisp) · [Index](../README.md)

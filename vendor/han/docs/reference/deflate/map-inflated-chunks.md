# `han.deflate:map-inflated-chunks`

[简体中文](map-inflated-chunks.zh-CN.md)

*Function*

## Syntax

```text
(han.deflate:map-inflated-chunks function input input-size &key (max-output-size 67108864) expected-output-size) → written, consumed
```

## Description

Decode exactly `input-size` compressed bytes from the current position of a binary input stream. Each call to `function` receives `buffer`, `start` and `end`. Read the range from `start` up to but excluding `end`. Use the bytes during the call or copy them. The decoder reuses the buffer, so the callback must neither modify it nor retain it. The caller closes the stream. The two results count delivered and compressed bytes, respectively.

The default output limit is 64 MiB. An optional `expected-output-size` must match the exact decoded length. A malformed or truncated stream, a trailing whole byte or a length mismatch signals `deflate-error`. Crossing the output limit or requesting an expected size above it signals `deflate-limit-error`. Treat side effects of earlier callbacks as provisional until decoding completes.

The input stream must report an element type equivalent to `(unsigned-byte 8)`. Supply a function or a symbol naming an ordinary function. Han resolves it before reading, even for empty output. Empty output makes no callback.

Han ignores callback return values and propagates callback errors unchanged. If the operation fails, the input may already have advanced within the specified range. Do not assume it is positioned at the next record.

## Examples

Compute CRC-32 as chunks arrive without accumulating the decoded data.

```lisp
(uiop:with-temporary-file (:pathname path :stream out
                           :element-type '(unsigned-byte 8))
  (write-sequence (han.digest:hex-to-octets "4b4c4a0600") out)
  :close-stream
  (with-open-file (in path :element-type '(unsigned-byte 8))
    (let ((crc (han.digest:make-crc32-context)))
      (han.deflate:map-inflated-chunks
       (lambda (buffer start end)
         (han.digest:crc32-update crc buffer :start start :end end))
       in 5 :expected-output-size 3)
      (han.digest:crc32-finalize crc))))
;; => #x352441C2
```

Copy each slice before keeping it, then count bytes independently of the chunk boundaries.

```lisp
(uiop:with-temporary-file (:pathname path :stream out
                           :element-type '(unsigned-byte 8))
  (write-sequence (han.digest:hex-to-octets "9b3071d2e4295301") out)
  :close-stream
  (with-open-file (in path :element-type '(unsigned-byte 8))
    (let ((parts nil))
      (multiple-value-bind (written used)
          (han.deflate:map-inflated-chunks
           (lambda (buffer start end)
             (push (subseq buffer start end) parts))
           in 8 :max-output-size 6)
        (list written used (reduce #'+ parts :key #'length))))))
;; => (6 8 6)
```

[`inflate-stream`](inflate-stream.md) · [`inflate-octets`](inflate-octets.md) · [`han.digest:crc32-update`](../digest/crc32-update.md) · [Source](../../../deflate/inflate.lisp) · [Index](../README.md)

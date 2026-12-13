# han.deflate · Decode a bounded raw DEFLATE stream

[User guide](README.md) · [简体中文](deflate.zh-CN.md) · [Package reference](../reference/README.md#deflate)

Use `han.deflate` when the surrounding protocol tells you exactly where one raw DEFLATE stream starts and ends. For a ZIP file, [han.zip](zip.md) finds those boundaries and checks the member CRC. The raw decoder supports stored blocks, fixed and dynamic Huffman codes, multiple blocks and a 32 KiB history window. It does not parse gzip or zlib wrappers or produce compressed data.

## Decode one field in a byte vector

Here a compressed stream sits between a one-byte tag and a one-byte trailer. Pass the half-open range from index 1 to index 6. The second return value counts compressed bytes. Bytes outside the range remain untouched.

```lisp
(let ((frame (han.digest:hex-to-octets "ff4b4c4a0600ee")))
  (multiple-value-bind (bytes consumed)
      (han.deflate:inflate-octets frame :start 1 :end 6
                                 :max-output-size 8 :expected-output-size 3)
    (list (coerce bytes 'list) consumed)))
;; => ((97 98 99) 5)
```

Use a `(vector (unsigned-byte 8))`. The defaults are `:start 0` and the active vector length for `:end`. The selected input must contain exactly one complete stream. The last byte may have unused bits. An extra whole byte, a missing end code or a back-reference beyond the available history signals `deflate-error`. The bytes `03 00` encode an empty result. An empty input is truncated.

## Keep the next record available

Open binary streams with element type `(unsigned-byte 8)`. `input-size` is a nonnegative byte count from the current position. Supply the exact compressed length. The decoder never reads beyond that boundary. Both streams remain the caller’s responsibility.

Streams must report an element type equivalent to `(unsigned-byte 8)`. For chunked reads, pass a function or a symbol naming an ordinary function. Han resolves it before reading, even when the output is empty and no callback is made.

```lisp
(uiop:with-temporary-file (:pathname path :stream out
                           :element-type '(unsigned-byte 8))
  (write-sequence (han.digest:hex-to-octets "010300fcff414243ee") out)
  :close-stream
  (with-open-file (in path :element-type '(unsigned-byte 8))
    (uiop:with-temporary-file (:stream target :element-type '(unsigned-byte 8))
      (multiple-value-bind (written consumed)
          (han.deflate:inflate-stream in target 8 :max-output-size 3)
        (list written consumed (read-byte in))))))
;; => (3 8 238)
```

The stored block occupies eight bytes and yields three. The next byte, `#xEE`, is still in the input stream. If decoding fails, the input may have advanced within the field and the output may already contain a prefix. Before continuing with another record, locate its boundary using the surrounding protocol. Write to a temporary destination and publish it only after the call succeeds.

## Set limits and process chunks

The hard limit `:max-output-size` defaults to 67,108,864 bytes (64 MiB). Choose it independently of sizes declared by untrusted input. The optional `:expected-output-size` specifies the exact decoded length. Both are nonnegative byte counts. A decoded size above the hard limit or an expected size above that limit signals `deflate-limit-error`. A mismatch within the limit signals `deflate-error`. The decoder checks space before writing the next literal, match or stored range.

A length of 258 normally uses code 285. For compatibility with zlib, the decoder also accepts code 284 with all five extra bits set. Both forms use the same length, distance and output checks.

For a checksum, consume chunks directly. The callback receives a reusable buffer, an inclusive start and an exclusive end. Read only that interval and copy any bytes you need to keep. The example updates the CRC without storing the decoded message.

```lisp
(uiop:with-temporary-file (:pathname path :stream out
                           :element-type '(unsigned-byte 8))
  (write-sequence (han.digest:hex-to-octets "4b4c4a4ec48d00") out)
  :close-stream
  (with-open-file (in path :element-type '(unsigned-byte 8))
    (let ((crc (han.digest:make-crc32-context)))
      (multiple-value-bind (written consumed)
          (han.deflate:map-inflated-chunks
           (lambda (buffer start end)
             (han.digest:crc32-update crc buffer :start start :end end))
           in 7 :max-output-size 64 :expected-output-size 30)
        (list written consumed (han.digest:crc32-finalize crc))))))
;; => (30 7 #x48B1FC81)
```

Do not modify or retain the buffer. Han ignores the callback’s return values and propagates errors from it. The stream can still fail validation after a callback succeeds. Discard partial results if the operation fails. The unwrapped stream carries no checksum, so compare any computed digest with a trusted external value.

## Public interface

| Operation | Contract |
| --- | --- |
| [`inflate-octets`](../reference/deflate/inflate-octets.md) | Return a fresh vector and the number of compressed bytes consumed. |
| [`inflate-stream`](../reference/deflate/inflate-stream.md) | Decode from input to output and return counts of written and consumed bytes. |
| [`map-inflated-chunks`](../reference/deflate/map-inflated-chunks.md) | Call a function on each decoded range and return counts of delivered and consumed bytes. |
| [`deflate-error`](../reference/deflate/deflate-error.md) | Catch invalid codes, truncation, extra input or incorrect lengths. |
| [`deflate-limit-error`](../reference/deflate/deflate-limit-error.md) | Catch this subtype before `deflate-error` to report an exceeded budget separately. |
| [`help`](../reference/deflate/help.md) · [`version`](../reference/deflate/version.md) | Return the built-in help or version string. Pass `nil` as the stream to suppress printing. |

[Exports](../../deflate/package.lisp) · [Bit reader and codes](../../deflate/codes.lisp) · [Decoder](../../deflate/inflate.lisp) · [Regression tests](../../deflate/test.lisp)

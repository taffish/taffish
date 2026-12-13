# han.digest · Hash bytes and check data integrity

[User guide](README.md) · [简体中文](digest.zh-CN.md) · [Package reference](../reference/README.md#digest)

Use SHA-256 to compare a file or message with a trusted digest. Use CRC-32/ISO-HDLC to check data against a ZIP member’s checksum. CRC-32 detects accidental damage. To verify which release you received, obtain the expected digest through a trusted channel.

## Choose the bytes to hash

A byte vector has type `(vector (unsigned-byte 8))`. Use `hex-to-octets` for short binary examples. Text goes through strict UTF-8 encoding. Compare a character with its three bytes and inspect the same digest in binary and text form.

```lisp
(let* ((bytes (han.digest:hex-to-octets "e6b189"))
       (hash (han.digest:sha256-octets bytes :format :octets)))
  (list (length hash)
        (string= (han.digest:octets-to-hex hash)
                 (han.digest:sha256-string "汉"))))
;; => (32 T)
```

SHA-256 returns 64 lowercase hexadecimal characters by default. Set `:format :octets` to receive a fresh 32-byte vector. Only `:hex` and `:octets` are accepted. CRC-32 returns an unsigned 32-bit integer. A ZIP field encodes that integer in little-endian order. [Convert the checksum to four bytes](../reference/digest/crc32-finalize.md)

Han preserves line endings and any existing byte order mark. It neither inserts a mark nor normalizes Unicode. A character with no Unicode scalar mapping signals an error. When checking the exact bytes received, hash them directly to avoid any changes made by an earlier text decoder.

## Read a whole file or a suffix

`sha256-file` and `crc32-file` take CL pathname designators. For a literal OS filename that may contain CL escapes, [read the bytes first](host.md#filename-conventions), then call `sha256-octets` or `crc32-octets`.

The file functions open an octet stream, read in chunks and close it on exit. An empty file gives the digest of zero bytes. A missing or unreadable file signals a file access error. The stream functions start at the current position and leave the stream open at EOF. In this frame the first byte identifies the record type. Skip it to check only the payload.

For stream digests, Han checks the element type reported by the open stream. An implementation may widen a request for four-bit elements to unsigned octets. A stream that still reports four-bit elements is rejected before any read.

```lisp
(uiop:with-temporary-file (:pathname path :stream out
                           :element-type '(unsigned-byte 8))
  (write-sequence (han.digest:hex-to-octets "ff616263") out)
  :close-stream
  (with-open-file (in path :element-type '(unsigned-byte 8))
    (read-byte in)
    (list (string= (han.digest:sha256-stream in)
                   (han.digest:sha256-string "abc"))
          (string= (han.digest:sha256-file path)
                   (han.digest:sha256-string "abc")))))
;; => (T NIL)
```

## Compute two checks in one pass

Create one context per algorithm and message. Send each range in order. `start` is inclusive and defaults to zero. `end` is exclusive and defaults to the active vector length. Empty ranges are valid. The following chunks together spell `abc`.

```lisp
(let ((sha (han.digest:make-sha256-context))
      (crc (han.digest:make-crc32-context)))
  (dolist (hex '("6162" "63"))
    (let ((chunk (han.digest:hex-to-octets hex)))
      (han.digest:sha256-update sha chunk)
      (han.digest:crc32-update crc chunk)))
  (list (han.digest:sha256-finalize sha)
        (han.digest:crc32-finalize crc)))
;; => ("ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad" #x352441C2)
```

The first successful finalization seals the context. You can finalize it again or ask for the other SHA-256 representation. Any subsequent update signals an error, including an empty one. A fresh context finalized immediately gives the digest of the empty message. The SHA-256 message length must stay below 2^61 bytes.

## Public interface

| Operation | Contract |
| --- | --- |
| [`sha256-file`](../reference/digest/sha256-file.md) · [`crc32-file`](../reference/digest/crc32-file.md) | Read the complete file as bytes. |
| [`sha256-stream`](../reference/digest/sha256-stream.md) · [`crc32-stream`](../reference/digest/crc32-stream.md) | Read an open octet input stream from its current position. |
| [`sha256-octets`](../reference/digest/sha256-octets.md) · [`crc32-octets`](../reference/digest/crc32-octets.md) | Check a vector or a range using `:start` and `:end`. |
| [`sha256-string`](../reference/digest/sha256-string.md) | Hash the UTF-8 bytes of a string. |
| [`make-sha256-context`](../reference/digest/make-sha256-context.md) · [`make-crc32-context`](../reference/digest/make-crc32-context.md) | Start a new message. |
| [`sha256-update`](../reference/digest/sha256-update.md) · [`crc32-update`](../reference/digest/crc32-update.md) | Consume a byte range and return the same context. |
| [`sha256-finalize`](../reference/digest/sha256-finalize.md) · [`crc32-finalize`](../reference/digest/crc32-finalize.md) | Seal the context and return its digest or checksum. |
| [`octets-to-hex`](../reference/digest/octets-to-hex.md) · [`hex-to-octets`](../reference/digest/hex-to-octets.md) | Render bytes in lowercase or parse pairs of ASCII hex digits. Both cases are accepted on input. Prefixes, whitespace and odd lengths are invalid. |
| [`help`](../reference/digest/help.md) · [`version`](../reference/digest/version.md) | Return the built-in help or version string. Pass `nil` as the stream to suppress printing. |

[Exports](../../digest/package.lisp) · [CRC and conversion](../../digest/core.lisp) · [SHA-256](../../digest/sha256.lisp) · [Regression tests](../../digest/test.lisp)

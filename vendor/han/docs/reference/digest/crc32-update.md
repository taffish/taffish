# `han.digest:crc32-update`

[简体中文](crc32-update.zh-CN.md)

*Function*

## Syntax

```text
(han.digest:crc32-update context bytes &key (start 0) end) → context
```

## Description

Update an open CRC-32/ISO-HDLC context and return that same context. The input must be a `(vector (unsigned-byte 8))`. The range includes `start` and excludes `end`, which defaults to the active length of the vector. An invalid range signals an error. An empty range contributes no bytes. Updating a finalized context signals an error even for an empty range.

## Examples

Verify `123456789` across two buffers.

```lisp
(let ((ctx (han.digest:make-crc32-context)))
  (han.digest:crc32-update ctx (han.digest:hex-to-octets "31323334"))
  (han.digest:crc32-update ctx (han.digest:hex-to-octets "3536373839"))
  (han.digest:crc32-finalize ctx))
;; => #xCBF43926
```

Select the payload without allocating a separate slice.

```lisp
(let ((ctx (han.digest:make-crc32-context))
      (frame (han.digest:hex-to-octets "ff61626300")))
  (han.digest:crc32-finalize
   (han.digest:crc32-update ctx frame :start 1 :end 4)))
;; => #x352441C2
```

A finalized context rejects more data.

```lisp
(let ((ctx (han.digest:make-crc32-context)))
  (han.digest:crc32-finalize ctx)
  (han.digest:crc32-update ctx (han.digest:hex-to-octets "01")))
;; signals simple-error
```

[`make-crc32-context`](make-crc32-context.md) · [`crc32-finalize`](crc32-finalize.md) · [`crc32-octets`](crc32-octets.md) · [Source](../../../digest/core.lisp) · [Index](../README.md)

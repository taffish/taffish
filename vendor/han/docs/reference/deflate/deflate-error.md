# `han.deflate:deflate-error`

[简体中文](deflate-error.zh-CN.md)

*Condition type*

## Syntax

```text
han.deflate:deflate-error  <:  simple-error
```

## Description

Catch this condition to handle raw DEFLATE decoding failures, including malformed codes, invalid back-references, truncation, trailing bytes and size mismatches. Its subtype `deflate-limit-error` identifies a resource limit. Handle that subtype first when the distinction matters.

For compatibility with zlib, length code 284 with all five extra bits set decodes to 258 bytes, as does code 285. Distance and output limits still apply.

Invalid arguments, stream I/O errors and errors from the callback can propagate separately. For example, a negative output limit signals `type-error` before decoding starts.

## Examples

A back-reference cannot reach before the beginning of the decoded bytes.

```lisp
(han.deflate:inflate-octets (han.digest:hex-to-octets "030200"))
;; signals han.deflate:deflate-error
```

Reject an empty decoded message when the caller expects one byte.

```lisp
(handler-case
    (han.deflate:inflate-octets (han.digest:hex-to-octets "0300")
                                :expected-output-size 1)
  (han.deflate:deflate-error () :invalid-data))
;; => :INVALID-DATA
```

[`deflate-limit-error`](deflate-limit-error.md) · [`inflate-octets`](inflate-octets.md) · [`inflate-stream`](inflate-stream.md) · [Source](../../../deflate/package.lisp) · [Index](../README.md)

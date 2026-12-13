# `han.digest:hex-to-octets`

[简体中文](hex-to-octets.zh-CN.md)

*Function*

## Syntax

```text
(han.digest:hex-to-octets text) → bytes
```

## Description

Decode pairs of ASCII hexadecimal digits into a new `(vector (unsigned-byte 8))`. Both letter cases work. An odd digit count, a prefix such as `0x`, whitespace or any other non-hexadecimal character signals an error. The empty string yields a zero-length vector.

## Examples

Inspect the byte values of a mixed-case string.

```lisp
(coerce (han.digest:hex-to-octets "00aBfF") 'list)
;; => (0 171 255)
```

Normalize case while retaining leading zeros.

```lisp
(han.digest:octets-to-hex (han.digest:hex-to-octets "000ABC"))
;; => "000abc"
```

An incomplete final byte is rejected.

```lisp
(han.digest:hex-to-octets "123")
;; signals simple-error
```

[`octets-to-hex`](octets-to-hex.md) · [`sha256-octets`](sha256-octets.md) · [Source](../../../digest/core.lisp) · [Index](../README.md)
